import AppKit
import CoreServices
import Observation

/// The music apps we know how to talk to.
enum Player: String, CaseIterable {
    case spotify = "Spotify"
    case music = "Music"

    var bundleID: String {
        switch self {
        case .spotify: return "com.spotify.client"
        case .music: return "com.apple.Music"
        }
    }

    /// Only ever talk to an app that's already open - an AppleScript `tell`
    /// to a closed app would launch it, which would be very annoying.
    var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }
}

/// One reading of what a player is doing right now.
private struct Snapshot {
    let player: Player
    let isPlaying: Bool
    let title: String
    let artist: String
    let duration: Double
    let position: Double
    let artworkURL: String?
}

/// Asks Spotify / Apple Music what's playing (using AppleScript) whenever they announce a change.
///
/// Why AppleScript? macOS has a private "Now Playing" API, but since macOS 15.4
/// Apple blocks normal apps from reading it. AppleScript is the official way to
/// talk to Spotify and Music, so it keeps working.
@Observable
final class MusicController {
    var player: Player?
    var title = ""
    var artist = ""
    var isPlaying = false
    var duration: Double = 0
    var position: Double = 0
    var artwork: NSImage?
    /// The main colour of the album art, for tinting the equaliser and progress bar.
    var accent: NSColor?
    /// The cover's main colours (darkest first), for the gradient bars.
    var palette: [NSColor] = []
    /// A small, punchier copy of the cover for "Album artwork" bars and lyrics.
    var tintArtwork: NSImage?

    var hasTrack: Bool { player != nil && !title.isEmpty }

    /// While you drag the progress bar: where you're dragging to (0...1). nil = not dragging.
    var scrubFraction: Double?

    /// Set when you've said no to letting Ledge control Spotify/Music, so the island can explain.
    private(set) var deniedPlayer: Player?

    /// Called whenever music starts or stops, so the visualiser only listens while it's needed.
    @ObservationIgnored var onPlayingChanged: ((Bool) -> Void)?

    // @ObservationIgnored = "SwiftUI doesn't need to watch this one".
    @ObservationIgnored private var positionDate = Date()
    @ObservationIgnored private var artworkKey = ""
    @ObservationIgnored private var timer: Timer?
    /// AppleScript calls can take a while (or up to 2 s if the app hangs), so they all
    /// run here, one at a time, instead of freezing the island. Only touch `scripts` and
    /// `reportedErrors` on this queue.
    private let scriptQueue = DispatchQueue(label: "ledge.applescript", qos: .userInitiated)
    @ObservationIgnored private var scripts: [String: NSAppleScript] = [:]
    @ObservationIgnored private var reportedErrors: Set<Int> = []
    /// A check is running in the background / another was asked for meanwhile.
    @ObservationIgnored private var polling = false
    @ObservationIgnored private var pollAgain = false
    /// Players we're allowed to control, and ones we're asking about right now.
    @ObservationIgnored private var allowed: Set<Player> = []
    @ObservationIgnored private var asking: Set<Player> = []

    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        poll()

        // Spotify and Music both broadcast a message whenever a song changes or
        // playback starts/pauses. Listening for those means we don't have to keep
        // asking - Ledge does nothing until something actually happens.
        let broadcasts = DistributedNotificationCenter.default()
        for name in ["com.spotify.client.PlaybackStateChanged", "com.apple.Music.playerInfo"] {
            observers.append(broadcasts.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                self?.pollSoon()
            })
        }

        // Also check when Spotify or Music opens or quits.
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                if Player.allCases.contains(where: { $0.bundleID == app?.bundleIdentifier }) {
                    self?.pollSoon()
                }
            })
        }

        // While playing, re-sync the position every 15 s (in case you dragged the
        // progress bar in Spotify). Paused or nothing open = no checks at all.
        // `tolerance` lets macOS bundle this wake-up together with others.
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            guard let self, self.isPlaying else { return }
            self.poll()
        }
        timer?.tolerance = 3
    }

    /// Wait a moment before asking, so the player has finished updating.
    private func pollSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.poll()
        }
    }

    deinit {
        timer?.invalidate()
    }

    /// We only ask the player for the position once a second, so in between
    /// we guess it by adding the time that has passed. Keeps the progress bar smooth.
    func currentPosition(at date: Date) -> Double {
        guard isPlaying else { return position }
        return min(position + date.timeIntervalSince(positionDate), duration)
    }

    // MARK: Controls - Spotify and Music happen to use the same command names.

    /// Jump to a point in the song (both apps call it "player position", in seconds).
    func seek(to seconds: Double) {
        guard let player, duration > 0 else { return }
        let target = max(0, min(seconds, duration - 1))
        runInBackground("""
        with timeout of 2 seconds
            tell application "\(player.rawValue)" to set player position to \(target)
        end timeout
        """)
        // Update straight away so the bar doesn't jump back while we wait for the app.
        position = target
        positionDate = Date()
    }

    func playPause() { send("playpause") }
    func next() { send("next track") }
    func previous() { send("previous track") }

    private func send(_ command: String) {
        guard let player else { return }
        runInBackground("""
        with timeout of 2 seconds
            tell application "\(player.rawValue)" to \(command)
        end timeout
        """)
        // Check again straight away so the button icon flips quickly.
        pollSoon()
    }

    // MARK: Polling

    /// Asks the players what's going on (in the background) and updates once they answer.
    private func poll() {
        // One check at a time; if another is asked for meanwhile, do one more afterwards.
        guard !polling else {
            pollAgain = true
            return
        }
        let players = Player.allCases
            .filter(\.isRunning)
            .filter { hasPermission($0) }
        polling = true

        scriptQueue.async { [weak self] in
            guard let self else { return }
            let snapshots = players.compactMap { self.snapshot(for: $0) }
            DispatchQueue.main.async {
                self.polling = false
                // If both apps are open, prefer the one that's actually playing.
                if let best = snapshots.first(where: { $0.isPlaying }) ?? snapshots.first {
                    self.apply(best)
                } else if self.player != nil {
                    self.clear()
                }
                if self.pollAgain {
                    self.pollAgain = false
                    self.poll()
                }
            }
        }
    }

    private func snapshot(for player: Player) -> Snapshot? {
        // `with timeout of 2 seconds` = if the app hangs, give up after 2 s instead of
        // freezing Ledge for the default 2 minutes.
        // Both scripts return a list: {state, title, artist, duration in seconds, position, artwork url}
        let source: String
        switch player {
        case .spotify:
            source = """
            with timeout of 2 seconds
                tell application "Spotify"
                    if player state is stopped then return {"stopped"}
                    if player state is playing then
                        set s to "playing"
                    else
                        set s to "paused"
                    end if
                    set t to current track
                    return {s, name of t, artist of t, (duration of t) / 1000, player position, artwork url of t}
                end tell
            end timeout
            """
        case .music:
            source = """
            with timeout of 2 seconds
                tell application "Music"
                    if player state is stopped then return {"stopped"}
                    if player state is playing then
                        set s to "playing"
                    else
                        set s to "paused"
                    end if
                    set t to current track
                    return {s, name of t, artist of t, duration of t, player position, ""}
                end tell
            end timeout
            """
        }

        // AppleScript lists start at index 1, not 0.
        guard let result = run(source),
              result.numberOfItems >= 6,
              let state = result.atIndex(1)?.stringValue else {
            return nil
        }

        return Snapshot(
            player: player,
            isPlaying: state == "playing",
            title: result.atIndex(2)?.stringValue ?? "",
            artist: result.atIndex(3)?.stringValue ?? "",
            duration: result.atIndex(4)?.doubleValue ?? 0,
            position: result.atIndex(5)?.doubleValue ?? 0,
            artworkURL: result.atIndex(6)?.stringValue
        )
    }

    private func apply(_ s: Snapshot) {
        let playingChanged = s.isPlaying != isPlaying
        player = s.player
        title = s.title
        artist = s.artist
        isPlaying = s.isPlaying
        duration = s.duration
        position = s.position
        positionDate = Date()
        loadArtworkIfNeeded(for: s)
        // Tell listeners AFTER updating, so they see the new state.
        if playingChanged { onPlayingChanged?(isPlaying) }
    }

    private func clear() {
        let wasPlaying = isPlaying
        player = nil
        title = ""
        artist = ""
        isPlaying = false
        duration = 0
        position = 0
        setArtwork(nil)
        artworkKey = ""
        if wasPlaying { onPlayingChanged?(false) }
    }

    private func setArtwork(_ look: ArtworkLook?) {
        artwork = look?.image
        tintArtwork = look?.tint
        accent = look?.accent
        palette = look?.palette ?? []
    }

    /// Shrinks the cover and picks its colours in the background, then shows it
    /// if the song hasn't changed in the meantime.
    private func showArtwork(_ data: Data, for key: String) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let image = NSImage(data: data), let look = ArtworkLook(image) else { return }
            DispatchQueue.main.async {
                guard let self, self.artworkKey == key else { return }
                self.setArtwork(look)
            }
        }
    }

    // MARK: Artwork

    private func loadArtworkIfNeeded(for s: Snapshot) {
        let key = "\(s.player.rawValue)|\(s.title)|\(s.artist)"
        guard key != artworkKey else { return } // same song, keep the picture we have
        artworkKey = key
        setArtwork(nil)

        switch s.player {
        case .spotify:
            // Spotify gives us a web link to the cover, so download it in the background.
            guard let urlString = s.artworkURL, let url = URL(string: urlString) else { return }
            URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
                guard let data else { return }
                self?.showArtwork(data, for: key)
            }.resume()

        case .music:
            // Apple Music hands over the actual image bytes.
            let source = """
            with timeout of 2 seconds
                tell application "Music"
                    try
                        return raw data of artwork 1 of current track
                    end try
                end tell
            end timeout
            """
            scriptQueue.async { [weak self] in
                guard let self, let data = self.run(source)?.data, !data.isEmpty else { return }
                self.showArtwork(data, for: key)
            }
        }
    }

    // MARK: Permission

    /// The first time Ledge talks to Spotify or Music, macOS shows "Ledge wants to control
    /// Spotify". That question has to be asked WITHOUT a time limit: our normal requests give
    /// up after 2 seconds, and when a request gives up, macOS takes the question away too.
    ///
    /// So we ask with Apple's dedicated function on a background thread (it waits for your
    /// answer), and only talk to the player once you've said yes.
    private func hasPermission(_ player: Player) -> Bool {
        if allowed.contains(player) { return true }
        guard !asking.contains(player) else { return false }
        asking.insert(player)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let target = NSAppleEventDescriptor(bundleIdentifier: player.bundleID)
            let status = AEDeterminePermissionToAutomateTarget(
                target.aeDesc,
                AEEventClass(typeWildCard),
                AEEventID(typeWildCard),
                true // show the question if it hasn't been answered yet
            )
            DispatchQueue.main.async {
                guard let self else { return }
                self.asking.remove(player)
                switch status {
                case 0: // allowed
                    self.allowed.insert(player)
                    if self.deniedPlayer == player { self.deniedPlayer = nil }
                    self.pollSoon()
                case -1743: // you said no (we'll check again next time, in case you change it in Settings)
                    self.deniedPlayer = player
                default: // e.g. the app quit while we were asking: just try again later
                    break
                }
            }
        }
        return false
    }

    // MARK: AppleScript runner

    /// Sends a command without waiting for the answer.
    private func runInBackground(_ source: String) {
        scriptQueue.async { [weak self] in
            self?.run(source)
        }
    }

    /// Runs a script and waits for the answer. Only call this on `scriptQueue`.
    @discardableResult
    private func run(_ source: String) -> NSAppleEventDescriptor? {
        dispatchPrecondition(condition: .onQueue(scriptQueue))
        let script: NSAppleScript
        if let cached = scripts[source] {
            script = cached
        } else {
            guard let fresh = NSAppleScript(source: source) else { return nil }
            scripts[source] = fresh
            script = fresh
        }

        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            let code = (error[NSAppleScript.errorNumber] as? Int) ?? 0
            // -1743 means you said "Don't Allow" to controlling the music app.
            if !reportedErrors.contains(code) {
                reportedErrors.insert(code)
                print("AppleScript error \(code): \(error[NSAppleScript.errorMessage] ?? "")")
            }
            return nil
        }
        return result
    }
}
