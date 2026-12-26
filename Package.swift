// swift-tools-version: 5.9
import Foundation
import PackageDescription

let isAppStoreBuild = ProcessInfo.processInfo.environment["TIMELIST_APP_STORE"] == "1"
let timelistSwiftSettings: [SwiftSetting] = isAppStoreBuild ? [.define("APP_STORE")] : []

let package = Package(
    name: "Timelist",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(
            name: "Timelist",
            targets: ["Timelist"]
        )
    ],
    targets: [
        .executableTarget(
            name: "Timelist",
            path: "Sources/Timelist",
            resources: [
                .process("Resources")
            ],
            swiftSettings: timelistSwiftSettings
        ),
        .testTarget(name: "TimelistTests", dependencies: ["Timelist"])
    ]
)
