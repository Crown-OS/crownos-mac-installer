#if os(macOS)
  import DistributionCatalog
  import Foundation

  /// Finds the stable image of this Mac in the signed CrownOS distribution
  /// catalog. That image is the signed Aurora-derived catalog, which the app then
  /// verifies again with its own trust root, exactly as on the other channels.
  struct DistributionReleaseCatalog: Sendable {
    let client: DistributionCatalogClient
    let hardwareModel: @Sendable () throws -> String
    let installerVersion: @Sendable () -> InstallerVersion?

    /// `nil` in a testing build, which has no distribution catalog key.
    static func linked(downloader: any ReleaseDocumentDownloading) -> DistributionReleaseCatalog? {
      let client = DistributionCatalogClient.linked { url, maximumBytes in
        try await downloader.download(
          from: url, maximumBytes: maximumBytes, role: "distribution-catalog")
      }
      return client.map {
        DistributionReleaseCatalog(
          client: $0,
          hardwareModel: { try SysctlHardwarePropertyReader().string(named: "hw.model") },
          installerVersion: { InstallerVersion.current() })
      }
    }

    func envelope() async throws -> Data {
      // A release build always has a version. Do not skip the minimum without one.
      guard let version = installerVersion() else {
        throw InstallerReleaseConfigurationError.releaseResourcesUnavailable
      }
      do {
        let release = try await client.release(
          platform: .appleSilicon, model: try hardwareModel(),
          installerVersion: version.description)
        return try await client.document(
          release.image, maximumBytes: InstallerReleaseCatalogFetcher.maximumEnvelopeBytes)
      } catch let error as DistributionCatalogError {
        throw Self.configurationError(error)
      }
    }

    private static func configurationError(
      _ error: DistributionCatalogError
    ) -> InstallerReleaseConfigurationError {
      switch error {
      case .refused, .verifierUnavailable: return .noVerifiedRelease
      case .installerTooOld(let minimum): return .installerUpdateRequired(minimum)
      case .unexpectedHTTPStatus(let status): return .unexpectedHTTPStatus(status)
      case .oversizedDocument: return .oversizedDocument("distribution-catalog")
      case .artifactUnavailable: return .catalogUnreachable(URLError.resourceUnavailable.rawValue)
      case .olderThanAccepted, .invalidEntry: return .invalidCatalogEnvelope
      }
    }
  }
#endif
