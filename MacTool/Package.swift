// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ZZZHuntTool",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "ZZZHuntTool",
            resources: [.copy("Resources")]
        )
    ]
)
