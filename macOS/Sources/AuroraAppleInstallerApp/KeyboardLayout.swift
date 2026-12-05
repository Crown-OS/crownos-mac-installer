import AuroraAppleInstallerTrustCore
import Carbon.HIToolbox
import IOKit.hid

/// macOS's current keyboard layout as its input source ID, for the installed
/// system's first boot (`keyboard=` in install.conf). Nil when macOS names
/// none, or one install.conf can't carry: the first boot then asks.
@MainActor
func currentKeyboardLayout() -> String? {
  guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
    let property = TISGetInputSourceProperty(source, kTISPropertyInputSourceID)
  else { return nil }
  let id = Unmanaged<CFString>.fromOpaque(property).takeUnretainedValue() as String
  return InstallConf.isValidKeyboard(id) ? id : nil
}

/// What macOS's current keyboard layout types on each key, as install.conf's
/// `keymap=`: any layout macOS has, a custom one too, reaches the first boot's
/// console. Dead keys type their accent. Nil when the layout has no Unicode
/// key table, the keymap can't be carried, or the keyboard last typed on
/// places its keys differently from the built-in one the first boot types on.
@MainActor
func currentKeyboardKeymap() -> String? {
  guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
    let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
  else { return nil }
  let table = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
  // macOS names only the type of the keyboard last typed on.
  let keyboardType = LMGetKbdType()
  let lastTypedISO = Int(KBGetLayoutType(Int16(keyboardType))) == Int(kKeyboardISO)
  guard keymapFitsFirstBoot(lastTypedISO: lastTypedISO, builtInISO: builtInKeyboardIsISO()) else {
    return nil
  }
  let levels = [0, shiftKey, optionKey, shiftKey | optionKey]
  return table.withUnsafeBytes { bytes -> String? in
    guard let layout = bytes.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else {
      return nil
    }
    let entries = linuxKeys(keyboardType: keyboardType).compactMap { key -> String? in
      let typed = levels.map { typedCode(layout, key: key.mac, modifiers: $0, type: keyboardType) }
      return typed.allSatisfy(\.isEmpty) ? nil : "\(key.linux):" + typed.joined(separator: ",")
    }
    let keymap = entries.joined(separator: " ")
    return InstallConf.isValidKeymap(keymap) ? keymap : nil
  }
}

/// Whether a keymap read for the keyboard last typed on also fits the one the
/// first boot types on: the built-in keyboard, when the Mac has one. An ISO
/// and a non-ISO keyboard put different keys at Linux's KEY_GRAVE and
/// KEY_102ND (see `linuxKeys`).
func keymapFitsFirstBoot(lastTypedISO: Bool, builtInISO: Bool?) -> Bool {
  builtInISO.map { $0 == lastTypedISO } ?? true
}

/// Whether the Mac's built-in keyboard is ISO, from its HID country code
/// (13, International ISO): the code Linux's hid-apple reads to place those
/// keys. Nil when the Mac has no built-in keyboard, or it names no code.
func builtInKeyboardIsISO() -> Bool? {
  let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
  let keyboards: [String: Any] = [
    kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop,
    kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard,
  ]
  IOHIDManagerSetDeviceMatching(manager, keyboards as CFDictionary)
  let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? []
  let isBuiltIn = { (device: IOHIDDevice) in
    IOHIDDeviceGetProperty(device, kIOHIDBuiltInKey as CFString) as? Bool == true
  }
  guard let builtIn = devices.first(where: isBuiltIn),
    let country = IOHIDDeviceGetProperty(builtIn, kIOHIDCountryCodeKey as CFString) as? Int
  else { return nil }
  return country == 13
}

/// The typing keys' Linux keycodes, by macOS virtual key code. On an ISO
/// keyboard macOS names the key left of 1 kVK_ISO_Section and the one beside
/// left Shift kVK_ANSI_Grave; Linux's hid-apple reports them at a PC's
/// positions, KEY_GRAVE and KEY_102ND.
private func linuxKeys(keyboardType: UInt8) -> [(mac: Int, linux: Int)] {
  var keys: [(mac: Int, linux: Int)] = [
    (kVK_ANSI_1, 2), (kVK_ANSI_2, 3), (kVK_ANSI_3, 4), (kVK_ANSI_4, 5), (kVK_ANSI_5, 6),
    (kVK_ANSI_6, 7), (kVK_ANSI_7, 8), (kVK_ANSI_8, 9), (kVK_ANSI_9, 10), (kVK_ANSI_0, 11),
    (kVK_ANSI_Minus, 12), (kVK_ANSI_Equal, 13),
    (kVK_ANSI_Q, 16), (kVK_ANSI_W, 17), (kVK_ANSI_E, 18), (kVK_ANSI_R, 19), (kVK_ANSI_T, 20),
    (kVK_ANSI_Y, 21), (kVK_ANSI_U, 22), (kVK_ANSI_I, 23), (kVK_ANSI_O, 24), (kVK_ANSI_P, 25),
    (kVK_ANSI_LeftBracket, 26), (kVK_ANSI_RightBracket, 27),
    (kVK_ANSI_A, 30), (kVK_ANSI_S, 31), (kVK_ANSI_D, 32), (kVK_ANSI_F, 33), (kVK_ANSI_G, 34),
    (kVK_ANSI_H, 35), (kVK_ANSI_J, 36), (kVK_ANSI_K, 37), (kVK_ANSI_L, 38),
    (kVK_ANSI_Semicolon, 39), (kVK_ANSI_Quote, 40), (kVK_ANSI_Backslash, 43),
    (kVK_ANSI_Z, 44), (kVK_ANSI_X, 45), (kVK_ANSI_C, 46), (kVK_ANSI_V, 47), (kVK_ANSI_B, 48),
    (kVK_ANSI_N, 49), (kVK_ANSI_M, 50), (kVK_ANSI_Comma, 51), (kVK_ANSI_Period, 52),
    (kVK_ANSI_Slash, 53), (kVK_Space, 57),
  ]
  let physical = Int(KBGetLayoutType(Int16(keyboardType)))
  if physical == Int(kKeyboardISO) {
    keys += [(kVK_ISO_Section, 41), (kVK_ANSI_Grave, 86)]
  } else {
    keys.append((kVK_ANSI_Grave, 41))
  }
  if physical == Int(kKeyboardJIS) {
    keys += [(kVK_JIS_Underscore, 89), (kVK_JIS_Yen, 124)]
  }
  return keys.sorted { $0.linux < $1.linux }
}

/// The one printable character a key types with these modifiers, as install.conf's
/// hex code point, or "" for none: the Linux console holds code points below U+F000.
private func typedCode(
  _ layout: UnsafePointer<UCKeyboardLayout>, key: Int, modifiers: Int, type: UInt8
) -> String {
  var deadKeyState: UInt32 = 0
  var length = 0
  var units = [UniChar](repeating: 0, count: 4)
  let status = UCKeyTranslate(
    layout, UInt16(key), UInt16(kUCKeyActionDown), UInt32(modifiers >> 8) & 0xFF, UInt32(type),
    OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeyState, units.count, &length, &units)
  guard status == noErr else { return "" }
  let scalars = String(utf16CodeUnits: units, count: length).unicodeScalars
  guard scalars.count == 1, let value = scalars.first?.value, value >= 0x20, value != 0x7F,
    !(0x80..<0xA0).contains(value), value < 0xF000
  else { return "" }
  return String(value, radix: 16)
}
