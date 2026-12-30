// swift-tools-version: 5.9

import PackageDescription

let package = Package(
  name: "IntelMac",
  platforms: [.macOS(.v12)],
  products: [
    .library(name: "IntelMacCore", targets: ["IntelMacCore"]),
    .executable(name: "IntelMacInstaller", targets: ["IntelMacInstaller"]),
  ],
  dependencies: [.package(path: "../DistributionCatalog")],
  targets: [
    .target(name: "DescriptorChannel"),
    .target(
      name: "IntelMacCore",
      dependencies: [
        "DescriptorChannel", .product(name: "DistributionCatalog", package: "DistributionCatalog"),
      ]),
    .executableTarget(name: "IntelMacInstaller", dependencies: ["IntelMacCore"]),
    .testTarget(name: "IntelMacCoreTests", dependencies: ["IntelMacCore", "DescriptorChannel"]),
  ]
)
