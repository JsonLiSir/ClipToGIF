// swift-tools-version: 5.9
import Foundation
import PackageDescription

let infoPlist = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .appendingPathComponent("Info.plist")

let package = Package(
    name: "ClipToGIF",
    defaultLocalization: "en",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "ClipToGIF", resources: [.process("Resources")], linkerSettings: [
            // Xcode can also run the package as a standalone Mach-O executable.
            .unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
                          "-Xlinker", "__info_plist", "-Xlinker", infoPlist.path])
        ])
    ]
)
