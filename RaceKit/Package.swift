// swift-tools-version: 6.0
import Foundation
import PackageDescription

// racekit-demo gets an embedded Info.plist: macOS stops a command line tool that uses Bluetooth without
// NSBluetoothAlwaysUsageDescription, even when run from Terminal.
let demoPlist = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("Sources/racekit-demo/Info.plist").path

let package = Package(
    name: "RaceKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "RaceKit", targets: ["RaceKit"]),
        .executable(name: "racekit-demo", targets: ["racekit-demo"]),
    ],
    targets: [
        // The EQ fit (PEQFit) runs on every slider move; keep it fast in debug builds of the app too.
        .target(name: "RaceKit", swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]),
        // macOS command line demo to try the CoreBluetooth path from Terminal.
        .executableTarget(name: "racekit-demo", dependencies: ["RaceKit"], exclude: ["Info.plist"],
                          linkerSettings: [.unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
                                                         "-Xlinker", "__info_plist", "-Xlinker", demoPlist])]),
        .testTarget(name: "RaceKitTests", dependencies: ["RaceKit"]),
    ]
)
