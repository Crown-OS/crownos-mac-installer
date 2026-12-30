import Foundation
import XCTest

@testable import DistributionCatalog

private final class Recorder: @unchecked Sendable {
  var sequence: UInt64 = 0
  var selections = 0
  var downloads = [URL]()
}

final class DistributionCatalogClientTests: XCTestCase {
  private let image = Data("signed Aurora-derived catalog".utf8)
  private let recorder = Recorder()

  private func digest(_ data: Data) -> String {
    var hasher = StreamingSHA256()
    hasher.update(data)
    return hasher.hexadecimalDigest()
  }

  private func entry(_ changes: [String: Any] = [:]) throws -> Data {
    let artifact: [String: Any] = [
      "url": "https://example.invalid/image.json", "mirrors": ["https://mirror.invalid/image.json"],
      "size": image.count, "sha256": digest(image),
      "signature": "https://example.invalid/image.json.sig",
    ]
    let value: [String: Any] = [
      "host": "macos", "architecture": "aarch64", "platform": "apple-silicon",
      "models": ["Mac14,2"], "status": "stable", "version": "1.0.0", "minimum_assistant": "1.0.0",
      "handoff_version": 2, "limitations": ["None"], "guide": "https://example.invalid/guide",
      "assistant": NSNull(), "image": artifact, "payload": [Any](),
    ]
    return try JSONSerialization.data(withJSONObject: value.merging(changes) { $1 })
  }

  private func client(
    entry: Data, sequence: Int = 5, refusals: Int = 0, files: [URL: Data] = [:]
  ) -> DistributionCatalogClient {
    let recorder = recorder
    return DistributionCatalogClient(
      download: { url, _ in
        recorder.downloads.append(url)
        if url == DistributionCatalogClient.catalogURL {
          return Data("{\"sequence\":\(sequence)}".utf8)
        }
        if url == DistributionCatalogClient.signatureURL { return Data("signature".utf8) }
        guard let file = files[url] else {
          throw DistributionCatalogError.unexpectedHTTPStatus(404)
        }
        return file
      },
      select: { _, _, _ in
        recorder.selections += 1
        guard recorder.selections > refusals else { throw DistributionCatalogError.refused }
        return entry
      },
      accepted: AcceptedSequence(
        read: { recorder.sequence }, write: { recorder.sequence = $0 }),
      retryNanoseconds: 1)
  }

  private func release(
    _ client: DistributionCatalogClient, model: String = "Mac14,2", version: String = "1.2.0"
  ) async throws -> DistributionRelease {
    try await client.release(platform: .appleSilicon, model: model, installerVersion: version)
  }

  private func assertRefused(
    _ expected: DistributionCatalogError, line: UInt = #line,
    _ operation: () async throws -> Void
  ) async {
    do {
      try await operation()
      XCTFail("expected \(expected)", line: line)
    } catch {
      XCTAssertEqual(error as? DistributionCatalogError, expected, line: line)
    }
  }

  func testGetsAMatchingPairAgainAfterAPublication() async throws {
    let release = try await release(client(entry: entry(), refusals: 2))
    XCTAssertEqual(release.image.sha256, digest(image))
    XCTAssertEqual(recorder.downloads.count, 6)
    XCTAssertEqual(recorder.sequence, 5)
  }

  func testStopsWhenTheCatalogIsRefused() async throws {
    let client = client(entry: try entry(), refusals: .max)
    await assertRefused(.refused) { _ = try await release(client) }
    XCTAssertEqual(recorder.selections, DistributionCatalogClient.attempts)
  }

  func testRefusesAReplayedCatalog() async throws {
    recorder.sequence = 6
    let client = client(entry: try entry())
    await assertRefused(.olderThanAccepted) { _ = try await release(client) }
    XCTAssertEqual(recorder.sequence, 6)
  }

  func testRefusesAnEntryForAnotherTarget() async throws {
    let changes: [([String: Any], String)] = [
      (["host": "linux"], "target"), (["platform": "mac-intel"], "target"),
      (["models": [String]()], "model"), (["status": "preview"], "status"),
      (["handoff_version": 1], "status"), (["image": NSNull()], "image"),
      (["minimum_assistant": "new"], "version"),
    ]
    for (change, detail) in changes {
      let client = client(entry: try entry(change))
      await assertRefused(.invalidEntry(detail)) { _ = try await release(client) }
    }
    XCTAssertEqual(recorder.sequence, 0)
  }

  func testNeedsANewEnoughInstaller() async throws {
    let client = client(entry: try entry(["minimum_assistant": "1.10.0"]))
    await assertRefused(.installerTooOld(minimum: "1.10.0")) { _ = try await release(client) }
  }

  func testUsesAMirrorWhenTheFirstCopyIsBad() async throws {
    let mirror = try XCTUnwrap(URL(string: "https://mirror.invalid/image.json"))
    let primary = try XCTUnwrap(URL(string: "https://example.invalid/image.json"))
    let changed = Data(image.reversed())
    let good = client(entry: try entry(), files: [primary: changed, mirror: image])
    let artifact = try await release(good).image
    let document = try await good.document(artifact, maximumBytes: 1_000)
    XCTAssertEqual(document, image)
    let bad = client(entry: try entry(), files: [primary: changed])
    await assertRefused(.artifactUnavailable) {
      _ = try await bad.document(artifact, maximumBytes: 1_000)
    }
    await assertRefused(.oversizedDocument) {
      _ = try await good.document(artifact, maximumBytes: 1)
    }
  }

  func testHashesInPieces() {
    XCTAssertEqual(
      digest(Data("abc".utf8)), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    let data = Data((0..<1_000).map { UInt8(truncatingIfNeeded: $0) })
    for size in [1, 55, 56, 63, 64, 65, 999] {
      var hasher = StreamingSHA256()
      for start in stride(from: 0, to: data.count, by: size) {
        hasher.update(Data(data[start..<min(start + size, data.count)]))
      }
      XCTAssertEqual(hasher.hexadecimalDigest(), digest(data))
    }
  }
}
