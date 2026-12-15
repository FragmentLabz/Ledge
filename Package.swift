// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Island",
    // 14.2 is the first macOS with Core Audio process taps (used by the visualiser).
    platforms: [.macOS("14.2")],
    targets: [
        .executableTarget(name: "Island", path: "Sources/Island")
    ]
)
