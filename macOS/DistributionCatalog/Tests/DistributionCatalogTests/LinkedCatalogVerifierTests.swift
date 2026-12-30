import Foundation
import XCTest

@testable import DistributionCatalog

final class LinkedCatalogVerifierTests: XCTestCase {
  func testABuildWithoutTheVerifierSelectsNothing() throws {
    try XCTSkipIf(LinkedCatalogVerifier.isAvailable)
    XCTAssertNil(DistributionCatalogClient.linked())
    let documents = CatalogDocuments(catalog: Data("{}".utf8), signature: Data())
    XCTAssertThrowsError(try LinkedCatalogVerifier.select(documents, "aarch64", "Mac14,2")) {
      XCTAssertEqual($0 as? DistributionCatalogError, .verifierUnavailable)
    }
  }

  /// test/distribution-catalog-ffi.py makes the catalog with a temporary key and
  /// builds this package against the real library.
  func testTheLinkedVerifierAcceptsOnlyTheSignedCatalog() throws {
    try XCTSkipUnless(LinkedCatalogVerifier.isAvailable)
    let path = try XCTUnwrap(ProcessInfo.processInfo.environment["CATALOG_FIXTURE_DIR"])
    let fixture = URL(fileURLWithPath: path)
    let catalog = try Data(contentsOf: fixture.appendingPathComponent("catalog.json"))
    let signature = try Data(contentsOf: fixture.appendingPathComponent("catalog.sig"))
    let documents = CatalogDocuments(catalog: catalog, signature: signature)
    let entry = try JSONDecoder().decode(
      DistributionEntry.self, from: LinkedCatalogVerifier.select(documents, "aarch64", "Mac14,2"))
    XCTAssertEqual(entry.platform, "apple-silicon")

    let changed = CatalogDocuments(catalog: catalog + Data(" ".utf8), signature: signature)
    let truncated = CatalogDocuments(catalog: catalog + Data([0]), signature: signature)
    let refused = [(changed, "Mac14,2"), (truncated, "Mac14,2"), (documents, "Mac99,1")]
    for (documents, model) in refused {
      XCTAssertThrowsError(try LinkedCatalogVerifier.select(documents, "aarch64", model)) {
        XCTAssertEqual($0 as? DistributionCatalogError, .refused)
      }
    }
  }
}
