// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Gugu",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "Gugu",
            path: "Sources/Gugu",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
