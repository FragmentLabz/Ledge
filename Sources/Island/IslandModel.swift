import AppKit
import Observation
import SwiftUI
import ServiceManagement

/// Short pop-ups that take over the closed island for a moment.
enum Transient: Equatable {
    case volume(Float, muted: Bool)
    case brightness(Float)
    case charging(Int)
    case timerDone
}

/// What the closed island is showing beside the notch, most important first.
enum ActivityKind: Equatable {
    case idle, music, timer, volume, brightness, charging, timerDone
}

/// All the island's state lives here instead of in SwiftUI's @State.
/// @Observable means SwiftUI automatically redraws any view that reads a
/// property when that property changes - no property wrappers needed in the views.
@Observable
final class IslandModel {
    var expanded = false
    /// When music is loaded the open island shows the player; this flips to the
    /// home page (clock, calendar, timer) instead.
    var showHome = false
    var transient: Transient?

    let battery = BatteryMonitor()
    let music = MusicController()
    let visualiser = AudioVisualiser()
    let timer = CountdownTimer()
    let calendar = CalendarMonitor()
    let settings = AppSettings.shared
    private let hud = SystemHUDMonitor()

    /// Set by the app delegate: opens the Settings window.
    @ObservationIgnored var onOpenSettings: (() -> Void)?
    @ObservationIgnored private var transientToken = UUID()
    @ObservationIgnored private var pendingOpen: DispatchWorkItem?
    @ObservationIgnored private var hotKey: HotKey?

    init() {
        music.onPlayingChanged = { [weak self] _ in
            self?.updateVisualiser()
        }
        battery.onPluggedIn = { [weak self] level in
            guard let self, self.settings.showCharging else { return }
            self.flash(.charging(level), for: 3)
        }
        timer.onFinish = { [weak self] in
            NSSound(named: "Glass")?.play()
            self?.flash(.timerDone, for: 6)
        }
        hud.onVolume = { [weak self] level, muted in
            guard let self, self.settings.showVolumeBrightness else { return }
            self.flash(.volume(level, muted: muted), for: 1.5)
        }
        hud.onBrightness = { [weak self] level in
            guard let self, self.settings.showVolumeBrightness else { return }
            self.flash(.brightness(level), for: 1.5)
        }
        hud.start()

        // Re-check things whenever a setting (or the Mac's accessibility setting) changes.
        settings.onChange = { [weak self] in
            self?.updateVisualiser()
            self?.updateHotKey()
        }
        updateVisualiser()
        updateHotKey()
    }

    /// Only listen to the audio while music plays AND the bars are actually wanted.
    /// With Reduce Motion the bars stay still, so there's nothing to listen for.
    private func updateVisualiser() {
        let wanted = music.isPlaying
            && settings.showMusic
            && settings.showVisualiser
            && !settings.effectiveReduceMotion
        if wanted {
            visualiser.start()
        } else {
            visualiser.stop()
        }
    }

    private func updateHotKey() {
        if settings.keyboardShortcut {
            if hotKey == nil {
                hotKey = HotKey { [weak self] in self?.toggle() }
            }
        } else {
            hotKey = nil
        }
    }

    // MARK: Opening and closing

    /// Hover mode: opening waits a moment (Settings → Hover delay), so the island
    /// doesn't pop open every time your mouse passes through the menu bar.
    /// Both modes: moving the mouse away closes it straight away.
    func hoverChanged(_ hovering: Bool) {
        pendingOpen?.cancel()
        if hovering {
            guard settings.openMode == .hover else { return }
            let open = DispatchWorkItem { [weak self] in
                self?.open()
            }
            pendingOpen = open
            DispatchQueue.main.asyncAfter(deadline: .now() + settings.hoverDelay, execute: open)
        } else {
            close()
        }
    }

    /// Click on the island, the ⌃⌥I shortcut, or VoiceOver's "open" action.
    func toggle() {
        pendingOpen?.cancel()
        if expanded {
            close()
        } else {
            open()
        }
    }

    func open() {
        guard !expanded else { return }
        withAnimation(settings.animation) { expanded = true }
        if settings.haptics {
            // A light tap on the trackpad, like a Force Touch click.
            // (Only felt while a finger is on the trackpad.)
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    func close() {
        guard expanded else { return }
        withAnimation(settings.animation) {
            expanded = false
            showHome = false
        }
    }

    /// Show a pop-up, then hide it after `seconds`.
    /// Each flash gets a token, so an older flash can't hide a newer one early
    /// (e.g. holding the volume key keeps the bar up).
    func flash(_ value: Transient, for seconds: Double) {
        transient = value
        let token = UUID()
        transientToken = token
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.transientToken == token else { return }
            self.transient = nil
        }
    }

    // MARK: What the closed island shows

    var activityKind: ActivityKind {
        if let transient {
            switch transient {
            case .volume: return .volume
            case .brightness: return .brightness
            case .charging: return .charging
            case .timerDone: return .timerDone
            }
        }
        if settings.showTimer && timer.isActive { return .timer }
        if showsMusic && music.isPlaying { return .music }
        return .idle
    }

    /// Music is turned on in Settings and Spotify/Music has a song loaded.
    var showsMusic: Bool { settings.showMusic && music.hasTrack }

    /// The 0...1 level for the volume or brightness bar.
    var hudLevel: Float {
        switch transient {
        case .volume(let level, _)?: return level
        case .brightness(let level)?: return level
        default: return 0
        }
    }

    var hudMuted: Bool {
        if case .volume(_, let muted)? = transient { return muted }
        return false
    }

    var chargingLevel: Int {
        if case .charging(let level)? = transient { return level }
        return battery.level
    }

    // MARK: Open at Login

    var launchAtLogin = SMAppService.mainApp.status == .enabled

    /// Open at Login only works for a real .app (built with make-app.sh).
    /// Under `swift run` there's no app bundle, so there's no bundle ID.
    var canLaunchAtLogin: Bool { Bundle.main.bundleIdentifier != nil }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            print("Couldn't change Open at Login: \(error)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
