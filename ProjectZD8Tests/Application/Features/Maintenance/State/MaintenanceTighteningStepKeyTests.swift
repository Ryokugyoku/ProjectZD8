import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceTighteningStep` の表示用の書式キーを検証します。
final class MaintenanceTighteningStepKeyTests: XCTestCase {
    /// トルクの段階は `maintenance.fastener.step.torque` の書式キーを返します。
    ///
    /// 責務: トルク値が違ってもキーが変わらないことを確認します。
    func testTorqueStepFormatKey() {
        XCTAssertEqual(MaintenanceTighteningStep.torque(newtonMeters: 20).formatLocalizationKey, "maintenance.fastener.step.torque")
        XCTAssertEqual(MaintenanceTighteningStep.torque(newtonMeters: 0).formatLocalizationKey, "maintenance.fastener.step.torque")
    }

    /// 角度の段階は `maintenance.fastener.step.angle` の書式キーを返します。
    ///
    /// 責務: 角度が違ってもキーが変わらないことを確認します。
    func testAngleStepFormatKey() {
        XCTAssertEqual(MaintenanceTighteningStep.angle(degrees: 90).formatLocalizationKey, "maintenance.fastener.step.angle")
        XCTAssertEqual(MaintenanceTighteningStep.angle(degrees: 180).formatLocalizationKey, "maintenance.fastener.step.angle")
    }
}
