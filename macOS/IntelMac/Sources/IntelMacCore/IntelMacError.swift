import Foundation

/// A reason to stop. Each one leaves the disks as they were, except where the
/// text says something else.
public enum IntelMacError: Error, Equatable, Sendable {
  case appleSilicon
  case unknownModel(String)
  case hasT2(String)
  case cannotCheckT2
  case onBattery
  case unsupportedDisk(String)
  case notEnoughSpace(availableBytes: UInt64)
  case planChanged
  case commandFailed(String)
  case resizeNotConfirmed
  case downloadFailed
  case unsafeDrive(String)
  case driveChanged
  case accessDenied
  case writeFailed(String)
  case verificationFailed
}

extension IntelMacError: LocalizedError {
  public var errorDescription: String? {
    switch self {
    case .appleSilicon:
      return "This installer is for Intel Macs. Use the CrownOS Installer for Apple silicon."
    case .unknownModel(let model):
      return "\(model) is not a Mac model that this installer knows."
    case .hasT2(let model):
      return
        "\(model) has the Apple T2 chip. CrownOS is not qualified for T2 Macs yet. Do not change Startup Security to continue."
    case .cannotCheckT2:
      return "macOS did not say if this Mac has a T2 chip, so the installer stopped."
    case .onBattery:
      return "Connect the power adapter, then try again."
    case .unsupportedDisk(let reason):
      return "This installer cannot safely make space on the startup disk: \(reason)."
    case .notEnoughSpace(let bytes):
      return "macOS can give only \(bytes >> 30) GiB. Free some space in macOS, then try again."
    case .planChanged:
      return "The disk changed after you saw the plan. Look at the new plan before you continue."
    case .commandFailed(let detail):
      return "macOS reported an error: \(detail)"
    case .resizeNotConfirmed:
      return
        "macOS did not confirm the new size of its disk. Open Disk Utility and run First Aid before you try again."
    case .downloadFailed:
      return "No server had a valid copy of the CrownOS image. Check the connection and try again."
    case .unsafeDrive(let reason):
      return "This drive cannot be used: \(reason)."
    case .driveChanged:
      return "The USB drive changed. Choose it again."
    case .accessDenied:
      return "macOS did not give access to the USB drive. Nothing was written."
    case .writeFailed(let detail):
      return "The USB drive could not be written completely: \(detail). Write it again before use."
    case .verificationFailed:
      return "The USB drive does not hold the correct data. Use another drive."
    }
  }
}
