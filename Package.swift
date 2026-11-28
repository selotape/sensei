// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Sensei",
    platforms: [.macOS(.v13)],
    targets: [
        // All decisions live here. Foundation only, no OS permissions, fully self-tested.
        .target(name: "SenseiCore"),
        // The macOS app: event tap, accessibility probe, toast, menu bar, files.
        .executableTarget(name: "Sensei", dependencies: ["SenseiCore"]),
        // Self-test runner (an executable, so it works with only the Command Line Tools).
        .executableTarget(name: "SenseiCheck", dependencies: ["SenseiCore"]),
    ]
)
