// swift-tools-version: 5.9

import Foundation
import PackageDescription

// A release build sets both variables; any other build has neither, and then
// every selection is refused. CROWNOS_INSTALL_FFI_DIR is the directory of
// libinstall_ffi.a for the architecture that is built.
let environment = ProcessInfo.processInfo.environment
let libraryDirectory = environment["CROWNOS_INSTALL_FFI_DIR"] ?? ""
let publicKey = environment["CROWNOS_CATALOG_PUBLIC_KEY"] ?? ""
let isLinked = !libraryDirectory.isEmpty

if isLinked {
  let isHexadecimal = publicKey.allSatisfy { $0.isASCII && $0.isHexDigit }
  guard publicKey.count == 64, isHexadecimal, libraryDirectory.hasPrefix("/") else {
    fatalError(
      "CROWNOS_INSTALL_FFI_DIR must be absolute and CROWNOS_CATALOG_PUBLIC_KEY 64 hex digits")
  }
}

let package = Package(
  name: "DistributionCatalog",
  platforms: [.macOS(.v12)],
  products: [.library(name: "DistributionCatalog", targets: ["DistributionCatalog"])],
  targets: [
    .target(
      name: "InstallFFI",
      cSettings: isLinked ? [.define("CROWNOS_CATALOG_PUBLIC_KEY", to: publicKey)] : [],
      linkerSettings: isLinked
        ? [
          .unsafeFlags(["-L\(libraryDirectory)"]),
          .linkedLibrary("install_ffi"),
          .linkedLibrary("iconv", .when(platforms: [.macOS])),
          .linkedLibrary("m", .when(platforms: [.linux])),
        ] : []),
    .target(name: "DistributionCatalog", dependencies: ["InstallFFI"]),
    .testTarget(name: "DistributionCatalogTests", dependencies: ["DistributionCatalog"]),
  ]
)
