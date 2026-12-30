#if os(macOS)
  import DistributionCatalog
  import Foundation
  import IntelMacCore

  /// `--engine COMMAND` for another front end. Each output line is one JSON
  /// object: `progress`, then `result` or `error`. Exit status 0 is success.
  enum EngineCommand {
    static let usage = """
      inspect | plan --bytes N | shrink --bytes N --accept DIGEST | release | download \
      | drives | write --accept DIGEST
      """

    static func run(_ arguments: [String]) async -> Int32 {
      do {
        try await perform(arguments)
        return 0
      } catch {
        print(Line(event: "error", value: error.localizedDescription))
        return 1
      }
    }

    private static func perform(_ arguments: [String]) async throws {
      let installation = try IntelMacInstallation()
      let options = Options(arguments.dropFirst())
      switch arguments.first {
      case "inspect":
        print(Line(event: "result", value: try installation.overview()))
      case "plan":
        let plan = try installation.plan(bytes: try options.bytes())
        print(Line(event: "result", value: AcceptablePlan(plan: plan, digest: plan.digest)))
      case "shrink":
        let plan = try installation.makeSpace(
          bytes: try options.bytes(), acceptedDigest: try options.accepted())
        print(Line(event: "result", value: AcceptablePlan(plan: plan, digest: plan.digest)))
      case "release":
        print(Line(event: "result", value: try await installation.release().entry))
      case "download":
        print(Line(event: "result", value: try await image(installation).1.path))
      case "drives":
        let drives = try installation.drives().map {
          AcceptableDrive(drive: $0, digest: $0.digest)
        }
        print(Line(event: "result", value: drives))
      case "write":
        let digest = try options.accepted()
        let (release, image) = try await image(installation)
        try installation.write(image, of: release, acceptedDigest: digest) { step in
          switch step {
          case .writing(let bytes): report("write", bytes, of: release.image.size)
          case .verifying(let bytes): report("verify", bytes, of: release.image.size)
          }
        }
        print(Line(event: "result", value: digest))
      default:
        throw UsageError(message: "usage: --engine \(usage)")
      }
    }

    private static func image(_ installation: IntelMacInstallation) async throws
      -> (DistributionRelease, URL)
    {
      let release = try await installation.release()
      let size = release.image.size
      return (release, try await installation.image(release) { report("download", $0, of: size) })
    }

    @Sendable private static func report(_ step: String, _ bytes: UInt64, of total: UInt64) {
      print(Line(event: "progress", value: Progress(step: step, bytes: bytes, total: total)))
    }

    private static func print<Value: Encodable>(_ line: Line<Value>) {
      guard var data = try? JSONEncoder().encode(line) else { return }
      data.append(0x0A)
      FileHandle.standardOutput.write(data)
    }
  }

  private struct Line<Value: Encodable>: Encodable {
    let event: String
    let value: Value
  }

  private struct Progress: Encodable {
    let step: String
    let bytes: UInt64
    let total: UInt64
  }

  private struct AcceptablePlan: Encodable {
    let plan: SpacePlan
    let digest: String
  }

  private struct AcceptableDrive: Encodable {
    let drive: USBDrive
    let digest: String
  }

  private struct UsageError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
  }

  private struct Options {
    private let arguments: [String]

    init(_ arguments: ArraySlice<String>) { self.arguments = Array(arguments) }

    func bytes() throws -> UInt64 {
      guard let bytes = value("--bytes").flatMap(UInt64.init) else {
        throw UsageError(message: "--bytes needs a number")
      }
      return bytes
    }

    func accepted() throws -> String {
      guard let digest = value("--accept") else {
        throw UsageError(message: "--accept needs the digest that the person accepted")
      }
      return digest
    }

    private func value(_ name: String) -> String? {
      guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else {
        return nil
      }
      return arguments[index + 1]
    }
  }
#endif
