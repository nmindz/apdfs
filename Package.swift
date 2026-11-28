// swift-tools-version:6.0
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Evandro Camargo
import PackageDescription

let package = Package(
    name: "apdfs",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "apdfs", targets: ["apdfs"]),
    ],
    dependencies: [
        // Documentation only: the man page is generated from APDFSCommand; parsing stays df-compatible.
        .package(url: "https://github.com/apple/swift-argument-parser.git", exact: "1.8.2"),
    ],
    targets: [
        .target(
            name: "APDFSCore",
            dependencies: [.product(name: "ArgumentParser", package: "swift-argument-parser")]
        ),
        .executableTarget(
            name: "apdfs",
            dependencies: ["APDFSCore", .product(name: "ArgumentParser", package: "swift-argument-parser")]
        ),
        .testTarget(name: "APDFSCoreTests", dependencies: ["APDFSCore"]),
    ]
)
