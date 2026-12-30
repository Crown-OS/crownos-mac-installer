import Foundation

#if canImport(CryptoKit)
  import CryptoKit

  public struct StreamingSHA256 {
    private var hasher = SHA256()

    public init() {}

    public mutating func update(_ data: Data) { hasher.update(data: data) }

    public func hexadecimalDigest() -> String {
      hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
  }
#else
  /// CryptoKit exists only on Apple systems. The Linux tests use this version.
  public struct StreamingSHA256 {
    private static let primes: [UInt32] = {
      var primes = [UInt32]()
      var candidate: UInt32 = 2
      while primes.count < 64 {
        if primes.allSatisfy({ candidate % $0 != 0 }) { primes.append(candidate) }
        candidate += 1
      }
      return primes
    }()
    private static func fraction(_ root: Double) -> UInt32 {
      UInt32((root - root.rounded(.down)) * 4_294_967_296)
    }
    private static let constants = primes.map { fraction(cbrt(Double($0))) }

    private var state = primes.prefix(8).map { fraction(Double($0).squareRoot()) }
    private var pending = [UInt8]()
    private var length: UInt64 = 0

    public init() {}

    public mutating func update(_ data: Data) {
      length += UInt64(data.count)
      pending.append(contentsOf: data)
      let complete = pending.count / 64 * 64
      for start in stride(from: 0, to: complete, by: 64) {
        compress(pending[start..<start + 64])
      }
      pending.removeFirst(complete)
    }

    public func hexadecimalDigest() -> String {
      var final = self
      let bits = length * 8
      let zeros = (119 - pending.count) % 64
      final.update(
        Data(
          [0x80] + [UInt8](repeating: 0, count: zeros)
            + (0..<8).map { UInt8(truncatingIfNeeded: bits >> (56 - 8 * $0)) }))
      return final.state.map { String(format: "%08x", $0) }.joined()
    }

    private mutating func compress(_ block: ArraySlice<UInt8>) {
      func rotate(_ value: UInt32, _ count: UInt32) -> UInt32 {
        value >> count | value << (32 - count)
      }
      var words = stride(from: block.startIndex, to: block.endIndex, by: 4).map { start in
        block[start..<start + 4].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
      }
      for index in 16..<64 {
        let early = words[index - 15]
        let late = words[index - 2]
        let first = rotate(early, 7) ^ rotate(early, 18) ^ early >> 3
        let second = rotate(late, 17) ^ rotate(late, 19) ^ late >> 10
        words.append(words[index - 16] &+ first &+ words[index - 7] &+ second)
      }
      var work = state
      for index in 0..<64 {
        let e = work[4]
        let a = work[0]
        let choice = (e & work[5]) ^ (~e & work[6])
        let majority = (a & work[1]) ^ (a & work[2]) ^ (work[1] & work[2])
        let first =
          work[7] &+ (rotate(e, 6) ^ rotate(e, 11) ^ rotate(e, 25)) &+ choice
          &+ Self.constants[index] &+ words[index]
        let second = (rotate(a, 2) ^ rotate(a, 13) ^ rotate(a, 22)) &+ majority
        work = [first &+ second, a, work[1], work[2], work[3] &+ first, e, work[5], work[6]]
      }
      state = zip(state, work).map { $0 &+ $1 }
    }
  }
#endif
