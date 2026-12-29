// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Worklight",
    platforms: [.macOS("15.0")],
    targets: [
        .executableTarget(name: "Worklight", resources: [.copy("Resources")], swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "WorklightTests", dependencies: ["Worklight"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
