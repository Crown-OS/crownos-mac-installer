#if os(macOS)
  import DistributionCatalog
  import Foundation

  /// The steps of the installation, shared by the window and the engine mode.
  /// Each step checks the Mac again, so no caller can go around a refusal.
  public struct IntelMacInstallation: Sendable {
    public struct Overview: Codable, Sendable {
      public let hardware: MacHardware
      public let unallocatedBytes: UInt64
      public let maximumBytes: UInt64
      public let recommendedBytes: UInt64
    }

    private let version: String
    private let directory: URL

    public init() throws {
      version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
      directory = try FileManager.default.url(
        for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true
      ).appendingPathComponent(Bundle.main.bundleIdentifier ?? "CrownOS Installer")
    }

    public func overview() throws -> Overview {
      let hardware = try supportedHardware()
      let disk = try StartupDisk.inspect()
      return Overview(
        hardware: hardware, unallocatedBytes: disk.unallocatedBytes,
        maximumBytes: SpacePlan.maximumBytes(for: disk),
        recommendedBytes: SpacePlan.recommendedBytes)
    }

    public func plan(bytes: UInt64) throws -> SpacePlan {
      _ = try supportedHardware()
      return try SpacePlan(disk: StartupDisk.inspect(), requestedBytes: bytes)
    }

    public func makeSpace(bytes: UInt64, acceptedDigest: String) throws -> SpacePlan {
      _ = try supportedHardware()
      return try SpaceMaker().apply(requestedBytes: bytes, acceptedDigest: acceptedDigest)
    }

    public func release() async throws -> DistributionRelease {
      let hardware = try supportedHardware()
      guard let client = DistributionCatalogClient.linked() else {
        throw DistributionCatalogError.verifierUnavailable
      }
      return try await client.release(
        platform: .macIntel, model: hardware.model, installerVersion: version)
    }

    public func image(
      _ release: DistributionRelease, progress: @Sendable (UInt64) -> Void
    ) async throws -> URL {
      _ = try supportedHardware()
      return try await ImageDownload(directory: directory).image(release.image, progress: progress)
    }

    public func drives() throws -> [USBDrive] {
      _ = try supportedHardware()
      return try USBDrive.list()
    }

    public func write(
      _ image: URL, of release: DistributionRelease, acceptedDigest: String,
      progress: (USBWriter.Step) -> Void
    ) throws {
      _ = try supportedHardware()
      try USBWriter().write(
        image: image, artifact: release.image, acceptedDigest: acceptedDigest, progress: progress)
    }

    private func supportedHardware() throws -> MacHardware {
      let hardware = try MacHardware.current()
      try hardware.requireSupported()
      return hardware
    }
  }
#endif
