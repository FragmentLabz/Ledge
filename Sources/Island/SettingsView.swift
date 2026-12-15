import SwiftUI

/// The Settings window (right-click the island → Settings…).
struct SettingsView: View {
    let settings: AppSettings
    let model: IslandModel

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
                Toggle("Open and close with ⌃⌥I", isOn: settings.binding(\.keyboardShortcut))
            } header: {
                Text("Opening")
            } footer: {
                Text("⌃⌥I works from any app, so you never have to aim for the notch.")
            }

            Section("Show") {
                Toggle("Music", isOn: settings.binding(\.showMusic))
                Toggle("Live audio visualiser", isOn: settings.binding(\.showVisualiser))
                    .disabled(!settings.showMusic)
                Toggle("Timer", isOn: settings.binding(\.showTimer))
                Toggle("Next calendar event", isOn: settings.binding(\.showCalendar))
                Toggle("Volume and brightness pop-ups", isOn: settings.binding(\.showVolumeBrightness))
                Toggle("Charging glow", isOn: settings.binding(\.showCharging))
            }

            Section("Look") {
                Picker("Equaliser colour", selection: settings.binding(\.barColour)) {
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
                Text("Island also follows Reduce Motion and Increase Contrast in System Settings → Accessibility → Display. Reduce motion swaps the bounce for a fade and keeps the equaliser still.")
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
        .frame(width: 480, height: 640)
    }
}
