import AppKit
import SwiftUI

// A borderless panel that floats over the menu bar.
// It can never become the "active" window, so hovering it doesn't steal focus
// from whatever app you're using.
final class LedgePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    // By default macOS pushes windows down so they don't cover the menu bar.
    // We want to sit right on top of it, so we skip that rule.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// The view that hosts SwiftUI inside the panel.
/// `acceptsFirstMouse` = true means a click on a button works straight away,
/// instead of the first click being spent "focusing" the window.
final class LedgeHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panel: LedgePanel?
    private var settingsWindow: NSWindow?
    private let model = LedgeModel()

    // The panel is a fixed-size transparent box hanging from the top of the screen.
    // SwiftUI draws the black island inside it and animates its size.
    // Clicks on the transparent parts pass straight through to whatever is underneath.
    private let panelSize = CGSize(width: 760, height: 280)

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory) // no Dock icon, like a menu bar app
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.onOpenSettings = { [weak self] in self?.showSettings() }
        model.onLockScreenSettingChanged = { [weak self] in self?.screensChanged() }
        createPanel()

        // Plugging in a monitor or changing resolution moves the notch, so rebuild.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    /// A normal window with the SwiftUI Settings form inside. Created once and reused.
    private func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 640),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.title = "Ledge Settings"
            window.isReleasedWhenClosed = false // keep it around so reopening is instant
            window.contentView = NSHostingView(rootView: SettingsView(settings: AppSettings.shared, model: model))
            window.center()
            settingsWindow = window
        }
        // Ledge has no Dock icon, so we have to bring ourselves to the front for the window to show.
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    /// macOS hands us ledge:// links here (sent by the Claude Code hook script).
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { model.handle(url) }
    }

    @objc private func screensChanged() {
        panel?.close()
        createPanel()
    }

    private func createPanel() {
        // Prefer the built-in display (the one with a notch).
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main else {
            return
        }
        let notch = Self.notchSize(on: screen)

        let frame = NSRect(
            x: screen.frame.midX - panelSize.width / 2,
            y: screen.frame.maxY - panelSize.height,
            width: panelSize.width,
            height: panelSize.height
        )

        let panel = LedgePanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.acceptsMouseMovedEvents = true
        // Above the menu bar, so the island covers it.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        // Show on every desktop/Space, and over full-screen apps too.
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

        let hosting = LedgeHostingView(rootView: LedgeView(notch: notch, model: model).environment(\.colorScheme, .dark))
        hosting.sizingOptions = [] // don't let SwiftUI resize the window
        hosting.frame = NSRect(origin: .zero, size: panelSize)
        panel.contentView = hosting

        panel.orderFrontRegardless()
        self.panel = panel

        // Lift the island above the lock screen (see LockScreen.swift).
        if AppSettings.shared.showOnLockScreen {
            LockScreen.show(panel)
        }
    }

    /// Works out how big the physical notch is.
    /// macOS tells us the menu bar areas to the left and right of the notch,
    /// so the notch is whatever width is left over in the middle.
    static func notchSize(on screen: NSScreen) -> CGSize {
        let top = screen.safeAreaInsets.top
        if top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            return CGSize(width: screen.frame.width - left.width - right.width, height: top)
        }
        // No notch (external monitor): pretend there's one.
        return CGSize(width: 190, height: 32)
    }
}
