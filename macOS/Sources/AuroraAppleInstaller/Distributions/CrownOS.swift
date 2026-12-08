extension DistributionDescriptor {
  /// CrownOS: Aurora's stock Aurora Alarm minimal image, unchanged, plus a
  /// thin CrownOS layer that installs the desktop on first boot. Its signed
  /// catalog is CrownOS's own (`Release/`), with the one profile
  /// `crownos-desktop`.
  public static let crownos = DistributionDescriptor(
    distribution: .crownos, title: "CrownOS", shortTitle: "CrownOS",
    desktops: [.crownosDesktop],
    noticeMarkdown:
      "CrownOS is based on Aurora Alarm (Arch Linux ARM) from Aurora Silicon and is not "
      + "provided or endorsed by Aurora Silicon, Arch Linux or Arch Linux ARM.",
    payloadLayouts: [.init("alarm-btrfs-v1", filesystem: "btrfs")],
    capabilities: [],
    availability: .everyone,
    summary: "The CrownOS desktop",
    pitch: "A polished, macOS-like desktop on Arch Linux ARM. Installs itself on first boot.")
}

extension DesktopDescriptor {
  /// CrownOS's own desktop: its compositor, top bar and dock.
  public static let crownosDesktop = DesktopDescriptor(
    .crownosDesktop, title: "CrownOS Desktop", blurb: "Top bar, dock and launcher",
    illustration: .topBar)
}
