import Foundation
import XCTest

@testable import IntelMacCore

final class SpacePlanTests: XCTestCase {
  private let gibibyte = RecordedMac.gibibyte

  private func assertUnsupported(
    _ command: String, _ change: [String: Any], _ line: UInt = #line
  ) {
    let mac = RecordedMac()
    mac.change(command, change)
    XCTAssertThrowsError(try StartupDisk.inspect(run: mac.run), line: line) { error in
      guard case .unsupportedDisk = error as? IntelMacError else {
        return XCTFail("\(error)", line: line)
      }
    }
  }

  func testReadsTheLayoutThatMacOSMakes() throws {
    let disk = try StartupDisk.inspect(run: RecordedMac().run)
    XCTAssertEqual(disk.physicalStore, "disk0s2")
    XCTAssertEqual(disk.unallocatedBytes, 65 * gibibyte - 209_735_680 - (1 << 20))
  }

  func testRefusesLayoutsThatAShrinkCanDamage() {
    let root = "diskutil info -plist /"
    assertUnsupported(root, ["FilesystemType": "hfs"])
    assertUnsupported(root, ["Internal": false])
    assertUnsupported(
      root,
      ["APFSPhysicalStores": [["APFSPhysicalStore": "disk0s2"], ["APFSPhysicalStore": "disk1s2"]]])
    assertUnsupported(root, ["APFSPhysicalStores": [["APFSPhysicalStore": "disk0s2; reboot"]]])
    assertUnsupported("diskutil info -plist disk0", ["Content": "FDisk_partition_scheme"])
    assertUnsupported(
      "diskutil apfs list -plist",
      [
        "Containers": [
          ["ContainerReference": "disk1", "Volumes": [["CryptoMigrationOn": true]]]
        ]
      ])
    assertUnsupported(
      "diskutil list -plist disk0",
      [
        "AllDisksAndPartitions": [
          [
            "DeviceIdentifier": "disk0",
            "Partitions": [["Content": "Microsoft Basic Data", "DeviceIdentifier": "disk0s3"]],
          ]
        ]
      ])
    assertUnsupported(
      "diskutil apfs resizeContainer disk0s2 limits -plist", ["MinimumSizePreferred": 0])
  }

  func testUsesFreeSpaceBeforeItShrinksMacOS() throws {
    let disk = try StartupDisk.inspect(run: RecordedMac().run)
    XCTAssertFalse(try SpacePlan(disk: disk, requestedBytes: 64 * gibibyte).changesDisk)
    let plan = try SpacePlan(disk: disk, requestedBytes: 100 * gibibyte)
    XCTAssertTrue(plan.changesDisk)
    XCTAssertGreaterThanOrEqual(plan.freeBytes, 100 * gibibyte)
    XCTAssertEqual(plan.targetBytes % (1 << 20), 0)
  }

  func testKeepsTheReserveOfMacOS() throws {
    let disk = try StartupDisk.inspect(run: RecordedMac(containerGiB: 464).run)
    let maximum = SpacePlan.maximumBytes(for: disk)
    let plan = try SpacePlan(disk: disk, requestedBytes: maximum)
    XCTAssertGreaterThanOrEqual(plan.targetBytes, 220 * gibibyte)
    for bytes in [maximum + 1, SpacePlan.minimumBytes - 1] {
      XCTAssertThrowsError(try SpacePlan(disk: disk, requestedBytes: bytes))
    }
  }

  func testMakesExactlyTheAcceptedChange() throws {
    let mac = RecordedMac(containerGiB: 464)
    let plan = try SpacePlan(
      disk: StartupDisk.inspect(run: mac.run), requestedBytes: 64 * gibibyte)
    _ = try SpaceMaker(run: mac.run).apply(
      requestedBytes: 64 * gibibyte, acceptedDigest: plan.digest)
    XCTAssertEqual(mac.changes.count, 1)
    XCTAssertTrue(
      mac.changes[0].contains(
        "\"/usr/sbin/diskutil verifyVolume / && /usr/sbin/diskutil apfs resizeContainer disk0s2 \(plan.targetBytes)\" with prompt"
      ), mac.changes[0])
  }

  func testChangesNothingWithoutPowerOrAnExactPlan() throws {
    let mac = RecordedMac(containerGiB: 464)
    let maker = SpaceMaker(run: mac.run)
    let accepted = try SpacePlan(
      disk: StartupDisk.inspect(run: mac.run), requestedBytes: 64 * gibibyte
    ).digest
    func assertStops(_ expected: IntelMacError, gibibytes: UInt64 = 64) {
      XCTAssertThrowsError(
        try maker.apply(requestedBytes: gibibytes * gibibyte, acceptedDigest: accepted)
      ) { XCTAssertEqual($0 as? IntelMacError, expected) }
    }
    assertStops(.planChanged, gibibytes: 65)
    mac.power = "Now drawing from 'Battery Power'"
    assertStops(.onBattery)
    mac.power = "Now drawing from 'AC Power'"
    mac.setContainer(bytes: 463 * gibibyte, minimum: 200 * gibibyte)
    assertStops(.planChanged)
    XCTAssertEqual(mac.changes, [])
  }

  func testDoesNotTrustAResizeThatChangedNothing() throws {
    let mac = RecordedMac(containerGiB: 464)
    mac.resizeWorks = false
    let plan = try SpacePlan(
      disk: StartupDisk.inspect(run: mac.run), requestedBytes: 64 * gibibyte)
    XCTAssertThrowsError(
      try SpaceMaker(run: mac.run).apply(
        requestedBytes: 64 * gibibyte, acceptedDigest: plan.digest)
    ) { XCTAssertEqual($0 as? IntelMacError, .resizeNotConfirmed) }
  }
}
