// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AppControlCenter",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "AppControlCenter",
            path: "Sources/AppControlCenter",
            linkerSettings: [.linkedFramework("Carbon")]
        )
    ]
)
