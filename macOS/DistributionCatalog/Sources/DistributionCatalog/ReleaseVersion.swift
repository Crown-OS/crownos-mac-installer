/// A release version X.Y.Z.
public struct ReleaseVersion: Comparable, Sendable {
  let components: [Int]

  public init?(_ text: String) {
    let parts = text.split(separator: ".", omittingEmptySubsequences: false)
    let numbers = parts.compactMap { part in
      part.allSatisfy { $0.isASCII && $0.isNumber } ? Int(part) : nil
    }
    guard parts.count == 3, numbers.count == 3 else { return nil }
    components = numbers
  }

  public static func < (left: ReleaseVersion, right: ReleaseVersion) -> Bool {
    left.components.lexicographicallyPrecedes(right.components)
  }
}
