// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "Foxpin",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "FoxpinApp", targets: ["FoxpinApp"]),
        .executable(name: "foxpin", targets: ["FoxpinCLI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.17.7", traits: [])
    ],
    targets: [
        .target(name: "FoxpinCore"),
        .target(
            name: "FoxpinAudio",
            dependencies: [
                "FoxpinCore", .product(name: "FluidAudio", package: "FluidAudio"),
            ]),
        .target(name: "FoxpinMac", dependencies: ["FoxpinCore"]),
        .executableTarget(name: "FoxpinApp", dependencies: ["FoxpinCore", "FoxpinAudio", "FoxpinMac"]),
        .executableTarget(name: "FoxpinCLI", dependencies: ["FoxpinCore", "FoxpinAudio"]),
        .testTarget(name: "FoxpinCoreTests", dependencies: ["FoxpinCore", "FoxpinAudio", "FoxpinMac"]),
    ],
    swiftLanguageModes: [.v5]
)
