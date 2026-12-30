#if os(macOS)
  import IntelMacCore
  import SwiftUI

  struct InstallationView: View {
    @ObservedObject var model: InstallationModel
    @State private var asksBeforeErase = false
    @State private var asksBeforeResize = false

    var body: some View {
      VStack(alignment: .leading, spacing: 20) {
        Text("Install CrownOS beside macOS").font(.largeTitle.bold())
        ScrollView { content.frame(maxWidth: .infinity, alignment: .leading) }
        if model.isBusy {
          Text(model.status)
          if let progress = model.progress {
            ProgressView(value: progress)
          } else {
            ProgressView().progressViewStyle(.linear)
          }
        }
        if let failure = model.failure {
          Label(failure, systemImage: "exclamationmark.triangle").foregroundColor(.red)
            .textSelection(.enabled)
        }
      }
      .padding(28)
      .onAppear { if model.overview == nil { model.check() } }
    }

    @ViewBuilder private var content: some View {
      switch model.step {
      case .check, .download: releaseStep
      case .drive: driveStep
      case .space: spaceStep
      case .restart: restartStep
      }
    }

    private var releaseStep: some View {
      VStack(alignment: .leading, spacing: 12) {
        Text("Back up this Mac before you start. You need a USB drive that can be erased.")
        if let entry = model.release?.entry, let overview = model.overview {
          Text("CrownOS \(entry.version) for \(overview.hardware.model)").font(.headline)
          ForEach(entry.limitations, id: \.self) { Label($0, systemImage: "info.circle") }
          Button("Download CrownOS") { model.download() }.disabled(model.isBusy)
        } else {
          Button("Check again") { model.check() }.disabled(model.isBusy)
        }
      }
    }

    private var driveStep: some View {
      VStack(alignment: .leading, spacing: 12) {
        Text("Choose the USB drive. Everything on it will be erased.")
        Picker("USB drive", selection: $model.selectedDrive) {
          Text("Choose a drive").tag(USBDrive?.none)
          ForEach(model.drives, id: \.digest) { drive in
            Text("\(drive.name), \(gibibytes(drive.bytes)) (\(drive.device))")
              .tag(USBDrive?.some(drive))
          }
        }
        HStack {
          Button("Look again") { model.refreshDrives() }
          Button("Erase and write…") { asksBeforeErase = true }.disabled(model.selectedDrive == nil)
        }
      }
      .disabled(model.isBusy)
      .confirmationDialog(
        "Erase \(model.selectedDrive?.name ?? "the drive")?", isPresented: $asksBeforeErase
      ) {
        Button("Erase and write", role: .destructive) { model.writeDrive() }
      } message: {
        Text("All data on this USB drive will be lost.")
      }
    }

    private var spaceStep: some View {
      VStack(alignment: .leading, spacing: 12) {
        Text("Choose the space for CrownOS. macOS, its data and its settings stay on this Mac.")
        if let overview = model.overview {
          let minimum = Double(SpacePlan.minimumBytes >> 30)
          let maximum = Double(overview.maximumBytes >> 30)
          if maximum > minimum {
            Slider(value: $model.gibibytes, in: minimum...maximum) { isEditing in
              if !isEditing { model.updatePlan() }
            }
          }
        }
        if let plan = model.plan {
          Text("CrownOS: \(gibibytes(plan.freeBytes))")
          Text("macOS: \(gibibytes(plan.currentBytes)) → \(gibibytes(plan.targetBytes))")
          Button(plan.changesDisk ? "Make space…" : "Use the free space") {
            if plan.changesDisk { asksBeforeResize = true } else { model.makeSpace() }
          }
        } else {
          Button("Calculate again") { model.updatePlan() }
        }
      }
      .disabled(model.isBusy)
      .confirmationDialog("Make macOS smaller?", isPresented: $asksBeforeResize) {
        Button("Make space") { model.makeSpace() }
      } message: {
        Text("Keep the power adapter connected. The Mac can be slow for a few minutes.")
      }
    }

    private var restartStep: some View {
      VStack(alignment: .leading, spacing: 12) {
        Text("The USB drive and the free space are ready.").font(.headline)
        Text("1. Shut down this Mac. Leave the USB drive connected.")
        Text("2. Hold Option (⌥) and press the power button until you see the disks.")
        Text("3. Choose EFI Boot.")
        Text("4. In the CrownOS installer, choose the free space. Do not choose Erase disk.")
        Text("To start macOS later, hold Option again and choose the macOS disk.")
      }
    }

    private func gibibytes(_ bytes: UInt64) -> String { "\(bytes >> 30) GiB" }
  }
#endif
