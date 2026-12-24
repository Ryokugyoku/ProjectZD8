import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 主要値と分類に対応する SF Symbol 名の規則を検証します。
@MainActor
final class LiveTelemetrySampleSymbolsTests: XCTestCase {
    /// 主要 KPI 6 項目（回転数・車速・水温・油温・スロットル開度・バッテリー電圧）が固有の記号に対応します。
    ///
    /// 責務: `primarySymbolMap` に登録された全 6 PID のシンボルマッピングを確かめます。
    func testPrimarySymbolsForAllSixKPIRequests() {
        let expected: [(UInt8, String)] = [
            (0x0C, "gauge.with.dots.needle.67percent"),
            (0x0D, "road.lanes"),
            (0x05, "thermometer.medium"),
            (0x5C, "oilcan.fill"),
            (0x11, "slider.horizontal.3"),
            (0x42, "battery.100percent")
        ]

        for (pid, symbol) in expected {
            let request = OBDPIDRequest(service: 0x01, pid: UInt16(pid))
            XCTAssertEqual(LiveTelemetrySampleSymbols.primarySymbol(for: request), symbol, String(format: "01 %02X", pid))
        }
    }

    /// それ以外は、サービス番号だけが違う主要 PID 番号も含めて波形の記号です。
    ///
    /// 責務: 未登録 PID および Service `0x01` 以外の境界で汎用記号 `waveform.path.ecg` が返ることを確かめます。
    func testPrimarySymbolForOtherRequests() {
        let requests = [
            OBDPIDRequest(service: 0x01, pid: 0x0F),
            OBDPIDRequest(service: 0x01, pid: 0x10),
            OBDPIDRequest(service: 0x21, pid: 0x17),
            OBDPIDRequest(service: 0x22, pid: 0x0C),
            OBDPIDRequest(service: 0x22, pid: 0x0D),
            OBDPIDRequest(service: 0x22, pid: 0x05),
            OBDPIDRequest(service: 0x22, pid: 0x5C),
            OBDPIDRequest(service: 0x22, pid: 0x11),
            OBDPIDRequest(service: 0x22, pid: 0x42)
        ]
        for request in requests {
            XCTAssertEqual(LiveTelemetrySampleSymbols.primarySymbol(for: request), "waveform.path.ecg", "\(request)")
        }
    }

    /// 5つの分類はそれぞれ固有の記号に対応します。
    ///
    /// 責務: `categorySymbol(for:)` の全分類を確かめます。
    func testCategorySymbolForEachCategory() {
        let expected: [OBDPIDCategory: String] = [
            .engine: "engine.combustion",
            .thermalManagement: "thermometer.medium",
            .drivetrain: "gearshape.2",
            .drivingBehavior: "road.lanes",
            .electrical: "bolt.car"
        ]
        XCTAssertEqual(expected.count, OBDPIDCategory.allCases.count)
        for category in OBDPIDCategory.allCases {
            XCTAssertEqual(LiveTelemetrySampleSymbols.categorySymbol(for: category), expected[category], "\(category)")
        }
    }
}
