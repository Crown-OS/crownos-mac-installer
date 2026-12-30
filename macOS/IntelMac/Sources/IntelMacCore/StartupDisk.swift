import Foundation

/// What `diskutil` says about the disk that macOS starts from.
public struct StartupDisk: Equatable, Sendable {
  public let container: String
  public let physicalStore: String
  public let physicalStoreIdentifier: String
  public let wholeDisk: String
  public let currentBytes: UInt64
  /// The smallest size that macOS recommends for its container.
  public let minimumBytes: UInt64
  /// Space that no partition uses, directly after the container.
  public let unallocatedBytes: UInt64

  static let diskutil = "/usr/sbin/diskutil"
  /// The space that the partition table keeps at the end of the disk.
  static let partitionTableBytes: UInt64 = 1 << 20

  public static func inspect(run: CommandRunner = SystemCommand.run) throws -> StartupDisk {
    func query(_ arguments: String...) throws -> [String: Any] {
      try SystemCommand.propertyList(try run(diskutil, arguments))
    }
    let root = try query("info", "-plist", "/")
    guard root["FilesystemType"] as? String == "apfs",
      let container = root["APFSContainerReference"] as? String
    else { throw IntelMacError.unsupportedDisk("macOS does not start from an APFS volume") }
    guard root["Internal"] as? Bool == true else {
      throw IntelMacError.unsupportedDisk("macOS does not start from an internal disk")
    }

    let stores = root["APFSPhysicalStores"] as? [[String: Any]] ?? []
    guard stores.count == 1, let store = stores[0]["APFSPhysicalStore"] as? String,
      isPartition(store)
    else { throw IntelMacError.unsupportedDisk("it is a Fusion Drive or an unusual APFS layout") }
    try requireNoEncryptionChange(try query("apfs", "list", "-plist"), container: container)

    let storeInformation = try query("info", "-plist", store)
    guard let wholeDisk = storeInformation["ParentWholeDisk"] as? String, isWholeDisk(wholeDisk),
      let identifier = storeInformation["DiskUUID"] as? String,
      let storeEnd = end(of: storeInformation)
    else { throw IntelMacError.unsupportedDisk("the macOS partition is incomplete") }
    let disk = try query("info", "-plist", wholeDisk)
    guard disk["Content"] as? String == "GUID_partition_scheme", disk["Internal"] as? Bool == true,
      disk["VirtualOrPhysical"] as? String != "Virtual", let diskBytes = unsigned(disk["Size"])
    else { throw IntelMacError.unsupportedDisk("it does not have a GUID partition map") }

    var followingStarts = [diskBytes - min(diskBytes, partitionTableBytes)]
    for partition in try partitions(try query("list", "-plist", wholeDisk), wholeDisk: wholeDisk)
    where partition != store {
      let information = try query("info", "-plist", partition)
      guard let start = unsigned(information["PartitionMapPartitionOffset"]) else {
        throw IntelMacError.unsupportedDisk("a partition has no position")
      }
      if start >= storeEnd { followingStarts.append(start) }
    }

    let limits = try query("apfs", "resizeContainer", store, "limits", "-plist")
    guard let current = unsigned(limits["ContainerCurrentSize"]),
      let minimum = unsigned(limits["MinimumSizePreferred"]), minimum > 0, minimum <= current
    else { throw IntelMacError.unsupportedDisk("macOS gives no safe size limits") }
    let nextStart = followingStarts.min() ?? storeEnd
    return StartupDisk(
      container: container, physicalStore: store, physicalStoreIdentifier: identifier,
      wholeDisk: wholeDisk, currentBytes: current, minimumBytes: minimum,
      unallocatedBytes: nextStart > storeEnd ? nextStart - storeEnd : 0)
  }

  /// Only the layout that macOS makes, or one with an earlier CrownOS
  /// installation. A Windows partition can depend on a hybrid partition map.
  private static func partitions(_ list: [String: Any], wholeDisk: String) throws -> [String] {
    let known: Set<String> = [
      "EFI", "Apple_APFS", "Linux Filesystem", "Linux Swap", "Linux",
    ]
    let disks = list["AllDisksAndPartitions"] as? [[String: Any]] ?? []
    guard let disk = disks.first(where: { $0["DeviceIdentifier"] as? String == wholeDisk }),
      let partitions = disk["Partitions"] as? [[String: Any]]
    else { throw IntelMacError.unsupportedDisk("its partitions cannot be read") }
    return try partitions.map { partition in
      let content = partition["Content"] as? String ?? "unknown"
      guard known.contains(content), let name = partition["DeviceIdentifier"] as? String,
        isPartition(name)
      else { throw IntelMacError.unsupportedDisk("it has a \(content) partition") }
      return name
    }
  }

  private static func requireNoEncryptionChange(_ list: [String: Any], container: String) throws {
    let containers = list["Containers"] as? [[String: Any]] ?? []
    guard let match = containers.first(where: { $0["ContainerReference"] as? String == container }),
      let volumes = match["Volumes"] as? [[String: Any]], !volumes.isEmpty
    else { throw IntelMacError.unsupportedDisk("its APFS volumes cannot be read") }
    guard volumes.allSatisfy({ $0["CryptoMigrationOn"] as? Bool == false }) else {
      throw IntelMacError.unsupportedDisk("FileVault is still encrypting or decrypting it")
    }
  }

  private static func end(of partition: [String: Any]) -> UInt64? {
    guard let start = unsigned(partition["PartitionMapPartitionOffset"]),
      let size = unsigned(partition["Size"])
    else { return nil }
    let (end, overflow) = start.addingReportingOverflow(size)
    return overflow ? nil : end
  }

  static func unsigned(_ value: Any?) -> UInt64? {
    (value as? NSNumber).flatMap { $0.int64Value >= 0 ? $0.uint64Value : nil }
  }

  static func isWholeDisk(_ name: String) -> Bool {
    name.range(of: "^disk[0-9]+$", options: .regularExpression) != nil
  }

  static func isPartition(_ name: String) -> Bool {
    name.range(of: "^disk[0-9]+s[0-9]+$", options: .regularExpression) != nil
  }
}

public enum PowerSource {
  /// A resize that stops because of an empty battery can damage the volume.
  public static func requireAdapter(run: CommandRunner = SystemCommand.run) throws {
    let report = String(decoding: try run("/usr/bin/pmset", ["-g", "batt"]), as: UTF8.self)
    guard report.contains("'AC Power'") else { throw IntelMacError.onBattery }
  }
}
