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
        // Same binary and checksum as the upstream Sparkle 2.11.0 Swift package.
        .binaryTarget(
            name: "Sparkle",
            url: "https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/"
                + "Sparkle-for-Swift-Package-Manager.zip",
            checksum: "f5328479d1cc4474e22ee872b4bba05f1db736490aedf9edfa50cf07f98a6c15"),
        .target(name: "FoxpinCore"),
        .target(
            name: "FoxpinAudio",
            dependencies: [
                "FoxpinCore", .product(name: "FluidAudio", package: "FluidAudio"),
            ]),
        .target(name: "FoxpinMac", dependencies: ["FoxpinCore"]),
        .executableTarget(
            name: "FoxpinApp",
            dependencies: [
                "FoxpinCore", "FoxpinAudio", "FoxpinMac", "Sparkle",
            ],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        .executableTarget(name: "FoxpinCLI", dependencies: ["FoxpinCore", "FoxpinAudio"]),
        .testTarget(name: "FoxpinCoreTests", dependencies: ["FoxpinCore", "FoxpinAudio", "FoxpinMac"]),
    ],
    swiftLanguageModes: [.v5]
)
