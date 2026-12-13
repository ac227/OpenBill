// swift-tools-version: 6.0
import Foundation
import PackageDescription

// Swift Testing ships its macro plugin in a `testing` subdirectory of the
// toolchain. SwiftPM sometimes fails to pass that search path when building
// with the Command Line Tools, so add it explicitly when it exists.
let testingPluginPaths = [
    "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing",
    "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins",
    "/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/host/plugins/testing",
    "/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/host/plugins"
].filter { FileManager.default.fileExists(atPath: $0) }

let testSwiftSettings: [SwiftSetting] = [.swiftLanguageMode(.v5)]
    + testingPluginPaths.flatMap { [.unsafeFlags(["-plugin-path", $0])] }

let package = Package(
    name: "OpenBill",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "OpenBillCore", targets: ["OpenBillCore"]),
        .executable(name: "OpenBill", targets: ["OpenBill"])
    ],
    dependencies: [
        .package(url: "https://github.com/vapor/postgres-nio.git", from: "1.21.0"),
        .package(url: "https://github.com/apple/swift-log.git", from: "1.5.3")
    ],
    targets: [
        .target(
            name: "OpenBillCore",
            dependencies: [
                .product(name: "PostgresNIO", package: "postgres-nio"),
                .product(name: "Logging", package: "swift-log")
            ],
            resources: [
                .copy("Resources/migrations")
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "OpenBill",
            dependencies: ["OpenBillCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "OpenBillCoreTests",
            dependencies: ["OpenBillCore"],
            swiftSettings: testSwiftSettings
        )
    ]
)
