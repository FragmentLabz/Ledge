import AppKit

/// Lets the island show on the lock screen.
///
/// macOS draws the lock screen ABOVE every normal window, however high its level.
/// The only way over it is to put the window on a special "space" (like a desktop
/// Space, but invisible) that the window server layers above the lock screen. That's
/// done with SkyLight, the private framework behind macOS's own windows. It's the
/// same trick other notch apps use.
///
/// ⚠️ Private API: Apple doesn't document it and could change it in any macOS
/// update. If anything here is missing, we just skip it and the island behaves as
/// before (hidden by the lock screen).
enum LockScreen {
    private typealias MainConnectionID = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, UnsafeRawPointer?) -> UInt64
    private typealias SpaceSetAbsoluteLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindowsToSpace = @convention(c) (Int32, UInt64, CFArray, Int32) -> Int32

    /// How high the special space sits. The lock screen itself is below this.
    private static let level: Int32 = 400

    private static let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)

    private static func function<T>(_ name: String, as type: T.Type) -> T? {
        guard let skyLight, let symbol = dlsym(skyLight, name) else { return nil }
        return unsafeBitCast(symbol, to: type)
    }

    /// One shared space, created the first time it's needed.
    private static var space: UInt64?
    private static var connection: Int32 = 0

    /// Move `window` onto the above-the-lock-screen space. Returns false if unsupported.
    @discardableResult
    static func show(_ window: NSWindow) -> Bool {
        guard let mainConnection = function("SLSMainConnectionID", as: MainConnectionID.self),
              let createSpace = function("SLSSpaceCreate", as: SpaceCreate.self),
              let setLevel = function("SLSSpaceSetAbsoluteLevel", as: SpaceSetAbsoluteLevel.self),
              let showSpaces = function("SLSShowSpaces", as: ShowSpaces.self),
              let addWindows = function("SLSSpaceAddWindowsAndRemoveFromSpaces", as: AddWindowsToSpace.self) else {
            print("Lock screen: SkyLight functions not found, skipping.")
            return false
        }

        if space == nil {
            connection = mainConnection()
            let newSpace = createSpace(connection, 1, nil)
            guard newSpace != 0 else { return false }
            _ = setLevel(connection, newSpace, level)
            _ = showSpaces(connection, [NSNumber(value: newSpace)] as CFArray)
            space = newSpace
        }
        guard let space else { return false }

        let windows = [NSNumber(value: window.windowNumber)] as CFArray
        return addWindows(connection, space, windows, 7) == 0
    }
}
