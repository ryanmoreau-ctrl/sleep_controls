// swift-tools-version: 6.0
import Foundation
import PackageDescription

var testSwiftSettings: [SwiftSetting] = []
let cltTestingMacroPlugin = "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"
if FileManager.default.fileExists(atPath: cltTestingMacroPlugin) {
    testSwiftSettings.append(.unsafeFlags(["-load-plugin-library", cltTestingMacroPlugin]))
}

let package = Package(
    name: "SleepControls",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "SleepControlsCore",
            targets: ["SleepControlsCore"]
        ),
        .executable(
            name: "SleepControls",
            targets: ["SleepControls"]
        )
    ],
    targets: [
        .target(
            name: "SleepControlsCore",
            path: "Sources/SleepControlsCore"
        ),
        .executableTarget(
            name: "SleepControls",
            dependencies: ["SleepControlsCore"],
            path: "Sources/SleepControls"
        ),
        .testTarget(
            name: "SleepControlsTests",
            dependencies: ["SleepControlsCore"],
            path: "Tests/SleepControlsTests",
            swiftSettings: testSwiftSettings
        )
    ]
)
