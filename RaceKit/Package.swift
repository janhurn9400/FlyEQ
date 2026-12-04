// swift-tools-version: 6.0
import PackageDescription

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
        .executableTarget(name: "racekit-demo", dependencies: ["RaceKit"]),
        .testTarget(name: "RaceKitTests", dependencies: ["RaceKit"]),
    ]
)
