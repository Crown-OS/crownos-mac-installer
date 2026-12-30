import Foundation

/// Runs a macOS tool and returns its output. Tests use recorded output.
public typealias CommandRunner =
  @Sendable (_ executable: String, _ arguments: [String]) throws -> Data

public enum SystemCommand {
  public static let run: CommandRunner = { executable, arguments in
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.standardInput = FileHandle.nullDevice
    let output = Pipe()
    let errors = Pipe()
    process.standardOutput = output
    process.standardError = errors
    let collector = ErrorCollector(errors.fileHandleForReading)
    try process.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    let detail = collector.text()
    guard process.terminationReason == .exit, process.terminationStatus == 0 else {
      throw IntelMacError.commandFailed(detail.isEmpty ? executable : detail)
    }
    return data
  }

  static func propertyList(_ data: Data) throws -> [String: Any] {
    let value = try? PropertyListSerialization.propertyList(from: data, format: nil)
    guard let dictionary = value as? [String: Any] else {
      throw IntelMacError.commandFailed("unreadable diskutil answer")
    }
    return dictionary
  }
}

/// Reads the error output beside the standard output, so neither pipe fills up.
private final class ErrorCollector: @unchecked Sendable {
  private let done = DispatchGroup()
  private var data = Data()

  init(_ handle: FileHandle) {
    done.enter()
    DispatchQueue.global().async { [self] in
      data = handle.readDataToEndOfFile()
      done.leave()
    }
  }

  func text() -> String {
    done.wait()
    return String(decoding: data.suffix(2_000), as: UTF8.self)
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
