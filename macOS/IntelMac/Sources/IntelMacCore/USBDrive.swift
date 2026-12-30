import DistributionCatalog
import Foundation

/// A drive that the installer can erase and write.
public struct USBDrive: Codable, Hashable, Sendable {
  public let device: String
  public let name: String
  public let bytes: UInt64
  public let blockBytes: UInt64
  /// The place of the drive in the computer. It changes when another drive
  /// takes the same device name.
  public let connection: String

  /// Names exactly this drive with this size, at this connection.
  public var digest: String {
    var hasher = StreamingSHA256()
    let fields = [device, name, "\(bytes)", "\(blockBytes)", connection]
    hasher.update(Data(fields.joined(separator: "\n").utf8))
    return hasher.hexadecimalDigest()
  }

  public static func list(run: CommandRunner = SystemCommand.run) throws -> [USBDrive] {
    let list = try SystemCommand.propertyList(
      try run(StartupDisk.diskutil, ["list", "-plist", "external", "physical"]))
    return (list["WholeDisks"] as? [String] ?? []).compactMap { try? inspect($0, run: run) }
  }

  static func inspect(_ device: String, run: CommandRunner) throws -> USBDrive {
    guard StartupDisk.isWholeDisk(device) else { throw IntelMacError.unsafeDrive("unknown name") }
    let information = try SystemCommand.propertyList(
      try run(StartupDisk.diskutil, ["info", "-plist", device]))
    func flag(_ key: String) -> Bool? { information[key] as? Bool }
    guard information["DeviceIdentifier"] as? String == device, flag("WholeDisk") == true,
      information["BusProtocol"] as? String == "USB", flag("Internal") == false,
      information["VirtualOrPhysical"] as? String != "Virtual"
    else { throw IntelMacError.unsafeDrive("it is not a physical USB drive") }
    guard flag("WritableMedia") == true else {
      throw IntelMacError.unsafeDrive("it is write protected")
    }
    guard let bytes = StartupDisk.unsigned(information["Size"]),
      let block = StartupDisk.unsigned(information["DeviceBlockSize"]), block > 0,
      let connection = information["DeviceTreePath"] as? String, !connection.isEmpty
    else { throw IntelMacError.unsafeDrive("macOS does not describe it completely") }
    let name = (information["MediaName"] as? String).flatMap { $0.isEmpty ? nil : $0 }
    return USBDrive(
      device: device, name: name ?? "USB drive", bytes: bytes, blockBytes: block,
      connection: connection)
  }

  /// Finds the accepted drive again, directly before the write.
  static func accepted(
    _ digest: String, imageBytes: UInt64, run: CommandRunner
  ) throws -> USBDrive {
    guard let drive = try list(run: run).first(where: { $0.digest == digest }) else {
      throw IntelMacError.driveChanged
    }
    guard try StartupDisk.inspect(run: run).wholeDisk != drive.device else {
      throw IntelMacError.unsafeDrive("macOS starts from it")
    }
    guard drive.bytes >= imageBytes else { throw IntelMacError.unsafeDrive("it is too small") }
    return drive
  }
}
