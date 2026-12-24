import Foundation
import XCTest
@testable import ZD8Domain

/// `VehicleTelemetryTrendComparisonPolicy` の母数除外・ロバスト尺度・継続判定・非隠蔽スコア・信頼度を検証します。
final class VehicleTelemetryTrendComparisonPolicyTests: XCTestCase {
    private let policy = VehicleTelemetryTrendComparisonPolicy()
    private let obsPolicy = SessionTelemetryObservationPolicy()
    private let vehicleID = VehicleID()
    private let otherVehicleID = VehicleID()
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    private enum Owner {
        case target
        case other
        case none
    }

    /// 車両不一致・未終了・Raw未保持・サンプル0件・環境不一致の除外と `.interrupted` 保持を検証します。
    ///
    /// 責務: 比較母数から不正・未保持セッションを透明に除外計上しつつ、有効サンプルのある中断セッションは保持することを確認します。
    func testFiltersInvalidSessionsAndRetainsValidInterruptedSession() {
        let entries = [
            makeEntry(offsetHours: 0, owner: .none, coolant: 88),
            makeEntry(offsetHours: 1, owner: .other, coolant: 88),
            makeEntry(offsetHours: 2, ended: false, coolant: 88),
            makeEntry(offsetHours: 3, localState: .removed, coolant: 88),
            makeEntry(offsetHours: 4, localState: .empty, coolant: 88),
            makeEntry(offsetHours: 5, coolant: nil),
            makeEntry(offsetHours: 6, isRainy: true, coolant: 88),
            makeEntry(offsetHours: 7, isRainy: false, coolant: 88),
            makeEntry(offsetHours: 8, isRainy: false, coolant: 89),
            makeEntry(offsetHours: 9, isRainy: false, coolant: 90),
            makeEntry(offsetHours: 10, endReason: .connectionLost, isRainy: false, coolant: 95)
        ]

        let result = policy.compare(vehicleID: vehicleID, entries: entries, environmentFilter: .dryAndCalm)

        XCTAssertEqual(result.vehicleID, vehicleID)
        XCTAssertEqual(result.appliedFilter, .dryAndCalm)
        XCTAssertEqual(result.totalInputSessionCount, 11)
        XCTAssertEqual(result.excludedIncompleteSessionCount, 1)
        XCTAssertEqual(result.excludedRemovedRawSessionCount, 2)
        XCTAssertEqual(result.excludedNoValidSampleSessionCount, 1)
        XCTAssertEqual(result.excludedByEnvironmentFilterCount, 1)
        XCTAssertEqual(result.interruptedIncludedSessionCount, 1)
        XCTAssertEqual(result.eligibleSessionCount, 4)
        XCTAssertEqual(result.referenceSessionCount, 3)
        XCTAssertEqual(result.status, .compared)
        XCTAssertEqual(result.sessionPoints.last?.isInterrupted, true)
    }

    /// 参照セッションが0〜2件の場合は `.insufficientData` かつスコア `nil` になることを検証します。
    ///
    /// 責務: 参照数不足で無理に比較を実行せず、低信頼度と `.insufficientData` を返すことを確認します。
    func testInsufficientReferenceSessionsReturnNilScoreAndLowConfidence() {
        let zeroResult = policy.compare(vehicleID: vehicleID, entries: [])
        XCTAssertEqual(zeroResult.status, .insufficientData)
        XCTAssertNil(zeroResult.overallChangeScore)
        XCTAssertEqual(zeroResult.persistence, .insufficientData)
        XCTAssertEqual(zeroResult.dataConfidence, 0)
        XCTAssertTrue(zeroResult.sessionPoints.isEmpty)

        let threeEntries = (0..<3).map { index in
            makeEntry(offsetHours: Double(index), coolant: 88.0 + Double(index))
        }
        let twoRefResult = policy.compare(vehicleID: vehicleID, entries: threeEntries)
        XCTAssertEqual(twoRefResult.eligibleSessionCount, 3)
        XCTAssertEqual(twoRefResult.referenceSessionCount, 2)
        XCTAssertEqual(twoRefResult.status, .insufficientData)
        XCTAssertNil(twoRefResult.overallChangeScore)
        XCTAssertEqual(twoRefResult.persistence, .insufficientData)
        XCTAssertLessThanOrEqual(twoRefResult.dataConfidence, 0.3)
        XCTAssertTrue(twoRefResult.sessionPoints.allSatisfy { $0.overallChangeScore == nil })
    }

    /// 全過去同一値および小 IQR 時の相対尺度フロア適用と、大 IQR 時の IQR 優先を検証します。
    ///
    /// 責務: ばらつき0や極小の参照群でもゼロ除算を起こさず決定論的な乖離度を算出することを確認します。
    func testScaleFloorPreventsDivisionByZeroAndAppliesScaleFloors() {
        let coolantReq = OBDPIDRequest(service: 0x01, pid: 0x05)
        let identicalRefs = [
            makeEntry(offsetHours: 0, coolant: 100.0),
            makeEntry(offsetHours: 1, coolant: 100.0),
            makeEntry(offsetHours: 2, coolant: 100.0),
            makeEntry(offsetHours: 3, coolant: 102.0)
        ]
        let floorResult = policy.compare(vehicleID: vehicleID, entries: identicalRefs)
        let floorMetric = floorResult.systemComparisons
            .first { $0.system == .thermalManagement }?
            .metricComparisons
            .first { $0.request == coolantReq }

        XCTAssertEqual(floorResult.status, .compared)
        XCTAssertEqual(floorMetric?.referenceMedian, 100.0)
        XCTAssertEqual(floorMetric?.referenceIQR, 0.0)
        XCTAssertEqual(floorMetric?.referenceMAD, 0.0)
        XCTAssertEqual(floorMetric?.robustDeviation ?? 0, 2.0, accuracy: 1e-9)

        let smallIQRRefs = [
            makeEntry(offsetHours: 0, coolant: 90.0),
            makeEntry(offsetHours: 1, coolant: 90.0),
            makeEntry(offsetHours: 2, coolant: 90.0),
            makeEntry(offsetHours: 3, coolant: 90.0),
            makeEntry(offsetHours: 4, coolant: 91.0),
            makeEntry(offsetHours: 5, coolant: 92.0),
            makeEntry(offsetHours: 6, coolant: 93.0)
        ]
        let smallIQRResult = policy.compare(vehicleID: vehicleID, entries: smallIQRRefs)
        let smallIQRMetric = smallIQRResult.systemComparisons
            .first { $0.system == .thermalManagement }?
            .metricComparisons
            .first { $0.request == coolantReq }

        XCTAssertEqual(smallIQRMetric?.referenceIQR ?? -1, 0.75, accuracy: 1e-9)
        XCTAssertEqual(smallIQRMetric?.referenceMAD ?? -1, 0.0, accuracy: 1e-9)
        let expectedFloor = 90.0 * 0.01
        XCTAssertEqual(smallIQRMetric?.robustDeviation ?? 0, (93.0 - 90.0) / expectedFloor, accuracy: 1e-9)

        let wideIQRRefs = [
            makeEntry(offsetHours: 0, coolant: 88.0),
            makeEntry(offsetHours: 1, coolant: 89.0),
            makeEntry(offsetHours: 2, coolant: 90.0),
            makeEntry(offsetHours: 3, coolant: 91.0),
            makeEntry(offsetHours: 4, coolant: 92.0),
            makeEntry(offsetHours: 5, coolant: 93.0),
            makeEntry(offsetHours: 6, coolant: 95.5)
        ]
        let wideIQRResult = policy.compare(vehicleID: vehicleID, entries: wideIQRRefs)
        let wideIQRMetric = wideIQRResult.systemComparisons
            .first { $0.system == .thermalManagement }?
            .metricComparisons
            .first { $0.request == coolantReq }

        XCTAssertEqual(wideIQRMetric?.referenceMedian ?? -1, 90.5, accuracy: 1e-9)
        XCTAssertEqual(wideIQRMetric?.referenceIQR ?? -1, 2.5, accuracy: 1e-9)
        XCTAssertEqual(wideIQRMetric?.robustDeviation ?? 0, (95.5 - 90.5) / 2.5, accuracy: 1e-9)
    }

    /// ゼロ付近および小値域の中央値に対して絶対最小フロア `minimumScaleFloor` が適用されることを検証します。
    ///
    /// 責務: 相対フロアより大きい絶対最小フロア `0.1` が下限として採用され、ゼロ除算や過大乖離を防ぐことを確認します。
    func testMinimumScaleFloorAppliesForZeroAndSmallMedianValues() {
        let loadReq = OBDPIDRequest(service: 0x01, pid: 0x04)
        let zeroMedianRefs = [
            makeEntry(offsetHours: 0, coolant: 88.0, engineLoad: 0.0),
            makeEntry(offsetHours: 1, coolant: 88.0, engineLoad: 0.0),
            makeEntry(offsetHours: 2, coolant: 88.0, engineLoad: 0.0),
            makeEntry(offsetHours: 3, coolant: 88.0, engineLoad: 0.5)
        ]
        let zeroResult = policy.compare(vehicleID: vehicleID, entries: zeroMedianRefs)
        let zeroMetric = zeroResult.systemComparisons
            .first { $0.system == .drivetrainLoadThrottle }?
            .metricComparisons
            .first { $0.request == loadReq }
        XCTAssertEqual(zeroMetric?.referenceMedian ?? -1, 0.0, accuracy: 1e-9)
        XCTAssertEqual(zeroMetric?.robustDeviation ?? 0, 0.5 / 0.1, accuracy: 1e-9)

        let smallMedianRefs = [
            makeEntry(offsetHours: 0, coolant: 88.0, engineLoad: 5.0),
            makeEntry(offsetHours: 1, coolant: 88.0, engineLoad: 5.0),
            makeEntry(offsetHours: 2, coolant: 88.0, engineLoad: 5.0),
            makeEntry(offsetHours: 3, coolant: 88.0, engineLoad: 5.4)
        ]
        let smallResult = policy.compare(vehicleID: vehicleID, entries: smallMedianRefs)
        let smallMetric = smallResult.systemComparisons
            .first { $0.system == .drivetrainLoadThrottle }?
            .metricComparisons
            .first { $0.request == loadReq }
        XCTAssertEqual(smallMetric?.referenceMedian ?? 0, 5.0, accuracy: 1e-9)
        XCTAssertEqual(smallMetric?.robustDeviation ?? 0, 0.4 / 0.1, accuracy: 1e-9)
    }

    /// `.rainOrStrongWind` フィルタ指定時に晴天穏やかおよび環境未取得セッションが除外されることを検証します。
    ///
    /// 責務: 雨天・強風条件のみを比較対象として抽出し、それ以外の環境や未取得セッションを除外計上することを確認します。
    func testRainOrStrongWindFilterExcludesDryAndMissingEnvironmentSessions() {
        let entries = [
            makeEntry(offsetHours: 0, isRainy: nil, coolant: 88.0),
            makeEntry(offsetHours: 1, isRainy: false, coolant: 88.0),
            makeEntry(offsetHours: 2, isRainy: true, coolant: 86.0),
            makeEntry(offsetHours: 3, isRainy: true, coolant: 88.0),
            makeEntry(offsetHours: 4, isRainy: true, coolant: 90.0),
            makeEntry(offsetHours: 5, isRainy: true, coolant: 94.0)
        ]
        let result = policy.compare(vehicleID: vehicleID, entries: entries, environmentFilter: .rainOrStrongWind)
        XCTAssertEqual(result.appliedFilter, .rainOrStrongWind)
        XCTAssertEqual(result.excludedByEnvironmentFilterCount, 2)
        XCTAssertEqual(result.eligibleSessionCount, 4)
        XCTAssertEqual(result.referenceSessionCount, 3)
        XCTAssertEqual(result.status, .compared)
    }

    /// 単発乖離（`.singleSession`）と連続2セッション同方向乖離（`.persistent`）および逆方向乖離の区別を検証します。
    ///
    /// 責務: 直近2回連続で同方向かつ閾値超の乖離のみ `.persistent` と判定され、単発や逆方向は `.singleSession` に留まることを確認します。
    func testDistinguishesSingleSessionFromPersistentAndOppositeDeviations() {
        let singleEntries = [
            makeEntry(offsetHours: 0, coolant: 88.0),
            makeEntry(offsetHours: 1, coolant: 90.0),
            makeEntry(offsetHours: 2, coolant: 92.0),
            makeEntry(offsetHours: 3, coolant: 90.0),
            makeEntry(offsetHours: 4, coolant: 98.0)
        ]
        let singleResult = policy.compare(vehicleID: vehicleID, entries: singleEntries)
        XCTAssertEqual(singleResult.status, .compared)
        XCTAssertEqual(singleResult.persistence, .singleSession)
        XCTAssertEqual(singleResult.systemComparisons.first { $0.system == .thermalManagement }?.dominantDirection, .higher)

        let persistentEntries = [
            makeEntry(offsetHours: 0, coolant: 88.0),
            makeEntry(offsetHours: 1, coolant: 90.0),
            makeEntry(offsetHours: 2, coolant: 92.0),
            makeEntry(offsetHours: 3, coolant: 96.0),
            makeEntry(offsetHours: 4, coolant: 98.0)
        ]
        let persistentResult = policy.compare(vehicleID: vehicleID, entries: persistentEntries)
        XCTAssertEqual(persistentResult.persistence, .persistent)

        let oppositeEntries = [
            makeEntry(offsetHours: 0, coolant: 88.0),
            makeEntry(offsetHours: 1, coolant: 90.0),
            makeEntry(offsetHours: 2, coolant: 92.0),
            makeEntry(offsetHours: 3, coolant: 98.0),
            makeEntry(offsetHours: 4, coolant: 82.0)
        ]
        let oppositeResult = policy.compare(vehicleID: vehicleID, entries: oppositeEntries)
        XCTAssertEqual(oppositeResult.persistence, .singleSession)
        XCTAssertEqual(oppositeResult.systemComparisons.first { $0.system == .thermalManagement }?.dominantDirection, .lower)
    }

    /// 1系統のみ大きく乖離した場合の非隠蔽 `overallChangeScore` と、スコア独立の `dataConfidence` を検証します。
    ///
    /// 責務: 5系統中4系統が変化0でも1系統の大乖離が平均で埋没せず、かつ `dataConfidence` が変化量に左右されないことを確認します。
    func testNonDilutingOverallScoreAndIndependentDataConfidence() {
        let calmEntries = [
            makeFullFiveSystemEntry(offsetHours: 0, coolant: 88.0),
            makeFullFiveSystemEntry(offsetHours: 1, coolant: 90.0),
            makeFullFiveSystemEntry(offsetHours: 2, coolant: 92.0),
            makeFullFiveSystemEntry(offsetHours: 3, coolant: 90.0)
        ]
        let spikedEntries = [
            makeFullFiveSystemEntry(offsetHours: 0, coolant: 88.0),
            makeFullFiveSystemEntry(offsetHours: 1, coolant: 90.0),
            makeFullFiveSystemEntry(offsetHours: 2, coolant: 92.0),
            makeFullFiveSystemEntry(offsetHours: 3, coolant: 110.0)
        ]

        let calmResult = policy.compare(vehicleID: vehicleID, entries: calmEntries)
        let spikedResult = policy.compare(vehicleID: vehicleID, entries: spikedEntries)

        XCTAssertEqual(calmResult.overallChangeScore ?? -1, 0.0, accuracy: 1e-9)
        XCTAssertEqual(calmResult.systemComparisons.first?.dominantDirection, .neutral)

        // 5系統中1系統のみ乖離=10.0の場合、算術平均なら 2.0 だが、ピーク0.70 + RMS0.30 により 8.34 以上を保つ
        let expectedPeak = 10.0
        let expectedRMS = sqrt((10.0 * 10.0) / 5.0)
        let expectedScore = 0.70 * expectedPeak + 0.30 * expectedRMS
        XCTAssertEqual(spikedResult.overallChangeScore ?? 0, expectedScore, accuracy: 1e-9)
        XCTAssertGreaterThan(spikedResult.overallChangeScore ?? 0, 8.0)

        // 変化スコアが異なっても参照数・系統数・カバレッジ・中断数が同一なら信頼度は一致する
        XCTAssertEqual(calmResult.dataConfidence, spikedResult.dataConfidence, accuracy: 1e-9)

        // 中断セッションを含むと同条件でも信頼度だけが下がる
        let interruptedSpike = Array(spikedEntries.dropLast()) + [
            makeFullFiveSystemEntry(offsetHours: 3, endReason: .connectionLost, coolant: 110.0)
        ]
        let interruptedResult = policy.compare(vehicleID: vehicleID, entries: interruptedSpike)
        XCTAssertLessThan(interruptedResult.dataConfidence, spikedResult.dataConfidence)
        XCTAssertEqual(interruptedResult.overallChangeScore ?? 0, spikedResult.overallChangeScore ?? 0, accuracy: 1e-9)
    }

    /// 指標別の参照件数不足と時系列 `sessionPoints` の推移を検証します。
    ///
    /// 責務: 一部指標だけ過去件数不足ならその指標のみ `.insufficientData` となり、4件目以降の点にスコアが付くことを確認します。
    func testPartialMetricReferenceCountAndSessionPointsTimeline() {
        let entries = [
            makeEntry(offsetHours: 0, coolant: 88.0),
            makeEntry(offsetHours: 1, coolant: 90.0),
            makeEntry(offsetHours: 2, coolant: 92.0),
            makeEntry(offsetHours: 3, coolant: 94.0, rpm: 2200.0)
        ]
        let result = policy.compare(vehicleID: vehicleID, entries: entries)
        let rpmComparison = result.systemComparisons
            .first { $0.system == .drivetrainLoadThrottle }?
            .metricComparisons
            .first { $0.request == OBDPIDRequest(service: 0x01, pid: 0x0C) }

        XCTAssertEqual(result.status, .compared)
        XCTAssertEqual(rpmComparison?.status, .insufficientData)
        XCTAssertEqual(rpmComparison?.referenceSessionCount, 0)
        XCTAssertEqual(result.sessionPoints.count, 4)
        XCTAssertNil(result.sessionPoints[0].overallChangeScore)
        XCTAssertNil(result.sessionPoints[1].overallChangeScore)
        XCTAssertNil(result.sessionPoints[2].overallChangeScore)
        XCTAssertNotNil(result.sessionPoints[3].overallChangeScore)
    }

    /// テスト用の `VehicleTelemetrySessionEntry` を生成します。
    ///
    /// 責務: 状態・車両・環境・指標値を指定したセッション観察組を簡潔に組み立てます。
    private func makeEntry(
        offsetHours: Double,
        owner: Owner = .target,
        ended: Bool = true,
        endReason: ConnectionSessionEndReason = .userDisconnected,
        localState: ConnectionSessionLocalRawState = .available,
        isRainy: Bool? = nil,
        coolant: Double?,
        rpm: Double? = nil,
        engineLoad: Double? = nil
    ) -> VehicleTelemetrySessionEntry {
        let startedAt = baseDate.addingTimeInterval(offsetHours * 3600)
        let resolvedVehicleID: VehicleID?
        switch owner {
        case .target: resolvedVehicleID = vehicleID
        case .other: resolvedVehicleID = otherVehicleID
        case .none: resolvedVehicleID = nil
        }
        let sessionVehicle = resolvedVehicleID.map {
            ConnectionSessionVehicle(id: $0, name: "SecretName", displayIdentifier: "JF1ZD8SECRET")
        }
        var session = ConnectionSession(accountIdentifier: "acc-1", startedAt: startedAt, vehicle: sessionVehicle)
        if ended {
            session.endedAt = startedAt.addingTimeInterval(600)
            session.endReason = endReason
        }
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: localState == .available ? 10 : 0,
            byteCount: localState == .available ? 100 : 0,
            localState: localState,
            cloudState: .notUploaded,
            manifestDigest: nil,
            macImportReceipt: nil
        )

        let metricSpecs: [(UInt16, Double?)] = [(0x05, coolant), (0x0C, rpm), (0x04, engineLoad)]
        let samples = metricSpecs.enumerated().compactMap { index, spec -> SessionTelemetrySampleInput? in
            guard let value = spec.1 else { return nil }
            return SessionTelemetrySampleInput(
                sequence: Int64(index),
                observedAt: startedAt.addingTimeInterval(10 + Double(index) * 2),
                request: OBDPIDRequest(service: 0x01, pid: spec.0),
                value: value
            )
        }
        let envSummary = isRainy.map {
            SessionTelemetryEnvironmentSummary(averageTemperatureCelsius: 20, hasRain: $0, maxWindSpeedMetersPerSecond: $0 ? 10 : 2)
        }
        let obs = obsPolicy.observe(
            samples: samples,
            sessionID: session.id,
            startedAt: startedAt,
            endedAt: session.endedAt,
            isInterrupted: session.status == .interrupted,
            environmentSummary: envSummary
        )
        return VehicleTelemetrySessionEntry(session: session, observation: obs)
    }

    /// 5系統すべてに有効値を含む比較用セッションエントリを生成します。
    ///
    /// 責務: 5系統すべてが `.compared` になるエントリを組み立て、非隠蔽スコア計算を検証可能にします。
    private func makeFullFiveSystemEntry(
        offsetHours: Double,
        endReason: ConnectionSessionEndReason = .userDisconnected,
        coolant: Double
    ) -> VehicleTelemetrySessionEntry {
        let startedAt = baseDate.addingTimeInterval(offsetHours * 3600)
        var session = ConnectionSession(
            accountIdentifier: "acc-1",
            startedAt: startedAt,
            vehicle: ConnectionSessionVehicle(id: vehicleID, name: "ZD8", displayIdentifier: "ZD8-1")
        )
        session.endedAt = startedAt.addingTimeInterval(600)
        session.endReason = endReason
        session.rawLogSummary.localState = .available

        let requests: [(OBDPIDRequest, Double)] = [
            (OBDPIDRequest(service: 0x01, pid: 0x05), coolant),
            (OBDPIDRequest(service: 0x01, pid: 0x10), 12.0),
            (OBDPIDRequest(service: 0x01, pid: 0x0C), 2000.0),
            (OBDPIDRequest(service: 0x01, pid: 0x42), 14.1),
            (OBDPIDRequest(service: 0x01, pid: 0x1F), 300.0)
        ]
        let samples = requests.enumerated().map { idx, pair in
            SessionTelemetrySampleInput(
                sequence: Int64(idx),
                observedAt: startedAt.addingTimeInterval(Double(idx) * 5),
                request: pair.0,
                value: pair.1
            )
        }
        let obs = obsPolicy.observe(samples: samples, sessionID: session.id, startedAt: startedAt, endedAt: session.endedAt)
        return VehicleTelemetrySessionEntry(session: session, observation: obs)
    }
}
