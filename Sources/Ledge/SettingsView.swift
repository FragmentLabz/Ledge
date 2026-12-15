import SwiftUI

/// The Settings window (right-click the island → Settings…).
struct SettingsView: View {
    let settings: AppSettings
    let model: LedgeModel

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    }

    var body: some View {
        Form {
            Section {
                Picker("Open the island by", selection: settings.binding(\.openMode)) {
                    Text("Hovering over the notch").tag(OpenMode.hover)
                    Text("Clicking the notch").tag(OpenMode.click)
                }

                if settings.openMode == .hover {
                    Slider(value: settings.binding(\.hoverDelay), in: 0...0.6) {
                        Text("Hover delay")
                    } minimumValueLabel: {
                        Text("Instant")
                    } maximumValueLabel: {
                        Text("Slow")
                    }
                }

                Slider(value: settings.binding(\.bounciness), in: 0...1) {
                    Text("Bounciness")
                } minimumValueLabel: {
                    Text("Calm")
                } maximumValueLabel: {
                    Text("Bouncy")
                }
                .disabled(settings.effectiveReduceMotion)

                Toggle("Tap the trackpad when it opens", isOn: settings.binding(\.haptics))
                Toggle("Open and close with ⌃⌥L", isOn: settings.binding(\.keyboardShortcut))
            } header: {
                Text("Opening")
            } footer: {
                Text("⌃⌥L works from any app, so you never have to aim for the notch.")
            }

            Section("Show") {
                Toggle("Music", isOn: settings.binding(\.showMusic))
                Toggle("Live audio visualiser", isOn: settings.binding(\.showVisualiser))
                    .disabled(!settings.showMusic)
                Toggle("Timer", isOn: settings.binding(\.showTimer))
                Toggle("Next calendar event", isOn: settings.binding(\.showCalendar))
                Toggle("Volume and brightness pop-ups", isOn: settings.binding(\.showVolumeBrightness))
                Toggle("Charging glow", isOn: settings.binding(\.showCharging))
                Toggle("Low battery alerts (20% and 10%)", isOn: settings.binding(\.showLowBattery))
                Toggle("Headphone and AirPods battery", isOn: settings.binding(\.showHeadphones))
                Toggle("Lyrics button", isOn: settings.binding(\.showLyrics))
                    .disabled(!settings.showMusic)
            }

            Section {
                TextField("City", text: settings.binding(\.weatherCity), prompt: Text("e.g. London"))
            } header: {
                Text("Weather")
            } footer: {
                Text("Leave blank to hide the weather. Uses the free Open-Meteo service, so Ledge never needs your location.")
            }

            Section {
                Toggle("Show Claude Code in the notch", isOn: settings.binding(\.showClaudeCode))
                HStack {
                    Button(ClaudeCodeSetup.isInstalled ? "Reinstall Claude Code hooks" : "Set up Claude Code") {
                        model.installClaudeHooks()
                    }
                    if let message = model.claudeSetupMessage {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Claude Code")
            } footer: {
                Text("Adds a small hook to ~/.claude/settings.json (a backup of the original is saved next to it), so the notch shows when Claude Code is working, needs you, or is done.")
            }

            Section("Display") {
                Picker("Keep display awake", selection: settings.binding(\.keepAwake)) {
                    Text("Never").tag(KeepAwakeMode.off)
                    Text("While music plays").tag(KeepAwakeMode.whilePlaying)
                    Text("Always").tag(KeepAwakeMode.always)
                }
            }

            Section {
                Toggle("Show on the lock screen", isOn: settings.binding(\.showOnLockScreen))
            } header: {
                Text("Lock screen")
            } footer: {
                Text("While your Mac is locked, Ledge only shows music, battery, charging and timers. Your calendar stays hidden.")
            }

            Section("Look") {
                Picker("Bars, progress and lyrics", selection: settings.binding(\.barColour)) {
                    Text("Album gradient").tag(BarColour.gradient)
                    Text("Album artwork").tag(BarColour.artwork)
                    Text("Album art colour").tag(BarColour.album)
                    Text("White").tag(BarColour.white)
                }
            }

            Section {
                Toggle("Larger text", isOn: settings.binding(\.largerText))
                Toggle("Higher contrast", isOn: settings.binding(\.highContrast))
                Toggle("Reduce motion", isOn: settings.binding(\.reduceMotion))
            } header: {
                Text("Accessibility")
            } footer: {
                Text("Ledge also follows Reduce Motion and Increase Contrast in System Settings → Accessibility → Display. Reduce motion swaps the bounce for a fade and keeps the equaliser still.")
            }

            Section("General") {
                if model.canLaunchAtLogin {
                    Toggle("Open at Login", isOn: Binding(
                        get: { model.launchAtLogin },
                        set: { model.setLaunchAtLogin($0) }
                    ))
                }
                LabeledContent("Version", value: version)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 720)
    }
}
