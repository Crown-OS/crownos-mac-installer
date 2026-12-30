import DescriptorChannel
import DistributionCatalog
import Foundation
import XCTest

@testable import IntelMacCore

private final class Requests: @unchecked Sendable {
  var ranges = [Range<UInt64>]()
}

final class ImageTests: XCTestCase {
  private var directory = FileManager.default.temporaryDirectory
  private let content = Data((0..<10_000).map { UInt8(truncatingIfNeeded: $0 * 7) })
  private let requests = Requests()

  override func setUpWithError() throws {
    directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    try FileManager.default.removeItem(at: directory)
  }

  private func artifact() throws -> DistributionArtifact {
    var hasher = StreamingSHA256()
    hasher.update(content)
    return DistributionArtifact(
      url: try XCTUnwrap(URL(string: "https://first.invalid/crownos.iso")),
      mirrors: [try XCTUnwrap(URL(string: "https://second.invalid/crownos.iso"))],
      size: UInt64(content.count), sha256: hasher.hexadecimalDigest())
  }

  private func download(_ files: [String: Data], stopAfter: Int = .max) -> ImageDownload {
    let requests = requests
    return ImageDownload(
      directory: directory,
      download: { url, range in
        requests.ranges.append(range)
        guard requests.ranges.count <= stopAfter, let file = files[url.host ?? ""] else {
          throw IntelMacError.downloadFailed
        }
        return Data(file[Int(range.lowerBound)..<Int(range.upperBound)])
      }, partBytes: 1_024)
  }

  func testContinuesAStoppedDownload() async throws {
    let artifact = try artifact()
    let stopped = download(["first.invalid": content], stopAfter: 3)
    do {
      _ = try await stopped.image(artifact)
      XCTFail("the download must stop")
    } catch { XCTAssertEqual(error as? IntelMacError, .downloadFailed) }
    requests.ranges = []
    let image = try await download(["first.invalid": content]).image(artifact)
    XCTAssertEqual(requests.ranges.first?.lowerBound, 3_072)
    XCTAssertEqual(try Data(contentsOf: image), content)
    requests.ranges = []
    _ = try await download([:]).image(artifact)
    XCTAssertEqual(requests.ranges, [])
  }

  func testAcceptsOnlyTheExactImage() async throws {
    let artifact = try artifact()
    let changed = Data(content.reversed())
    let image = try await download(["first.invalid": changed, "second.invalid": content])
      .image(artifact)
    XCTAssertEqual(try Data(contentsOf: image), content)
    try changed.write(to: image)
    do {
      _ = try await download(["first.invalid": changed]).image(artifact)
      XCTFail("a wrong image must be refused")
    } catch { XCTAssertEqual(error as? IntelMacError, .downloadFailed) }
    XCTAssertFalse(FileManager.default.fileExists(atPath: image.path))
  }

  /// A file in place of `/dev/rdiskN`.
  private func write(
    mac: RecordedMac = RecordedMac(), digest: String? = nil, damage: Bool = false,
    beforeOpen: @escaping @Sendable () -> Void = {}
  ) throws -> URL {
    let image = directory.appendingPathComponent("image.iso")
    try content.write(to: image)
    let disk = directory.appendingPathComponent("disk")
    try Data(count: 64_000).write(to: disk)
    let accepted = try digest ?? XCTUnwrap(USBDrive.list(run: mac.run).first).digest
    let path = disk.path
    let writer = USBWriter(run: mac.run) { _ in
      beforeOpen()
      return open(path, O_RDWR)
    }
    try writer.write(image: image, artifact: artifact(), acceptedDigest: accepted) { step in
      guard damage, case .writing(10_000) = step else { return }
      let handle = try? FileHandle(forWritingTo: disk)
      try? handle?.seek(toOffset: 5_000)
      try? handle?.write(contentsOf: Data([1, 2, 3, 4]))
      try? handle?.close()
    }
    return disk
  }

  func testWritesAndChecksTheAcceptedDrive() throws {
    let mac = RecordedMac()
    let disk = try Data(contentsOf: write(mac: mac))
    XCTAssertEqual(disk.prefix(content.count), content)
    XCTAssertEqual(mac.changes, ["diskutil unmountDisk disk2", "diskutil eject disk2"])
  }

  func testFindsDamagedData() {
    XCTAssertThrowsError(try write(damage: true)) {
      XCTAssertEqual($0 as? IntelMacError, .verificationFailed)
    }
  }

  func testNeverWritesAnotherDrive() throws {
    let mac = RecordedMac()
    XCTAssertThrowsError(try write(mac: mac, digest: "other")) {
      XCTAssertEqual($0 as? IntelMacError, .driveChanged)
    }
    XCTAssertEqual(mac.changes, [])
    XCTAssertThrowsError(
      try write(mac: mac) {
        mac.change(
          "diskutil info -plist disk2", ["DeviceTreePath": "IODeviceTree:/PCI0@0/XHC1@14/HS03"])
      }
    ) { XCTAssertEqual($0 as? IntelMacError, .driveChanged) }
    let disk = try Data(contentsOf: directory.appendingPathComponent("disk"))
    XCTAssertEqual(disk, Data(count: 64_000))
  }

  func testListsOnlyWritableUSBDrives() throws {
    for change: [String: Any] in [
      ["Internal": true], ["BusProtocol": "SATA"], ["WritableMedia": false], ["WholeDisk": false],
      ["VirtualOrPhysical": "Virtual"],
    ] {
      let mac = RecordedMac()
      mac.change("diskutil info -plist disk2", change)
      XCTAssertEqual(try USBDrive.list(run: mac.run), [])
    }
  }

  func testRefusesASmallDrive() throws {
    let mac = RecordedMac()
    mac.change("diskutil info -plist disk2", ["Size": 9_000])
    XCTAssertThrowsError(try write(mac: mac)) {
      XCTAssertEqual($0 as? IntelMacError, .unsafeDrive("it is too small"))
    }
  }

  func testReceivesADescriptorThroughASocket() throws {
    var sockets: [Int32] = [0, 0]
    #if canImport(Darwin)
      let streamType = SOCK_STREAM
    #else
      let streamType = Int32(SOCK_STREAM.rawValue)
    #endif
    XCTAssertEqual(socketpair(AF_UNIX, streamType, 0, &sockets), 0)
    defer { close(sockets[0]) }
    let file = directory.appendingPathComponent("file")
    try content.write(to: file)
    let sent = open(file.path, O_RDONLY)
    XCTAssertEqual(crownos_send_descriptor(sockets[1], sent), 0)
    close(sent)
    let received = crownos_receive_descriptor(sockets[0])
    XCTAssertGreaterThanOrEqual(received, 0)
    XCTAssertEqual(
      try FileHandle(fileDescriptor: received, closeOnDealloc: true).readToEnd(), content)
    close(sockets[1])
    XCTAssertEqual(crownos_receive_descriptor(sockets[0]), -1)
  }
}
