#if os(macOS)
  import XCTest
  @testable import AuroraAppleInstallerApp

  final class KeyboardLayoutTests: XCTestCase {
    func testAKeymapReadOnAnExternalANSIKeyboardIsNotHandedToABuiltInISOOne() {
      XCTAssertFalse(keymapFitsFirstBoot(lastTypedISO: false, builtInISO: true))
      XCTAssertFalse(keymapFitsFirstBoot(lastTypedISO: true, builtInISO: false))
    }

    func testAKeymapFitsWhenBothKeyboardsPlaceTheKeysAlikeOrTheMacHasNoBuiltInOne() {
      XCTAssertTrue(keymapFitsFirstBoot(lastTypedISO: true, builtInISO: true))
      XCTAssertTrue(keymapFitsFirstBoot(lastTypedISO: false, builtInISO: false))
      XCTAssertTrue(keymapFitsFirstBoot(lastTypedISO: true, builtInISO: nil))
      XCTAssertTrue(keymapFitsFirstBoot(lastTypedISO: false, builtInISO: nil))
    }
  }
#endif
