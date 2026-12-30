#if os(macOS)
  import CryptoKit
  import DistributionCatalog
  import Foundation
  import XCTest

  @testable import AuroraAppleInstallerTrustCore

  final class DistributionReleaseCatalogTests: XCTestCase {
    private let imageURL = URL(string: "https://download.example/crownos-apple-silicon.json")!
    private let payload = Data("inner signed catalog".utf8)

    private func envelope() throws -> Data {
      try JSONSerialization.data(withJSONObject: [
        "schema_version": 1, "catalog": payload.base64EncodedString(),
        "signature": Data(repeating: 7, count: 64).base64EncodedString(),
      ])
    }

    private func configuration() throws -> InstallerReleaseConfiguration {
      let release = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Release")
      return try InstallerReleaseConfigurationLoader().load(
        descriptor: Data(contentsOf: release.appendingPathComponent("release.json")),
        trustRootPublicKey: Data(
          contentsOf: release.appendingPathComponent("trust-root.ed25519.pub")))
    }

    private func fetcher(
      served: Data, minimumInstaller: String = "1.0.0", models: [String] = ["Mac14,2"]
    ) throws -> InstallerReleaseCatalogFetcher {
      let expected = try envelope()
      let digest = SHA256.hash(data: expected).map { String(format: "%02x", $0) }.joined()
      let entry = try JSONSerialization.data(withJSONObject: [
        "host": "macos", "architecture": "aarch64", "platform": "apple-silicon",
        "models": models, "status": "stable", "version": "1.0.0",
        "minimum_assistant": minimumInstaller, "handoff_version": 2, "limitations": [String](),
        "guide": "https://example.invalid/guide",
        "image": [
          "url": imageURL.absoluteString, "mirrors": [String](), "size": expected.count,
          "sha256": digest,
        ],
      ])
      let files = [
        DistributionCatalogClient.catalogURL: Data("{\"sequence\":1}".utf8),
        DistributionCatalogClient.signatureURL: Data("signature".utf8), imageURL: served,
      ]
      let client = DistributionCatalogClient(
        download: { url, _ in
          guard let file = files[url] else {
            throw InstallerReleaseConfigurationError.unexpectedHTTPStatus(404)
          }
          return file
        },
        select: { _, _, _ in entry }, accepted: AcceptedSequence(read: { 0 }, write: { _ in }))
      return InstallerReleaseCatalogFetcher(
        downloader: RefusingDownloader(),
        distribution: DistributionReleaseCatalog(
          client: client, hardwareModel: { "Mac14,2" },
          installerVersion: { InstallerVersion("1.0.0") }))
    }

    private func failure(
      _ fetcher: InstallerReleaseCatalogFetcher, _ channel: ReleaseChannel = .stable
    ) async throws -> InstallerReleaseConfigurationError? {
      do {
        _ = try await fetcher.fetch(configuration: configuration(), channel: channel)
        return nil
      } catch { return error as? InstallerReleaseConfigurationError }
    }

    func testStableReadsTheVerifiedImageAndOtherChannelsDoNot() async throws {
      let fetcher = try fetcher(served: envelope())
      let documents = try await fetcher.fetch(configuration: configuration(), channel: .stable)
      XCTAssertEqual(documents.payload, payload)
      let testing = try await failure(fetcher, .testing)
      XCTAssertEqual(testing, .unexpectedHTTPStatus(418))
    }

    func testStableRefusesAChangedImageAndAnotherMac() async throws {
      let changed = try await failure(fetcher(served: Data(envelope().reversed())))
      XCTAssertEqual(changed, .catalogUnreachable(URLError.resourceUnavailable.rawValue))
      let otherMac = try await failure(fetcher(served: envelope(), models: ["Mac14,7"]))
      XCTAssertEqual(otherMac, .invalidCatalogEnvelope)
      let tooOld = try await failure(fetcher(served: envelope(), minimumInstaller: "1.0.1"))
      XCTAssertEqual(tooOld, .installerUpdateRequired("1.0.1"))
    }

    func testATestingBuildHasNoDistributionCatalog() throws {
      try XCTSkipIf(LinkedCatalogVerifier.isAvailable)
      XCTAssertNil(DistributionReleaseCatalog.linked(downloader: RefusingDownloader()))
    }
  }

  private struct RefusingDownloader: ReleaseDocumentDownloading {
    func download(from _: URL, maximumBytes _: Int, role _: String) async throws -> Data {
      throw InstallerReleaseConfigurationError.unexpectedHTTPStatus(418)
    }
  }
#endif
