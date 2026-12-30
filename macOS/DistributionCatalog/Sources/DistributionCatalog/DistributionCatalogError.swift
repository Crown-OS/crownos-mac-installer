import Foundation

public enum DistributionCatalogError: Error, Equatable, Sendable {
  /// This build has no verifier, so it cannot use the distribution catalog.
  case verifierUnavailable
  /// The catalog is not authentic, or it has no stable release for this Mac.
  case refused
  /// The catalog is older than one that this Mac already accepted.
  case olderThanAccepted
  /// The release needs a newer installer app.
  case installerTooOld(minimum: String)
  /// The verified entry does not describe the release that was asked for.
  case invalidEntry(String)
  case unexpectedHTTPStatus(Int)
  case oversizedDocument
  /// No mirror gave the file with the expected size and digest.
  case artifactUnavailable
}

extension DistributionCatalogError: LocalizedError {
  public var errorDescription: String? {
    switch self {
    case .verifierUnavailable:
      return "This is a testing build. Install the signed CrownOS Installer to get a release."
    case .refused:
      return "CrownOS has no verified stable release for this Mac model."
    case .olderThanAccepted:
      return "The release server sent an older release list. Try again later."
    case .installerTooOld(let minimum):
      return "This release needs CrownOS Installer \(minimum) or newer."
    case .invalidEntry(let detail):
      return "The release list is not valid: \(detail)."
    case .unexpectedHTTPStatus(let status):
      return "The release server answered with status \(status)."
    case .oversizedDocument:
      return "The release server sent more data than expected."
    case .artifactUnavailable:
      return "No server had a valid copy of the file."
    }
  }
}
