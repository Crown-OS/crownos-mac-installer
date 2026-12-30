import Foundation
import InstallFFI

public struct CatalogDocuments: Sendable {
  public let catalog: Data
  public let signature: Data

  public init(catalog: Data, signature: Data) {
    self.catalog = catalog
    self.signature = signature
  }
}

/// Returns the JSON of the stable entry for a Mac model from a verified catalog.
public typealias CatalogSelector =
  @Sendable (CatalogDocuments, _ architecture: String, _ model: String) throws -> Data

public enum LinkedCatalogVerifier {
  static let maximumEntryBytes = 262_144

  public static var isAvailable: Bool { crownos_install_ffi_is_linked() }

  public static let select: CatalogSelector = { documents, architecture, model in
    guard isAvailable else { throw DistributionCatalogError.verifierUnavailable }
    // A NUL byte would hide the rest of the document from the C interface.
    guard !documents.catalog.contains(0), !documents.signature.contains(0),
      let catalog = String(data: documents.catalog, encoding: .utf8),
      let signature = String(data: documents.signature, encoding: .utf8)
    else { throw DistributionCatalogError.refused }
    var output = [CChar](repeating: 0, count: maximumEntryBytes)
    let status = crownos_install_ffi_select(
      catalog, signature, "macos", architecture, model, &output, output.count)
    guard status == 0 else { throw DistributionCatalogError.refused }
    return Data(output.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)))
  }
}
