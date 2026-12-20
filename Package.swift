// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Sidenote",
    platforms: [.macOS("15.0")],
    targets: [
        .executableTarget(name: "Sidenote"),
        .testTarget(name: "SidenoteTests", dependencies: ["Sidenote"])
    ]
)
