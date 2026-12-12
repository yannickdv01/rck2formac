// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "RaceCalibrationStudio",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "RCKCore", targets: ["RCKCore"]),
        .executable(name: "RaceCalibrationStudio", targets: ["RaceCalibrationStudio"]),
    ],
    targets: [
        .target(name: "RCKCore"),
        .target(
            name: "SerialSupport",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "RaceCalibrationStudio",
            dependencies: ["RCKCore", "SerialSupport"],
            linkerSettings: [
                .linkedFramework("IOKit")
            ]
        ),
        .testTarget(
            name: "RCKCoreTests",
            dependencies: ["RCKCore"]
        ),
        .testTarget(
            name: "VehicleDiagnosticsTests",
            dependencies: ["RaceCalibrationStudio", "RCKCore"]
        ),
    ]
)
