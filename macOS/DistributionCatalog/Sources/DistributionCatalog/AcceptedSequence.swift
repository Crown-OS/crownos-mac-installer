import Foundation

/// The newest catalog sequence that this Mac accepted. An attacker who can only
/// replay an old signed catalog cannot bring back an old release.
public struct AcceptedSequence: Sendable {
  let read: @Sendable () -> UInt64
  let write: @Sendable (UInt64) -> Void

  public init(
    read: @escaping @Sendable () -> UInt64, write: @escaping @Sendable (UInt64) -> Void
  ) {
    self.read = read
    self.write = write
  }

  public static let userDefaults = AcceptedSequence(
    read: {
      UserDefaults.standard.string(forKey: "DistributionCatalogSequence").flatMap(UInt64.init) ?? 0
    },
    write: { UserDefaults.standard.set(String($0), forKey: "DistributionCatalogSequence") })

  func accept(_ sequence: UInt64) throws {
    let accepted = read()
    guard sequence >= accepted else { throw DistributionCatalogError.olderThanAccepted }
    if sequence > accepted { write(sequence) }
  }
}
