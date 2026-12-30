import DescriptorChannel
import DistributionCatalog
import Foundation

/// Opens a whole disk for reading and writing, and returns its descriptor.
public typealias DiskOpener = @Sendable (_ drive: USBDrive) throws -> Int32

public struct USBWriter: Sendable {
  public enum Step: Sendable, Equatable {
    case writing(UInt64)
    case verifying(UInt64)
  }

  static let chunkBytes = 4 << 20
  private let run: CommandRunner
  private let open: DiskOpener

  public init(
    run: @escaping CommandRunner = SystemCommand.run,
    open: @escaping DiskOpener = AuthorizedDisk.open
  ) {
    self.run = run
    self.open = open
  }

  public func write(
    image: URL, artifact: DistributionArtifact, acceptedDigest: String,
    progress: (Step) -> Void = { _ in }
  ) throws {
    let drive = try USBDrive.accepted(acceptedDigest, imageBytes: artifact.size, run: run)
    _ = try run(StartupDisk.diskutil, ["unmountDisk", drive.device])
    let descriptor = try open(drive)
    let disk = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
    var isOpen = true
    defer { if isOpen { try? disk.close() } }
    // The names of disks can change while the password question is open.
    guard try USBDrive.inspect(drive.device, run: run) == drive else {
      throw IntelMacError.driveChanged
    }
    try copy(image, artifact, to: disk, blockBytes: Int(drive.blockBytes)) {
      progress(.writing($0))
    }
    try verify(disk, artifact, blockBytes: Int(drive.blockBytes)) { progress(.verifying($0)) }
    isOpen = false
    try? disk.close()
    // The data is complete and checked. A failed eject is not a failed write.
    _ = try? run(StartupDisk.diskutil, ["eject", drive.device])
  }

  /// Hashes the bytes that go to the drive, because the file can change after
  /// the download check.
  private func copy(
    _ image: URL, _ artifact: DistributionArtifact, to disk: FileHandle, blockBytes: Int,
    progress: (UInt64) -> Void
  ) throws {
    let source = try FileHandle(forReadingFrom: image)
    defer { try? source.close() }
    var hasher = StreamingSHA256()
    var written: UInt64 = 0
    while written < artifact.size {
      let wanted = Int(min(UInt64(Self.chunkBytes), artifact.size - written))
      guard var chunk = try source.read(upToCount: wanted), chunk.count == wanted else {
        throw IntelMacError.writeFailed("the image file is incomplete")
      }
      hasher.update(chunk)
      // A raw disk accepts only complete blocks.
      chunk.append(Data(count: (blockBytes - chunk.count % blockBytes) % blockBytes))
      do { try disk.write(contentsOf: chunk) } catch {
        throw IntelMacError.writeFailed(error.localizedDescription)
      }
      written += UInt64(wanted)
      progress(written)
    }
    guard hasher.hexadecimalDigest() == artifact.sha256 else {
      throw IntelMacError.writeFailed("the image file changed")
    }
    // A raw disk has no cache to synchronize and can refuse the request.
    try? disk.synchronize()
  }

  private func verify(
    _ disk: FileHandle, _ artifact: DistributionArtifact, blockBytes: Int,
    progress: (UInt64) -> Void
  ) throws {
    do { try disk.seek(toOffset: 0) } catch { throw IntelMacError.verificationFailed }
    var hasher = StreamingSHA256()
    var checked: UInt64 = 0
    while checked < artifact.size {
      let wanted = Int(min(UInt64(Self.chunkBytes), artifact.size - checked))
      let aligned = (wanted + blockBytes - 1) / blockBytes * blockBytes
      guard let chunk = try? disk.read(upToCount: aligned), chunk.count >= wanted else {
        throw IntelMacError.verificationFailed
      }
      hasher.update(chunk.prefix(wanted))
      checked += UInt64(wanted)
      progress(checked)
    }
    guard hasher.hexadecimalDigest() == artifact.sha256 else {
      throw IntelMacError.verificationFailed
    }
  }
}

public enum AuthorizedDisk {
  /// Asks macOS for the disk through `authopen`, which shows the password
  /// question and gives back only this one descriptor. The installer itself
  /// never runs as root.
  public static let open: DiskOpener = { drive in
    guard StartupDisk.isWholeDisk(drive.device) else { throw IntelMacError.driveChanged }
    var sockets: [Int32] = [-1, -1]
    #if canImport(Darwin)
      let streamType = SOCK_STREAM
    #else
      let streamType = Int32(SOCK_STREAM.rawValue)
    #endif
    guard socketpair(AF_UNIX, streamType, 0, &sockets) == 0 else {
      throw IntelMacError.accessDenied
    }
    let receiver = FileHandle(fileDescriptor: sockets[0], closeOnDealloc: true)
    let sender = FileHandle(fileDescriptor: sockets[1], closeOnDealloc: true)
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/libexec/authopen")
    process.arguments = ["-stdoutpipe", "-o", "\(O_RDWR)", "/dev/r\(drive.device)"]
    process.standardOutput = sender
    try process.run()
    // Without this copy, the receiver sees the end when authopen stops.
    try sender.close()
    let descriptor = crownos_receive_descriptor(receiver.fileDescriptor)
    process.waitUntilExit()
    guard descriptor >= 0 else { throw IntelMacError.accessDenied }
    guard process.terminationStatus == 0 else {
      close(descriptor)
      throw IntelMacError.accessDenied
    }
    #if canImport(Darwin)
      _ = fcntl(descriptor, F_NOCACHE, 1)
    #endif
    return descriptor
  }
}
