// swift-tools-version:5.3
import PackageDescription

let package = Package(
    name: "IPALoader",
    platforms: [.macOS(.v11)],
    targets: [
        .target(name: "IPALoader", path: "Sources/IPALoader")
    ]
)
