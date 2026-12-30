import DistributionCatalog
import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// Downloads one part of a file over HTTPS.
public typealias PartDownload = @Sendable (URL, Range<UInt64>) async throws -> Data

public enum HTTPSPartDownload {
  public static let download: PartDownload = { url, range in
    var request = URLRequest(url: url)
    request.cachePolicy = .reloadIgnoringLocalCacheData
    request.timeoutInterval = 60
    request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
    request.setValue(
      "bytes=\(range.lowerBound)-\(range.upperBound - 1)", forHTTPHeaderField: "Range")
    let (data, response) = try await URLSession.shared.data(for: request)
    guard let response = response as? HTTPURLResponse, response.statusCode == 206,
      response.url?.scheme == "https",
      response.value(forHTTPHeaderField: "Content-Range")?
        .hasPrefix("bytes \(range.lowerBound)-\(range.upperBound - 1)/") == true
    else { throw IntelMacError.downloadFailed }
    return data
  }
}

/// Gets the CrownOS image from the first source with a good copy. A download
/// that stopped continues from its last complete part.
public struct ImageDownload: Sendable {
  public static let partBytes: UInt64 = 32 << 20
  private let directory: URL
  private let download: PartDownload
  private let partBytes: UInt64

  public init(
    directory: URL, download: @escaping PartDownload = HTTPSPartDownload.download,
    partBytes: UInt64 = ImageDownload.partBytes
  ) {
    self.directory = directory
    self.download = download
    self.partBytes = partBytes
  }

  public func image(
    _ artifact: DistributionArtifact, progress: @Sendable (UInt64) -> Void = { _ in }
  ) async throws -> URL {
    let files = FileManager.default
    try files.createDirectory(at: directory, withIntermediateDirectories: true)
    let image = directory.appendingPathComponent("\(artifact.sha256).iso")
    if files.fileExists(atPath: image.path) {
      if try Self.matches(image, artifact) { return image }
      try files.removeItem(at: image)
    }
    let partial = directory.appendingPathComponent("\(artifact.sha256).part")
    for source in artifact.sources {
      do {
        try await fetch(source, artifact, into: partial, progress: progress)
      } catch {
        // Another source can continue this file: the digest decides at the end.
        try Task.checkCancellation()
        continue
      }
      if try Self.matches(partial, artifact) {
        try files.moveItem(at: partial, to: image)
        return image
      }
      try files.removeItem(at: partial)
    }
    throw IntelMacError.downloadFailed
  }

  private func fetch(
    _ source: URL, _ artifact: DistributionArtifact, into partial: URL,
    progress: @Sendable (UInt64) -> Void
  ) async throws {
    if !FileManager.default.fileExists(atPath: partial.path) {
      _ = FileManager.default.createFile(
        atPath: partial.path, contents: nil, attributes: [.posixPermissions: 0o600])
    }
    let file = try FileHandle(forUpdating: partial)
    defer { try? file.close() }
    var offset = min(try file.seekToEnd() / partBytes * partBytes, artifact.size)
    try file.truncate(atOffset: offset)
    while offset < artifact.size {
      try Task.checkCancellation()
      let range = offset..<min(offset + partBytes, artifact.size)
      let part = try await download(source, range)
      guard part.count == range.count else { throw IntelMacError.downloadFailed }
      try file.write(contentsOf: part)
      offset = range.upperBound
      progress(offset)
    }
    try file.synchronize()
  }

  static func matches(_ file: URL, _ artifact: DistributionArtifact) throws -> Bool {
    let handle = try FileHandle(forReadingFrom: file)
    defer { try? handle.close() }
    guard try handle.seekToEnd() == artifact.size else { return false }
    try handle.seek(toOffset: 0)
    var hasher = StreamingSHA256()
    while let chunk = try handle.read(upToCount: 4 << 20), !chunk.isEmpty { hasher.update(chunk) }
    return hasher.hexadecimalDigest() == artifact.sha256
  }
}
