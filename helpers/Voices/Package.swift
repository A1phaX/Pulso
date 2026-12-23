// swift-tools-version: 6.2
import PackageDescription

// Kept apart from PULSO itself: it runs as its own program, so its memory is free again as soon as it is done.
let package = Package(
    name: "pulso-voices", platforms: [.macOS(.v26)],
    dependencies: [.package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.8", traits: ["Diarizer"])],
    targets: [.executableTarget(name: "pulso-voices", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")], swiftSettings: [.swiftLanguageMode(.v5)])]
)
