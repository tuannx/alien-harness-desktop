// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "AlienHarnessADE",
  platforms: [.macOS(.v14)],
  products: [
    .executable(name: "AlienHarnessADE", targets: ["AlienHarnessADE"])
  ],
  targets: [
    .target(
      name: "AlienHarnessADECore",
      path: "Sources/AlienHarnessADECore",
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
    .target(
      name: "AlienHarnessADELib",
      dependencies: ["AlienHarnessADECore"],
      path: "Sources/AlienHarnessADE",
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
    .executableTarget(
      name: "AlienHarnessADE",
      dependencies: ["AlienHarnessADELib"],
      path: "Sources/AlienHarnessADEApp",
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
    .testTarget(
      name: "AlienHarnessADETests",
      dependencies: ["AlienHarnessADELib", "AlienHarnessADECore"],
      path: "Tests/AlienHarnessADETests",
      swiftSettings: [.swiftLanguageMode(.v6)]
    )
  ]
)
