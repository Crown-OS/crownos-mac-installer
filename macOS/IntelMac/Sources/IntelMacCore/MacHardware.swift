import Foundation

public enum SecurityChip: String, Codable, Sendable {
  case none, t2, unknown
}

public struct MacHardware: Codable, Equatable, Sendable {
  public let model: String
  public let isAppleSilicon: Bool
  public let securityChip: SecurityChip

  public init(model: String, isAppleSilicon: Bool, securityChip: SecurityChip) {
    self.model = model
    self.isAppleSilicon = isAppleSilicon
    self.securityChip = securityChip
  }

  static let t2Models: Set<String> = [
    "iMacPro1,1", "iMac20,1", "iMac20,2", "MacBookAir8,1", "MacBookAir8,2", "MacBookAir9,1",
    "MacBookPro15,1", "MacBookPro15,2", "MacBookPro15,3", "MacBookPro15,4", "MacBookPro16,1",
    "MacBookPro16,2", "MacBookPro16,3", "MacBookPro16,4", "Macmini8,1", "MacPro7,1",
  ]

  /// T2 Macs that passed the physical installation tests. Add a model here only
  /// with its qualification report.
  static let qualifiedT2Models: Set<String> = []

  /// Reads the chip from `system_profiler SPiBridgeDataType -xml`. Macs with a
  /// T1 chip start without Apple's boot policy, so they count as no T2.
  static func securityChip(model: String, bridgeReport: Data) -> SecurityChip {
    if t2Models.contains(model) { return .t2 }
    let report = try? PropertyListSerialization.propertyList(from: bridgeReport, format: nil)
    guard let sections = report as? [[String: Any]], sections.count == 1,
      sections[0]["_dataType"] as? String == "SPiBridgeDataType",
      let items = sections[0]["_items"] as? [[String: Any]]
    else { return .unknown }
    let names = items.flatMap { $0.values.compactMap { $0 as? String } }
    if names.contains(where: { $0.contains("T2") }) { return .t2 }
    return items.isEmpty || names.contains { $0.contains("T1") } ? .none : .unknown
  }

  public func requireSupported() throws {
    guard !isAppleSilicon else { throw IntelMacError.appleSilicon }
    let pattern = "^(iMac|iMacPro|MacBook|MacBookAir|MacBookPro|Macmini|MacPro)[0-9]+,[0-9]+$"
    guard model.range(of: pattern, options: .regularExpression) != nil else {
      throw IntelMacError.unknownModel(model)
    }
    switch securityChip {
    case .none: return
    case .t2:
      guard Self.qualifiedT2Models.contains(model) else { throw IntelMacError.hasT2(model) }
    case .unknown: throw IntelMacError.cannotCheckT2
    }
  }
}

#if os(macOS)
  extension MacHardware {
    public static func current(run: CommandRunner = SystemCommand.run) throws -> MacHardware {
      let model = systemString("hw.model") ?? ""
      let report = try run("/usr/sbin/system_profiler", ["SPiBridgeDataType", "-xml"])
      return MacHardware(
        model: model,
        // Rosetta hides the real processor from hw.machine, but not from this.
        isAppleSilicon: systemFlag("hw.optional.arm64") || systemFlag("sysctl.proc_translated"),
        securityChip: securityChip(model: model, bridgeReport: report))
    }

    private static func systemString(_ name: String) -> String? {
      var size = 0
      guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 1 else { return nil }
      var buffer = [CChar](repeating: 0, count: size)
      guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
      return String(cString: buffer)
    }

    private static func systemFlag(_ name: String) -> Bool {
      var value: Int32 = 0
      var size = MemoryLayout<Int32>.size
      return sysctlbyname(name, &value, &size, nil, 0) == 0 && value != 0
    }
  }
#endif
