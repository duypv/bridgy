// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Bridgy",
    platforms: [.macOS(.v13)],
    dependencies: [],
    targets: [
        .target(
            name: "CBridgyShim",
            linkerSettings: [.linkedFramework("PCSC")]
        ),
        .target(name: "BridgyCore"),
        .target(name: "BridgyToken", dependencies: ["BridgyCore", "CBridgyShim"]),
        .executableTarget(name: "bridgy-cli", dependencies: ["BridgyCore", "BridgyToken"]),
        .executableTarget(name: "Bridgy", dependencies: ["BridgyCore", "BridgyToken"]),
        .testTarget(name: "CBridgyShimTests", dependencies: ["CBridgyShim"]),
        .testTarget(name: "BridgyCoreTests", dependencies: ["BridgyCore"]),
        .testTarget(name: "BridgyTokenTests", dependencies: ["BridgyToken"]),
    ]
)
