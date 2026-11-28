// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Sensei",
    platforms: [.macOS(.v13)],
    targets: [
        // All decisions live here. Foundation only, no OS permissions, fully self-tested.
        .target(name: "SenseiCore"),
        // The event hot path: tap, AX probe, and the Gate between them and the Judge. No UI.
        .target(name: "SenseiTap", dependencies: ["SenseiCore"]),
        // The macOS app: toast, menu bar, files.
        .executableTarget(name: "Sensei", dependencies: ["SenseiCore", "SenseiTap"]),
        // Self-tests: Judge rules + the Gate with synthetic CGEvents and a fake prober.
        .executableTarget(name: "SenseiCheck", dependencies: ["SenseiCore", "SenseiTap"]),
        // End-to-end test against a real menu in another process (needs Accessibility).
        .executableTarget(name: "SenseiE2E", dependencies: ["SenseiCore", "SenseiTap"]),
        // The app SenseiE2E clicks on: pops up a menu, logs which items fire.
        .executableTarget(name: "MenuTarget"),
    ]
)
