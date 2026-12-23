// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Pulso",
    platforms: [.macOS(.v26)],
    products: [.library(name: "PulsoKit", targets: ["PulsoKit"]), .executable(name: "pulso", targets: ["pulso"])],
    targets: [
        .target(name: "PulsoKit", swiftSettings: [.swiftLanguageMode(.v5)], linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "pulso", dependencies: ["PulsoKit"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "PulsoApp", dependencies: ["PulsoKit"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "PulsoKitTests", dependencies: ["PulsoKit"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
