import DistributionCatalog
import Foundation

/// The one disk change that this installer makes: a smaller macOS container.
/// It creates and deletes no partition. The CrownOS installer on the USB drive
/// uses the free space.
public struct SpacePlan: Codable, Equatable, Sendable {
  public static let minimumBytes: UInt64 = 32 << 30
  public static let recommendedBytes: UInt64 = 64 << 30
  /// Free space that stays in macOS, above the minimum that macOS gives.
  public static let macOSReserveBytes: UInt64 = 20 << 30

  public let physicalStore: String
  public let physicalStoreIdentifier: String
  public let currentBytes: UInt64
  public let targetBytes: UInt64
  public let freeBytes: UInt64

  public var changesDisk: Bool { targetBytes != currentBytes }

  public static func maximumBytes(for disk: StartupDisk) -> UInt64 {
    let floor = disk.minimumBytes + macOSReserveBytes
    let released = disk.currentBytes > floor ? disk.currentBytes - floor : 0
    return disk.unallocatedBytes + released
  }

  public init(disk: StartupDisk, requestedBytes: UInt64) throws {
    let maximum = Self.maximumBytes(for: disk)
    guard requestedBytes >= Self.minimumBytes, requestedBytes <= maximum else {
      throw IntelMacError.notEnoughSpace(availableBytes: maximum)
    }
    physicalStore = disk.physicalStore
    physicalStoreIdentifier = disk.physicalStoreIdentifier
    currentBytes = disk.currentBytes
    if requestedBytes <= disk.unallocatedBytes {
      targetBytes = disk.currentBytes
    } else {
      // Whole MiB, so that the new end of the container stays aligned.
      let target = disk.currentBytes - (requestedBytes - disk.unallocatedBytes)
      targetBytes = target - target % (1 << 20)
    }
    freeBytes = disk.unallocatedBytes + (disk.currentBytes - targetBytes)
  }

  /// Names exactly this change. The person accepts a digest, not a disk name.
  public var digest: String {
    var hasher = StreamingSHA256()
    let fields = [physicalStore, physicalStoreIdentifier, "\(currentBytes)", "\(targetBytes)"]
    hasher.update(Data(fields.joined(separator: "\n").utf8))
    return hasher.hexadecimalDigest()
  }
}

public struct SpaceMaker: Sendable {
  private let run: CommandRunner

  public init(run: @escaping CommandRunner = SystemCommand.run) {
    self.run = run
  }

  /// Makes the plan again from the disk as it is now, and stops when it is not
  /// the plan that the person accepted.
  public func apply(requestedBytes: UInt64, acceptedDigest: String) throws -> SpacePlan {
    try PowerSource.requireAdapter(run: run)
    let plan = try SpacePlan(
      disk: try StartupDisk.inspect(run: run), requestedBytes: requestedBytes)
    guard plan.digest == acceptedDigest else { throw IntelMacError.planChanged }
    guard plan.changesDisk else { return plan }
    _ = try run("/usr/bin/osascript", ["-e", Self.administratorScript(plan)])
    let result = try StartupDisk.inspect(run: run)
    guard result.physicalStoreIdentifier == plan.physicalStoreIdentifier,
      result.currentBytes <= plan.targetBytes, result.unallocatedBytes >= SpacePlan.minimumBytes
    else { throw IntelMacError.resizeNotConfirmed }
    return plan
  }

  /// `inspect` accepted the store name, and the size is a number, so the command
  /// has no text that a shell can interpret. The volume check runs first.
  static func administratorScript(_ plan: SpacePlan) -> String {
    let diskutil = StartupDisk.diskutil
    return "do shell script \"\(diskutil) verifyVolume / && "
      + "\(diskutil) apfs resizeContainer \(plan.physicalStore) \(plan.targetBytes)\" "
      + "with prompt \"CrownOS Installer wants to make space for CrownOS.\" "
      + "with administrator privileges"
  }
}
