import AppKit
import Observation
import SwiftUI

enum OpenMode: String, CaseIterable {
    case hover, click
}

enum BarColour: String, CaseIterable {
    /// A blend of the cover's main colours.
    case gradient
    /// The album cover itself shows through the bars and lyrics.
    case artwork
    /// One colour picked from the album cover.
    case album
    case white
}

enum KeepAwakeMode: String, CaseIterable {
    case off, whilePlaying, always
}

/// Everything you can change in Settings, saved between launches.
///
/// There's one shared copy (`AppSettings.shared`). Because it's @Observable,
/// any view that reads a setting redraws by itself when that setting changes.
@Observable
final class AppSettings {
    static let shared = AppSettings()

    // Opening
    var openMode: OpenMode = .hover
    var hoverDelay: Double = 0.15
    /// 0 = no bounce, 1 = very bouncy.
    var bounciness: Double = 0.5
    var haptics = true
    var keyboardShortcut = true

    // What shows up
    var showMusic = true
    var showVisualiser = true
    var showTimer = true
    var showCalendar = true
    var showVolumeBrightness = true
    var showCharging = true
    var showHeadphones = true
    var showLyrics = true
    var showOnLockScreen = true
    var showLowBattery = true
    var showClaudeCode = true
    /// Blank = no weather.
    var weatherCity = ""
    var keepAwake: KeepAwakeMode = .off

    // Look
    var barColour: BarColour = .gradient

    // Accessibility
    var largerText = false
    var highContrast = false
    var reduceMotion = false

    // The Mac's own accessibility settings (System Settings > Accessibility > Display).
    var systemReduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    var systemIncreaseContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast

    /// Called after any setting changes, so the app can react (start/stop the visualiser, etc).
    @ObservationIgnored var onChange: (() -> Void)?
    private let defaults = UserDefaults.standard
    @ObservationIgnored private var observer: NSObjectProtocol?

    private init() {
        load()
        // Follow the Mac's Reduce Motion / Increase Contrast if they change while Ledge is open.
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.systemReduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            self.systemIncreaseContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            self.onChange?()
        }
    }

    // MARK: Values the views use

    /// Your setting OR the Mac's setting.
    var effectiveReduceMotion: Bool { reduceMotion || systemReduceMotion }
    var effectiveHighContrast: Bool { highContrast || systemIncreaseContrast }

    /// How see-through the grey "secondary" text is. Higher = easier to read.
    var secondaryOpacity: Double { effectiveHighContrast ? 0.88 : 0.6 }
    /// Background of the small pill buttons.
    var pillOpacity: Double { effectiveHighContrast ? 0.3 : 0.14 }
    var textScale: CGFloat { largerText ? 1.2 : 1.0 }

    /// The island's animation: a spring normally, a quick plain fade-size with Reduce Motion.
    var animation: Animation {
        if effectiveReduceMotion { return .easeInOut(duration: 0.18) }
        return .spring(response: 0.42, dampingFraction: 0.95 - 0.4 * bounciness)
    }

    // MARK: Bindings for the Settings window

    /// A two-way connection between a control (toggle, slider...) and a setting,
    /// which also saves every change.
    func binding<T>(_ keyPath: ReferenceWritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(
            get: { self[keyPath: keyPath] },
            set: { newValue in
                self[keyPath: keyPath] = newValue
                self.save()
                self.onChange?()
            }
        )
    }

    // MARK: Saving (UserDefaults = a small built-in settings store every Mac app gets)

    /// Bumped when a new default should replace an older saved choice.
    private let settingsVersion = 3

    private func load() {
        if let raw = defaults.string(forKey: "openMode"), let mode = OpenMode(rawValue: raw) { openMode = mode }
        if let raw = defaults.string(forKey: "barColour"), let colour = BarColour(rawValue: raw) { barColour = colour }
        hoverDelay = defaults.object(forKey: "hoverDelay") as? Double ?? hoverDelay
        bounciness = defaults.object(forKey: "bounciness") as? Double ?? bounciness
        haptics = defaults.object(forKey: "haptics") as? Bool ?? haptics
        keyboardShortcut = defaults.object(forKey: "keyboardShortcut") as? Bool ?? keyboardShortcut
        showMusic = defaults.object(forKey: "showMusic") as? Bool ?? showMusic
        showVisualiser = defaults.object(forKey: "showVisualiser") as? Bool ?? showVisualiser
        showTimer = defaults.object(forKey: "showTimer") as? Bool ?? showTimer
        showCalendar = defaults.object(forKey: "showCalendar") as? Bool ?? showCalendar
        showVolumeBrightness = defaults.object(forKey: "showVolumeBrightness") as? Bool ?? showVolumeBrightness
        showCharging = defaults.object(forKey: "showCharging") as? Bool ?? showCharging
        showHeadphones = defaults.object(forKey: "showHeadphones") as? Bool ?? showHeadphones
        showLyrics = defaults.object(forKey: "showLyrics") as? Bool ?? showLyrics
        showOnLockScreen = defaults.object(forKey: "showOnLockScreen") as? Bool ?? showOnLockScreen
        showLowBattery = defaults.object(forKey: "showLowBattery") as? Bool ?? showLowBattery
        showClaudeCode = defaults.object(forKey: "showClaudeCode") as? Bool ?? showClaudeCode
        weatherCity = defaults.string(forKey: "weatherCity") ?? weatherCity
        if let raw = defaults.string(forKey: "keepAwake"), let mode = KeepAwakeMode(rawValue: raw) { keepAwake = mode }
        largerText = defaults.object(forKey: "largerText") as? Bool ?? largerText
        highContrast = defaults.object(forKey: "highContrast") as? Bool ?? highContrast
        reduceMotion = defaults.object(forKey: "reduceMotion") as? Bool ?? reduceMotion

        // Version 3 made "Album gradient" the default for the bars and lyrics. Settings saved
        // before it existed only say "Album art colour"/"Album artwork" because those were
        // the old defaults, so move them over once. Anything picked after this is kept.
        if defaults.integer(forKey: "settingsVersion") < settingsVersion {
            if barColour == .album || barColour == .artwork { barColour = .gradient }
            defaults.set(barColour.rawValue, forKey: "barColour")
            defaults.set(settingsVersion, forKey: "settingsVersion")
        }
    }

    private func save() {
        defaults.set(openMode.rawValue, forKey: "openMode")
        defaults.set(barColour.rawValue, forKey: "barColour")
        defaults.set(hoverDelay, forKey: "hoverDelay")
        defaults.set(bounciness, forKey: "bounciness")
        defaults.set(haptics, forKey: "haptics")
        defaults.set(keyboardShortcut, forKey: "keyboardShortcut")
        defaults.set(showMusic, forKey: "showMusic")
        defaults.set(showVisualiser, forKey: "showVisualiser")
        defaults.set(showTimer, forKey: "showTimer")
        defaults.set(showCalendar, forKey: "showCalendar")
        defaults.set(showVolumeBrightness, forKey: "showVolumeBrightness")
        defaults.set(showCharging, forKey: "showCharging")
        defaults.set(showHeadphones, forKey: "showHeadphones")
        defaults.set(showLyrics, forKey: "showLyrics")
        defaults.set(showOnLockScreen, forKey: "showOnLockScreen")
        defaults.set(showLowBattery, forKey: "showLowBattery")
        defaults.set(showClaudeCode, forKey: "showClaudeCode")
        defaults.set(weatherCity, forKey: "weatherCity")
        defaults.set(keepAwake.rawValue, forKey: "keepAwake")
        defaults.set(largerText, forKey: "largerText")
        defaults.set(highContrast, forKey: "highContrast")
        defaults.set(reduceMotion, forKey: "reduceMotion")
    }
}
