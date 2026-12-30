import Foundation
import XCTest

@testable import IntelMacCore

final class MacHardwareTests: XCTestCase {
  private func report(_ items: [[String: String]]) throws -> Data {
    try PropertyListSerialization.data(
      fromPropertyList: [["_dataType": "SPiBridgeDataType", "_items": items]], format: .xml,
      options: 0)
  }

  private func chip(_ model: String, _ items: [[String: String]]) throws -> SecurityChip {
    MacHardware.securityChip(model: model, bridgeReport: try report(items))
  }

  func testFindsTheT2ChipInTheModelOrInTheReport() throws {
    XCTAssertEqual(try chip("MacBookPro15,1", []), .t2)
    let t2 = ["ibridge_model_name": "Apple T2 Security Chip"]
    XCTAssertEqual(try chip("MacBookPro99,1", [t2]), .t2)
    XCTAssertEqual(try chip("MacBookPro11,1", []), .none)
    let t1 = ["ibridge_model_name": "Apple T1 Security Chip"]
    XCTAssertEqual(try chip("MacBookPro13,2", [t1]), .none)
  }

  func testAnUnclearReportIsNotAMacWithoutT2() throws {
    XCTAssertEqual(try chip("MacBookPro11,1", [["_name": "Controller"]]), .unknown)
    for data in [Data(), Data("[]".utf8)] {
      XCTAssertEqual(
        MacHardware.securityChip(model: "MacBookPro11,1", bridgeReport: data), .unknown)
    }
  }

  func testRefusesEveryMacThatIsNotQualified() {
    func check(_ model: String, _ chip: SecurityChip, apple: Bool = false) -> IntelMacError? {
      do {
        try MacHardware(model: model, isAppleSilicon: apple, securityChip: chip)
          .requireSupported()
        return nil
      } catch { return error as? IntelMacError }
    }
    XCTAssertNil(check("MacBookPro11,1", .none))
    XCTAssertEqual(check("MacBookPro15,1", .t2), .hasT2("MacBookPro15,1"))
    XCTAssertEqual(check("MacBookPro11,1", .unknown), .cannotCheckT2)
    XCTAssertEqual(check("Mac14,2", .none, apple: true), .appleSilicon)
    XCTAssertEqual(check("VirtualMac2,1", .none), .unknownModel("VirtualMac2,1"))
    XCTAssertTrue(MacHardware.qualifiedT2Models.isEmpty)
  }
}
