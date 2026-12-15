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
    private let hud = SystemHUDMonitor()

    @ObservationIgnored private var transientToken = UUID()
    @ObservationIgnored private var pendingOpen: DispatchWorkItem?

    init() {
        // Only listen to the audio while music is actually playing.
        music.onPlayingChanged = { [weak self] playing in
            guard let self else { return }
            if playing {
                self.visualiser.start()
            } else {
                self.visualiser.stop()
            }
        }
        // Music might already be playing when the app opens.
        if music.isPlaying { visualiser.start() }

        battery.onPluggedIn = { [weak self] level in
            self?.flash(.charging(level), for: 3)
        }
        timer.onFinish = { [weak self] in
            NSSound(named: "Glass")?.play()
            self?.flash(.timerDone, for: 6)
        }
        hud.onVolume = { [weak self] level, muted in
            self?.flash(.volume(level, muted: muted), for: 1.5)
        }
        hud.onBrightness = { [weak self] level in
            self?.flash(.brightness(level), for: 1.5)
        }
        hud.start()
    }

    // MARK: Hover

    /// Opening waits 0.15 s, so the island doesn't pop open every time your mouse
    /// just passes through the menu bar. Closing happens straight away.
    func hoverChanged(_ hovering: Bool, animation: Animation) {
        pendingOpen?.cancel()
        if hovering {
            let open = DispatchWorkItem { [weak self] in
                guard let self, !self.expanded else { return }
                withAnimation(animation) { self.expanded = true }
                // A light tap on the trackpad, like a Force Touch click.
                // (Only felt while a finger is on the trackpad - which it is when hovering.)
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
            pendingOpen = open
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: open)
        } else {
            withAnimation(animation) {
                expanded = false
                showHome = false
            }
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
        if timer.isActive { return .timer }
        if music.hasTrack && music.isPlaying { return .music }
        return .idle
    }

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
