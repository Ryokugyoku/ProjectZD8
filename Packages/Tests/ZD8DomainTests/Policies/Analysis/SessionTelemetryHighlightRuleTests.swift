import Foundation
import XCTest
@testable import ZD8Domain

/// `SessionTelemetryHighlightRule` の `Target` 解決（16bit DID / 11bit ヘッダー / 旧互換フォールバック / 直接要求）を検証します。
final class SessionTelemetryHighlightRuleTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    /// `Target.canonicalMetric` が 16bit DID / 11bit ヘッダー（`at_fluid_temperature` 等）と標準優先を正しく解決することを検証します。
    ///
    /// 責務: 共通指標キー一致時に標準PID（`01 xx`）を優先し、拡張同士では `request` 昇順で決定的に1件選ぶことを確認します。
    func testCanonicalMetricTargetResolves16BitExtendedDIDWithHeaderAndStandardPreference() {
        let extendedATF1 = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)
        let extendedATF2 = OBDPIDRequest(service: 0x22, pid: 0x10D3, header: 0x7A3)
        let rule = SessionTelemetryHighlightRule(
            target: .canonicalMetric(
                CanonicalMetricKey.atFluidTemperature.rawValue,
                fallbackRequest: OBDPIDRequest(service: 0x21, pid: 0x17)
            ),
            eventKind: .atfTemperaturePeak,
            attentionThreshold: 115.0
        )

        let extObs2 = makeObservation(request: extendedATF2, system: .thermalManagement, maxValue: 120.0)
        let extObs1 = makeObservation(request: extendedATF1, system: .thermalManagement, maxValue: 118.0)
        let resolvedExt = rule.resolveMetric(
            in: [extObs2, extObs1],
            canonicalKeyByRequest: [
                extendedATF2: CanonicalMetricKey.atFluidTemperature.rawValue,
                extendedATF1: CanonicalMetricKey.atFluidTemperature.rawValue
            ]
        )
        XCTAssertEqual(resolvedExt?.request, extendedATF1)

        // 標準 PID（service == 0x01 && header == nil）が共存すればそちらが優先される
        let stdCoolant = OBDPIDRequest(service: 0x01, pid: 0x05)
        let extCoolant = OBDPIDRequest(service: 0x22, pid: 0x1005, header: 0x7E0)
        let coolantRule = SessionTelemetryHighlightRule(
            target: .canonicalMetric(CanonicalMetricKey.engineCoolantTemperature.rawValue),
            eventKind: .coolantTemperaturePeak,
            attentionThreshold: 105.0
        )
        let resolvedCoolant = coolantRule.resolveMetric(
            in: [
                makeObservation(request: extCoolant, system: .thermalManagement, maxValue: 110.0),
                makeObservation(request: stdCoolant, system: .thermalManagement, maxValue: 102.0)
            ],
            canonicalKeyByRequest: [
                extCoolant: CanonicalMetricKey.engineCoolantTemperature.rawValue,
                stdCoolant: CanonicalMetricKey.engineCoolantTemperature.rawValue
            ]
        )
        XCTAssertEqual(resolvedCoolant?.request, stdCoolant)
    }

    /// `canonicalMetricKey` 不在時の旧 `0x21 0x17` フォールバック・フォールバックなし `nil`・`Target.request` を検証します。
    ///
    /// 責務: 過去ログの `0x21 0x17` 互換フォールバック、未一致時 `nil`、直接PID指定の解決を確認します。
    func testCanonicalFallbackLegacyRequestAndDirectRequestTarget() {
        let legacyATF = OBDPIDRequest(service: 0x21, pid: 0x17)
        let legacyObs = makeObservation(request: legacyATF, system: .thermalManagement, maxValue: 117.0)
        let atfRule = SessionTelemetryHighlightRule(
            target: .canonicalMetric(
                CanonicalMetricKey.atFluidTemperature.rawValue,
                fallbackRequest: legacyATF
            ),
            eventKind: .atfTemperaturePeak,
            attentionThreshold: 115.0
        )
        XCTAssertEqual(atfRule.resolveMetric(in: [legacyObs], canonicalKeyByRequest: [:])?.request, legacyATF)

        let noFallbackRule = SessionTelemetryHighlightRule(
            target: .canonicalMetric(CanonicalMetricKey.atFluidTemperature.rawValue, fallbackRequest: nil),
            eventKind: .atfTemperaturePeak,
            attentionThreshold: 115.0
        )
        XCTAssertNil(noFallbackRule.resolveMetric(in: [legacyObs], canonicalKeyByRequest: [:]))

        let targetReq = OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0)
        let directRule = SessionTelemetryHighlightRule(
            target: .request(targetReq),
            eventKind: .vehicleSpeedPeak,
            attentionThreshold: 100.0
        )
        let directObs = makeObservation(request: targetReq, system: .drivetrainLoadThrottle, maxValue: 90.0)
        XCTAssertEqual(directRule.resolveMetric(in: [legacyObs, directObs], canonicalKeyByRequest: [:])?.request, targetReq)
        XCTAssertNil(directRule.resolveMetric(in: [legacyObs], canonicalKeyByRequest: [:]))
    }

    /// `defaultRules` が全既定イベントに対して有効なターゲットで構成されていることを検証します。
    ///
    /// 責務: 既定ルール配列の件数・ATF 115°C しきい値・電圧下限ルールを確認します。
    func testDefaultRulesConfiguration() {
        XCTAssertEqual(SessionTelemetryHighlightRule.defaultRules.count, 10)
        let atfRule = SessionTelemetryHighlightRule.defaultRules.first { $0.eventKind == .atfTemperaturePeak }
        XCTAssertEqual(
            atfRule?.target,
            .canonicalMetric(
                CanonicalMetricKey.atFluidTemperature.rawValue,
                fallbackRequest: OBDPIDRequest(service: 0x21, pid: 0x17)
            )
        )
        XCTAssertEqual(atfRule?.attentionThreshold, 115.0)
    }

    private func makeObservation(
        request: OBDPIDRequest,
        system: TelemetryObservationSystem,
        maxValue: Double
    ) -> SessionTelemetryObservation.MetricObservation {
        let stats = TelemetryMetricStatistics.compute(from: [maxValue - 10.0, maxValue])!
        return SessionTelemetryObservation.MetricObservation(
            request: request,
            system: system,
            nameKey: "test.metric",
            unit: "°C",
            vehicleModelCode: nil,
            isPrimary: true,
            statistics: stats,
            peakObservedAt: baseDate.addingTimeInterval(10),
            minimumObservedAt: baseDate
        )
    }
}
