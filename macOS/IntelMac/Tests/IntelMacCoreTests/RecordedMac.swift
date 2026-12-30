import Foundation

@testable import IntelMacCore

/// Answers `diskutil`, `pmset` and `osascript` from synthetic values, and
/// records what would change a disk. No test runs a real tool.
final class RecordedMac: @unchecked Sendable {
  static let gibibyte: UInt64 = 1 << 30
  var answers = [String: [String: Any]]()
  var power = "Now drawing from 'AC Power'"
  var changes = [String]()
  var resizeWorks = true

  init(containerGiB: UInt64 = 400, diskGiB: UInt64 = 465, minimumGiB: UInt64 = 200) {
    let disk = "diskutil info -plist disk0"
    answers["diskutil info -plist /"] = [
      "FilesystemType": "apfs", "APFSContainerReference": "disk1", "Internal": true,
      "APFSPhysicalStores": [["APFSPhysicalStore": "disk0s2"]],
    ]
    answers["diskutil apfs list -plist"] = [
      "Containers": [["ContainerReference": "disk1", "Volumes": [["CryptoMigrationOn": false]]]]
    ]
    answers[disk] = [
      "Content": "GUID_partition_scheme", "Internal": true, "Size": diskGiB * Self.gibibyte,
    ]
    answers["\(disk)s1"] = ["PartitionMapPartitionOffset": 20_480, "Size": 209_715_200]
    answers["diskutil list -plist disk0"] = [
      "AllDisksAndPartitions": [
        [
          "DeviceIdentifier": "disk0",
          "Partitions": [
            ["Content": "EFI", "DeviceIdentifier": "disk0s1"],
            ["Content": "Apple_APFS", "DeviceIdentifier": "disk0s2"],
          ],
        ]
      ]
    ]
    answers["diskutil list -plist external physical"] = ["WholeDisks": ["disk2"]]
    answers["diskutil info -plist disk2"] = [
      "DeviceIdentifier": "disk2", "WholeDisk": true, "BusProtocol": "USB", "Internal": false,
      "WritableMedia": true, "Size": 16 * Self.gibibyte, "DeviceBlockSize": 512,
      "DeviceTreePath": "IODeviceTree:/PCI0@0/XHC1@14/HS02@14200000", "MediaName": "Test Drive",
    ]
    setContainer(bytes: containerGiB * Self.gibibyte, minimum: minimumGiB * Self.gibibyte)
  }

  func setContainer(bytes: UInt64, minimum: UInt64) {
    answers["diskutil info -plist disk0s2"] = [
      "ParentWholeDisk": "disk0", "DiskUUID": "00000000-0000-0000-0000-000000000002",
      "PartitionMapPartitionOffset": 209_735_680, "Size": bytes,
    ]
    answers["diskutil apfs resizeContainer disk0s2 limits -plist"] = [
      "ContainerCurrentSize": bytes, "MinimumSizePreferred": minimum,
    ]
  }

  func change(_ command: String, _ values: [String: Any]) {
    answers[command]?.merge(values) { $1 }
  }

  var run: CommandRunner {
    { [self] executable, arguments in
      let tool = URL(fileURLWithPath: executable).lastPathComponent
      let command = ([tool] + arguments).joined(separator: " ")
      if tool == "pmset" { return Data(power.utf8) }
      if let answer = answers[command] {
        return try PropertyListSerialization.data(
          fromPropertyList: answer, format: .xml, options: 0)
      }
      if tool == "osascript" || arguments.first == "unmountDisk" || arguments.first == "eject" {
        changes.append(command)
        let words = command.components(separatedBy: "resizeContainer disk0s2 ")
        if resizeWorks, words.count == 2, let bytes = UInt64(words[1].prefix { $0.isNumber }) {
          setContainer(bytes: bytes, minimum: 200 * Self.gibibyte)
        }
        return Data()
      }
      throw IntelMacError.commandFailed("no answer for \(command)")
    }
  }
}
