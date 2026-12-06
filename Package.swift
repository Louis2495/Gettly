// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GettlyCore",
    products: [.library(name: "GettlyCore", targets: ["GettlyCore"])],
    targets: [
        .target(name: "GettlyCore", path: "Gettly",
                exclude: ["GettlyApp.swift", "Views", "Assets.xcassets", "Info.plist",
                          "Services/Alerts.swift", "Services/BoardStore.swift", "Services/VoiceCapture.swift", "Services/VoiceShortcut.swift"],
                sources: ["Models/Models.swift", "Services/VoiceCommands.swift"]),
        .testTarget(name: "GettlyCoreTests", dependencies: ["GettlyCore"], path: "Tests")
    ]
)
