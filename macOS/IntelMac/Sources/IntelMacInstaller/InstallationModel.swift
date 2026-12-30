#if os(macOS)
  import DistributionCatalog
  import Foundation
  import IntelMacCore

  @MainActor
  final class InstallationModel: ObservableObject {
    enum Step: Int, CaseIterable {
      case check, download, drive, space, restart
    }

    @Published private(set) var step = Step.check
    @Published private(set) var isBusy = false
    @Published private(set) var progress: Double?
    @Published private(set) var status = ""
    @Published var failure: String?
    @Published private(set) var overview: IntelMacInstallation.Overview?
    @Published private(set) var release: DistributionRelease?
    @Published private(set) var drives = [USBDrive]()
    @Published var selectedDrive: USBDrive?
    @Published private(set) var plan: SpacePlan?
    @Published var gibibytes = Double(SpacePlan.recommendedBytes >> 30)
    private var image: URL?

    func check() {
      perform("Checking this Mac and the signed release list") {
        let installation = try IntelMacInstallation()
        let overview = try await Self.inBackground { try installation.overview() }
        self.release = try await installation.release()
        self.overview = overview
        self.gibibytes = Double(min(overview.recommendedBytes, overview.maximumBytes) >> 30)
      }
    }

    func download() {
      guard let release else { return }
      step = .download
      perform("Downloading and checking CrownOS \(release.entry.version)") {
        self.image = try await IntelMacInstallation().image(release) { bytes in
          Task { @MainActor in self.progress = Double(bytes) / Double(release.image.size) }
        }
        self.step = .drive
        try await self.loadDrives()
      }
    }

    func refreshDrives() { perform("Looking for USB drives") { try await self.loadDrives() } }

    func writeDrive() {
      guard let release, let image, let selectedDrive else { return }
      perform("Writing the USB drive") {
        let digest = selectedDrive.digest
        try await Self.inBackground {
          try IntelMacInstallation().write(image, of: release, acceptedDigest: digest) { step in
            Task { @MainActor in self.show(step, of: release.image.size) }
          }
        }
        self.step = .space
        try await self.loadPlan()
      }
    }

    func updatePlan() { perform("Calculating the new disk layout") { try await self.loadPlan() } }

    func makeSpace() {
      guard let plan else { return }
      let bytes = requestedBytes
      perform("Checking the startup disk, then making space") {
        _ = try await Self.inBackground {
          try IntelMacInstallation().makeSpace(bytes: bytes, acceptedDigest: plan.digest)
        }
        self.step = .restart
      }
    }

    private var requestedBytes: UInt64 { UInt64(gibibytes) << 30 }

    private func loadDrives() async throws {
      drives = try await Self.inBackground { try IntelMacInstallation().drives() }
      selectedDrive = nil
    }

    private func loadPlan() async throws {
      plan = nil
      let bytes = requestedBytes
      plan = try await Self.inBackground { try IntelMacInstallation().plan(bytes: bytes) }
    }

    private func show(_ step: USBWriter.Step, of total: UInt64) {
      switch step {
      case .writing(let bytes):
        progress = Double(bytes) / Double(total)
      case .verifying(let bytes):
        status = "Checking the USB drive"
        progress = Double(bytes) / Double(total)
      }
    }

    private func perform(_ status: String, _ work: @escaping @MainActor () async throws -> Void) {
      guard !isBusy else { return }
      isBusy = true
      self.status = status
      progress = nil
      failure = nil
      Task {
        do { try await work() } catch { failure = error.localizedDescription }
        progress = nil
        isBusy = false
      }
    }

    private static func inBackground<Value: Sendable>(
      _ work: @escaping @Sendable () throws -> Value
    ) async throws -> Value {
      try await Task.detached(priority: .userInitiated, operation: work).value
    }
  }
#endif
