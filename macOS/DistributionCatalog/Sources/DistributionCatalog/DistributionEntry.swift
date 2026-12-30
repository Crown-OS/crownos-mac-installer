import Foundation

public enum DistributionPlatform: String, Codable, Sendable {
  case appleSilicon = "apple-silicon"
  case macIntel = "mac-intel"

  var architecture: String {
    switch self {
    case .appleSilicon: return "aarch64"
    case .macIntel: return "x86_64"
    }
  }

  /// An Intel image is written to a USB drive. The Apple silicon image is the
  /// signed Aurora-derived catalog, which names the payload files.
  var imageExtension: String {
    switch self {
    case .appleSilicon: return "json"
    case .macIntel: return "iso"
    }
  }
}

public struct DistributionArtifact: Codable, Equatable, Sendable {
  public let url: URL
  public let mirrors: [URL]
  public let size: UInt64
  public let sha256: String

  public init(url: URL, mirrors: [URL], size: UInt64, sha256: String) {
    self.url = url
    self.mirrors = mirrors
    self.size = size
    self.sha256 = sha256
  }

  public var sources: [URL] { [url] + mirrors }

  func validate(pathExtension: String) throws {
    guard size > 0, sha256.count == 64,
      sha256.allSatisfy({ $0.isASCII && $0.isHexDigit && !$0.isUppercase }),
      url.pathExtension == pathExtension,
      sources.allSatisfy({ $0.scheme == "https" && $0.host?.isEmpty == false && $0.user == nil })
    else { throw DistributionCatalogError.invalidEntry("image") }
  }
}

/// The parts of a catalog entry that the Mac installers use.
public struct DistributionEntry: Codable, Equatable, Sendable {
  public let host: String
  public let architecture: String
  public let platform: String
  public let models: [String]
  public let status: String
  public let version: String
  public let minimumAssistant: String
  public let handoffVersion: Int
  public let limitations: [String]
  public let guide: String
  public let image: DistributionArtifact?

  enum CodingKeys: String, CodingKey {
    case host, architecture, platform, models, status, version, limitations, guide, image
    case minimumAssistant = "minimum_assistant"
    case handoffVersion = "handoff_version"
  }

  /// The verifier already checked these fields. The installers change disks, so
  /// they do not depend on one check in another language.
  func validatedImage(platform expected: DistributionPlatform, model: String) throws
    -> DistributionArtifact
  {
    guard host == "macos", architecture == expected.architecture, platform == expected.rawValue
    else { throw DistributionCatalogError.invalidEntry("target") }
    guard models.contains(model) else { throw DistributionCatalogError.invalidEntry("model") }
    guard status == "stable", handoffVersion == 2 else {
      throw DistributionCatalogError.invalidEntry("status")
    }
    guard let image else { throw DistributionCatalogError.invalidEntry("image") }
    try image.validate(pathExtension: expected.imageExtension)
    return image
  }
}
