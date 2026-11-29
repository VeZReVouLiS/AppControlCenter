// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Rafi",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "Rafi",
            path: "Sources/Rafi",
            linkerSettings: [.linkedFramework("Carbon")]
        )
    ]
)
