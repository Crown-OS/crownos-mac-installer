import Foundation

/// A stable release that the signed distribution catalog gives to this Mac.
public struct DistributionRelease: Sendable {
  public let entry: DistributionEntry
  public let image: DistributionArtifact
}

public struct DistributionCatalogClient: Sendable {
  public static let catalogURL = URL(string: "https://download.crownos.org/catalog.json")!
  public static let signatureURL = URL(string: "https://download.crownos.org/catalog.sig")!
  static let maximumCatalogBytes = 1_048_576
  static let maximumSignatureBytes = 256
  static let attempts = 3

  private let download: DocumentDownload
  private let select: CatalogSelector
  private let accepted: AcceptedSequence
  private let retryNanoseconds: UInt64

  /// `nil` when this build has no verifier: a testing build.
  public static func linked(
    download: @escaping DocumentDownload = HTTPSDocumentDownload.download
  ) -> DistributionCatalogClient? {
    guard LinkedCatalogVerifier.isAvailable else { return nil }
    return DistributionCatalogClient(
      download: download, select: LinkedCatalogVerifier.select, accepted: .userDefaults)
  }

  public init(
    download: @escaping DocumentDownload,
    select: @escaping CatalogSelector,
    accepted: AcceptedSequence,
    retryNanoseconds: UInt64 = 2_000_000_000
  ) {
    self.download = download
    self.select = select
    self.accepted = accepted
    self.retryNanoseconds = retryNanoseconds
  }

  public func release(platform: DistributionPlatform, model: String, installerVersion: String)
    async throws -> DistributionRelease
  {
    let (sequence, entry) = try await verifiedEntry(platform: platform, model: model)
    let image = try entry.validatedImage(platform: platform, model: model)
    guard let minimum = ReleaseVersion(entry.minimumAssistant),
      let installed = ReleaseVersion(installerVersion)
    else { throw DistributionCatalogError.invalidEntry("version") }
    guard installed >= minimum else {
      throw DistributionCatalogError.installerTooOld(minimum: entry.minimumAssistant)
    }
    try accepted.accept(sequence)
    return DistributionRelease(entry: entry, image: image)
  }

  /// Downloads a small verified file completely, from the first good source.
  public func document(_ artifact: DistributionArtifact, maximumBytes: Int) async throws -> Data {
    guard artifact.size <= UInt64(maximumBytes) else {
      throw DistributionCatalogError.oversizedDocument
    }
    for source in artifact.sources {
      do {
        let data = try await download(source, Int(artifact.size))
        var hasher = StreamingSHA256()
        hasher.update(data)
        if UInt64(data.count) == artifact.size, hasher.hexadecimalDigest() == artifact.sha256 {
          return data
        }
      } catch {
        try Task.checkCancellation()
      }
    }
    throw DistributionCatalogError.artifactUnavailable
  }

  /// The catalog and its signature are two files. A publication between the two
  /// requests gives a pair that does not verify, so get both again.
  private func verifiedEntry(platform: DistributionPlatform, model: String) async throws
    -> (UInt64, DistributionEntry)
  {
    for attempt in 1...Self.attempts {
      let documents = CatalogDocuments(
        catalog: try await download(Self.catalogURL, Self.maximumCatalogBytes),
        signature: try await download(Self.signatureURL, Self.maximumSignatureBytes))
      do {
        let entry = try select(documents, platform.architecture, model)
        return (
          try JSONDecoder().decode(CatalogHeader.self, from: documents.catalog).sequence,
          try JSONDecoder().decode(DistributionEntry.self, from: entry)
        )
      } catch DistributionCatalogError.refused where attempt < Self.attempts {
        try await Task.sleep(nanoseconds: retryNanoseconds)
      }
    }
    throw DistributionCatalogError.refused
  }
}

private struct CatalogHeader: Decodable {
  let sequence: UInt64
}
