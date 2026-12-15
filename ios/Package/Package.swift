// swift-tools-version: 5.9
/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import PackageDescription

let package = Package(
    name: "HarmonygramKit",
    platforms: [
        .iOS(.v17),
        .macOS(.v13)
    ],
    products: [
        .library(name: "HarmonygramCore", targets: ["HarmonygramCore"]),
        .library(name: "HarmonygramAPI", targets: ["HarmonygramAPI"])
    ],
    dependencies: [
        // CryptoKit-compatible primitives that also build on Linux, which is what
        // lets CI run the secret-chat tests on ubuntu-latest as well as macOS.
        .package(url: "https://github.com/apple/swift-crypto.git", from: "3.0.0")
    ],
    targets: [
        .target(
            name: "HarmonygramCore",
            dependencies: [
                .product(name: "Crypto", package: "swift-crypto")
            ],
            path: "Sources/HarmonygramCore"
        ),
        .target(
            name: "HarmonygramAPI",
            dependencies: ["HarmonygramCore"],
            path: "Sources/HarmonygramAPI"
        ),
        .testTarget(
            name: "HarmonygramCoreTests",
            dependencies: ["HarmonygramCore"],
            path: "Tests/HarmonygramCoreTests"
        ),
        .testTarget(
            name: "HarmonygramAPITests",
            dependencies: ["HarmonygramAPI", "HarmonygramCore"],
            path: "Tests/HarmonygramAPITests"
        )
    ]
)