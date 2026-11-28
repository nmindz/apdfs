// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "apdfs",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "apdfs", targets: ["apdfs"]),
    ],
    targets: [
        .target(name: "APDFSCore"),
        .executableTarget(name: "apdfs", dependencies: ["APDFSCore"]),
        .testTarget(name: "APDFSCoreTests", dependencies: ["APDFSCore"]),
    ]
)
