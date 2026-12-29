// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Panestro",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "PanestroCore"),
        .executableTarget(
            name: "Panestro",
            dependencies: ["PanestroCore"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "PanestroCoreTests", dependencies: ["PanestroCore"], resources: [.copy("Fixtures")]),
    ]
)
