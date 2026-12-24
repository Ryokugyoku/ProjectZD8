import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `LiveTelemetrySampleEmphasis` の全閾値・境界値・非有限値・対象外 PID の強調判定を検証します。
@MainActor
final class LiveTelemetrySampleEmphasisTests: XCTestCase {
    private typealias Fixture = LiveTelemetryPanelTestFixture

    /// サンプルから `evaluate(_:)` と `init(sample:)` の双方が一致して判定されることを確かめます。
    ///
    /// 責務: 静的評価とイニシャライザの結果一致を検証します。
    private func assertEmphasis(
        pid: UInt16,
        service: UInt8 = 0x01,
        canonicalMetricKey: String? = nil,
        value: Double,
        expected: LiveTelemetrySampleEmphasis,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let sample = OBDPIDSample(
            request: OBDPIDRequest(service: service, pid: pid),
            nameKey: "test.pid.name",
            value: value,
            unit: "unit",
            canonicalMetricKey: canonicalMetricKey,
            observedAt: Fixture.observedAt
        )
        XCTAssertEqual(LiveTelemetrySampleEmphasis.evaluate(sample), expected, "evaluate(\(value))", file: file, line: line)
        XCTAssertEqual(LiveTelemetrySampleEmphasis(sample: sample), expected, "init(\(value))", file: file, line: line)
    }

    /// 水温 `01 05` は 105.0°C 以上で `.caution`、それ未満は負値・0 を含め `.normal` です。
    ///
    /// 責務: 水温閾値 105.0 の境界値および別サービス除外を確かめます。
    func testCoolantTemperatureThreshold() {
        for value in [-40.0, 0.0, 90.0, 104.9, 104.999] {
            assertEmphasis(pid: 0x05, value: value, expected: .normal)
        }
        for value in [105.0, 105.01, 125.0] {
            assertEmphasis(pid: 0x05, value: value, expected: .caution)
        }
        assertEmphasis(pid: 0x05, service: 0x22, value: 130.0, expected: .normal)
    }

    /// エンジン油温 `01 5C` は 120.0°C 以上で `.caution`、それ未満は `.normal` です。
    ///
    /// 責務: エンジン油温閾値 120.0 の境界値および別サービス除外を確かめます。
    func testEngineOilTemperatureThreshold() {
        for value in [-20.0, 0.0, 100.0, 119.9, 119.999] {
            assertEmphasis(pid: 0x5C, value: value, expected: .normal)
        }
        for value in [120.0, 120.01, 145.0] {
            assertEmphasis(pid: 0x5C, value: value, expected: .caution)
        }
        assertEmphasis(pid: 0x5C, service: 0x22, value: 140.0, expected: .normal)
    }

    /// ZD8 AT 油温（旧 `21 17`・検証済み `22 10D2`・`at_fluid_temperature`）は 120.0°C 以上で `.caution`、それ未満は `.normal` です。
    ///
    /// 責務: 車種専用サービス 0x21 PID 0x17、0x22 PID 0x10D2、および共通指標キー `at_fluid_temperature` の閾値 120.0 を確かめます。
    func testZD8ATFluidTemperatureThreshold() {
        for value in [-10.0, 0.0, 95.0, 119.9, 119.999] {
            assertEmphasis(pid: 0x17, service: 0x21, value: value, expected: .normal)
            assertEmphasis(pid: 0x10D2, service: 0x22, value: value, expected: .normal)
            assertEmphasis(
                pid: 0x9999,
                service: 0x22,
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
                value: value,
                expected: .normal
            )
        }
        for value in [120.0, 120.01, 140.0] {
            assertEmphasis(pid: 0x17, service: 0x21, value: value, expected: .caution)
            assertEmphasis(pid: 0x10D2, service: 0x22, value: value, expected: .caution)
            assertEmphasis(
                pid: 0x9999,
                service: 0x22,
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
                value: value,
                expected: .caution
            )
        }
        assertEmphasis(pid: 0x17, service: 0x01, value: 130.0, expected: .normal)
        assertEmphasis(pid: 0x10D2, service: 0x01, value: 130.0, expected: .normal)
    }

    /// 制御モジュール電圧 `01 42` は 11.8V 未満または 15.0V 超過で `.caution`、両端を含む範囲内は `.normal` です。
    ///
    /// 責務: 低電圧・過電圧双方の境界値（0V・負値・11.79・11.8・15.0・15.01）を確かめます。
    func testControlModuleVoltageThresholds() {
        for value in [-1.0, 0.0, 11.0, 11.79, 11.799, 15.001, 15.1, 18.0] {
            assertEmphasis(pid: 0x42, value: value, expected: .caution)
        }
        for value in [11.8, 12.6, 14.2, 15.0] {
            assertEmphasis(pid: 0x42, value: value, expected: .normal)
        }
        assertEmphasis(pid: 0x42, service: 0x22, value: 10.0, expected: .normal)
        assertEmphasis(pid: 0x42, service: 0x22, value: 16.5, expected: .normal)
    }

    /// エンジン回転数 `01 0C` は 6,500 rpm 以上で `.caution`、それ未満は `.normal` です。
    ///
    /// 責務: 回転数閾値 6,500.0 の境界値および別サービス除外を確かめます。
    func testEngineRPMThreshold() {
        for value in [-100.0, 0.0, 800.0, 6_499.9, 6_499.99] {
            assertEmphasis(pid: 0x0C, value: value, expected: .normal)
        }
        for value in [6_500.0, 6_500.01, 7_600.0] {
            assertEmphasis(pid: 0x0C, value: value, expected: .caution)
        }
        assertEmphasis(pid: 0x0C, service: 0x22, value: 7_500.0, expected: .normal)
    }

    /// 閾値対象外の標準 PID（車速・スロットル開度・吸気温など）は値によらず `.normal` です。
    ///
    /// 責務: 対象外 PID で極端な正値・0・負値でも誤強調しないことを確かめます。
    func testUnmonitoredPIDsAreAlwaysNormal() {
        let unmonitoredPIDs: [UInt16] = [0x0D, 0x11, 0x0F, 0x10, 0x04]
        for pid in unmonitoredPIDs {
            for value in [-100.0, 0.0, 250.0, 10_000.0] {
                assertEmphasis(pid: pid, value: value, expected: .normal)
            }
        }
    }

    /// NaN や無限大などの非有限値は対象 PID であっても `.normal` として誤警報を防ぎます。
    ///
    /// 責務: `isFinite == false` のガードが全監視対象 PID で機能することを確かめます。
    func testNonFiniteValuesAreNeverCaution() {
        let monitoredTargets: [(UInt8, UInt16)] = [
            (0x01, 0x05),
            (0x01, 0x5C),
            (0x21, 0x17),
            (0x22, 0x10D2),
            (0x01, 0x42),
            (0x01, 0x0C)
        ]
        for (service, pid) in monitoredTargets {
            for value in [Double.nan, .signalingNaN, .infinity, -.infinity] {
                assertEmphasis(pid: pid, service: service, value: value, expected: .normal)
            }
        }
        for value in [Double.nan, .infinity] {
            assertEmphasis(
                pid: 0x9999,
                service: 0x22,
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
                value: value,
                expected: .normal
            )
        }
    }
}
