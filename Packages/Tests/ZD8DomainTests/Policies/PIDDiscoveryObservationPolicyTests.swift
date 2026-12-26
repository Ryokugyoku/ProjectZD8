import XCTest
@testable import ZD8Domain

/// `PIDDiscoveryObservationPolicy` の観測履歴集計・ソート・フィルタ・サンプリング計画検証を検証します。
final class PIDDiscoveryObservationPolicyTests: XCTestCase {
    private let policy = PIDDiscoveryObservationPolicy()
    private let baseNow = Date(timeIntervalSince1970: 1_750_000_000)

    /// ユニーク値数・隣接変化回数・最新生バイト列・選択フラグの集計精度を検証します。
    ///
    /// 責務: 0件・1件・連続同一値・振動変化・長大履歴（リングバッファ想定）が正確に集計されることを確認します。
    func testSummarizesDistinctCountChangeCountAndLatestPayload() {
        XCTAssertTrue(policy.summarize(observations: []).isEmpty)

        let emptyHistory = PIDDiscoveryObservation(
            service: 0x01,
            pid: 0x0C,
            payloadHistory: [],
            lastObservedAt: baseNow
        )
        let singleSample = PIDDiscoveryObservation(
            service: 0x22,
            pid: 0x1029,
            header: 0x7B0,
            responseHeader: 0x7B8,
            payloadHistory: [[0x10, 0x2A]],
            lastObservedAt: baseNow
        )
        let oscillating = PIDDiscoveryObservation(
            service: 0x22,
            pid: 0x1030,
            header: 0x7E0,
            responseHeader: 0x7E8,
            payloadHistory: [[0x01], [0x01], [0x02], [0x02], [0x01], [0x03]],
            lastObservedAt: baseNow
        )
        // リングバッファ（例: 上限128件保持後）の連続変化履歴
        let ringBufferHistory = (0..<128).map { [UInt8($0 % 16)] }
        let ringBufferObs = PIDDiscoveryObservation(
            service: 0x21,
            pid: 0x42,
            header: 0x7E0,
            payloadHistory: ringBufferHistory,
            lastObservedAt: baseNow
        )

        let selected: Set<OBDPIDRequest> = [oscillating.request]
        let candidates = policy.summarize(
            observations: [emptyHistory, singleSample, oscillating, ringBufferObs],
            selectedRequests: selected
        )

        XCTAssertEqual(candidates.count, 4)

        let ringCandidate = candidates[0]
        XCTAssertEqual(ringCandidate.pid, 0x42)
        XCTAssertEqual(ringCandidate.distinctValueCount, 16)
        XCTAssertEqual(ringCandidate.changeCount, 127)
        XCTAssertEqual(ringCandidate.sampleCount, 128)
        XCTAssertEqual(ringCandidate.latestHexPayload, [0x0F])
        XCTAssertEqual(ringCandidate.latestHexString, "0F")
        XCTAssertTrue(ringCandidate.hasChangedValues)
        XCTAssertFalse(ringCandidate.isSelectedForSampling)

        let oscCandidate = candidates[1]
        XCTAssertEqual(oscCandidate.distinctValueCount, 3)
        XCTAssertEqual(oscCandidate.changeCount, 3)
        XCTAssertEqual(oscCandidate.sampleCount, 6)
        XCTAssertEqual(oscCandidate.latestHexPayload, [0x03])
        XCTAssertTrue(oscCandidate.isSelectedForSampling)

        let singleCandidate = candidates[2]
        XCTAssertEqual(singleCandidate.id, "s34-p4137-h1968-rh1976")
        XCTAssertEqual(singleCandidate.request, OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0))
        XCTAssertEqual(singleCandidate.distinctValueCount, 1)
        XCTAssertEqual(singleCandidate.changeCount, 0)
        XCTAssertEqual(singleCandidate.latestHexString, "10 2A")
        XCTAssertFalse(singleCandidate.hasChangedValues)

        let emptyCandidate = candidates[3]
        XCTAssertEqual(emptyCandidate.id, "s1-p12-h-1-rh-1")
        XCTAssertEqual(emptyCandidate.distinctValueCount, 0)
        XCTAssertEqual(emptyCandidate.changeCount, 0)
        XCTAssertEqual(emptyCandidate.latestHexPayload, [])
        XCTAssertEqual(emptyCandidate.latestHexString, "")
    }

    /// 決定論的ソート順と固定値フィルタ（`includeUnchanged`）を検証します。
    ///
    /// 責務: 変化回数降順 → ユニーク数降順 → サンプル数降順 → ECU/PID昇順の順序と、固定値除外の挙動を確認します。
    func testSortsByChangeStatisticsAndFiltersUnchangedCandidates() {
        // changeCount=2, distinct=3 (top)
        let obsA = PIDDiscoveryObservation(
            service: 0x22,
            pid: 0x2000,
            header: 0x7E0,
            payloadHistory: [[0x01], [0x02], [0x03]]
        )
        // changeCount=2, distinct=2, samples=4 (2nd)
        let obsB = PIDDiscoveryObservation(
            service: 0x22,
            pid: 0x2001,
            header: 0x7E0,
            payloadHistory: [[0x01], [0x02], [0x02], [0x01]]
        )
        // changeCount=2, distinct=2, samples=3, header=0x7B0 (3rd)
        let obsC = PIDDiscoveryObservation(
            service: 0x22,
            pid: 0x2002,
            header: 0x7B0,
            payloadHistory: [[0x01], [0x02], [0x01]]
        )
        // changeCount=2, distinct=2, samples=3, header=0x7E0 (4th - header 昇順)
        let obsD = PIDDiscoveryObservation(
            service: 0x22,
            pid: 0x1000,
            header: 0x7E0,
            payloadHistory: [[0x01], [0x02], [0x01]]
        )
        // 固定値 (distinct=1, changeCount=0)
        let obsStatic = PIDDiscoveryObservation(
            service: 0x01,
            pid: 0x0D,
            payloadHistory: [[0x00], [0x00], [0x00]]
        )

        let all = policy.summarizeAndFilter(
            observations: [obsD, obsStatic, obsB, obsC, obsA],
            includeUnchanged: true
        )
        XCTAssertEqual(all.map(\.pid), [0x2000, 0x2001, 0x2002, 0x1000, 0x0D])

        let changedOnly = policy.summarizeAndFilter(
            observations: [obsD, obsStatic, obsB, obsC, obsA],
            includeUnchanged: false
        )
        XCTAssertEqual(changedOnly.map(\.pid), [0x2000, 0x2001, 0x2002, 0x1000])
        XCTAssertTrue(changedOnly.allSatisfy(\.hasChangedValues))
    }

    /// 同時選択上限 16/17 境界、空選択、重複排除、ECU 順序整列を検証します。
    ///
    /// 責務: 16件の検証済みターゲットが昇順計画になり、0件・17件・重複ターゲットがエラーになることを確認します。
    func testSamplingPlanSelectionLimitsAndOrdering() throws {
        XCTAssertThrowsError(try policy.buildSamplingPlan(from: [])) {
            XCTAssertEqual($0 as? PIDDiscoverySamplingPlanError, .emptySelection)
        }

        // 16件（0x01 x 1 + 0x22 x 15）を逆順で渡し、16件ちょうどで成功・整列を検証
        var sixteenTargets: [PIDDiscoverySamplingTarget] = []
        for idx in (0..<15).reversed() {
            let header: UInt16 = idx.isMultiple(of: 2) ? 0x7E0 : 0x7B0
            let responseHeader: UInt16 = idx.isMultiple(of: 2) ? 0x7E8 : 0x7B8
            sixteenTargets.append(
                PIDDiscoverySamplingTarget(
                    service: 0x22,
                    pid: UInt16(0x1000 + idx),
                    header: header,
                    responseHeader: responseHeader
                )
            )
        }
        sixteenTargets.append(PIDDiscoverySamplingTarget(service: 0x01, pid: 0x0C))

        let plan = try policy.buildSamplingPlan(from: sixteenTargets)
        XCTAssertEqual(plan.targets.count, 16)
        XCTAssertTrue(plan.targets.first?.isStandardFunctionalRequest == true)
        XCTAssertEqual(plan.targets[1].header, 0x7B0)
        XCTAssertEqual(plan.targets.last?.header, 0x7E0)

        // 17件で上限超過エラー
        var seventeenTargets = sixteenTargets
        seventeenTargets.append(
            PIDDiscoverySamplingTarget(service: 0x22, pid: 0x2000, header: 0x7E0)
        )
        XCTAssertThrowsError(try policy.buildSamplingPlan(from: seventeenTargets)) {
            XCTAssertEqual(
                $0 as? PIDDiscoverySamplingPlanError,
                .selectionLimitExceeded(count: 17, maxAllowed: 16)
            )
        }

        // responseHeader が異なっても OBDPIDRequest が同一なら重複エラー
        let dupA = PIDDiscoverySamplingTarget(service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8)
        let dupB = PIDDiscoverySamplingTarget(service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B9)
        XCTAssertThrowsError(try policy.buildSamplingPlan(from: [dupA, dupB])) {
            XCTAssertEqual($0 as? PIDDiscoverySamplingPlanError, .duplicateTarget(dupA.request))
        }
    }

    /// 読取専用サービス制限、PIDバイト幅、11bit CANヘッダー、ヘッダー組合せ整合性を検証します。
    ///
    /// 責務: `buildSamplingPlan` が不正サービス・範囲外PID・範囲外ヘッダー・組合せ違反をすべて拒否することを確認します。
    func testRejectsUnsafeServicesInvalidPIDRangesAndHeaderCombinations() throws {
        // 書込み・制御サービスは拒否
        for service in [UInt8(0x2E), 0x31, 0x2F, 0x14] {
            let target = PIDDiscoverySamplingTarget(service: service, pid: 0x10, header: 0x7E0)
            XCTAssertThrowsError(try policy.buildSamplingPlan(from: [target])) {
                XCTAssertEqual($0 as? PIDDiscoverySamplingPlanError, .unsupportedService(service))
            }
        }

        // 0x01 / 0x21 の 1バイト超過拒否
        let bad01PID = PIDDiscoverySamplingTarget(service: 0x01, pid: 0x100)
        XCTAssertThrowsError(try policy.buildSamplingPlan(from: [bad01PID])) {
            XCTAssertEqual($0 as? PIDDiscoverySamplingPlanError, .invalidPIDRange(service: 0x01, pid: 0x100))
        }

        let bad21PID = PIDDiscoverySamplingTarget(service: 0x21, pid: 0x100, header: 0x7E0)
        XCTAssertThrowsError(try policy.buildSamplingPlan(from: [bad21PID])) {
            XCTAssertEqual($0 as? PIDDiscoverySamplingPlanError, .invalidPIDRange(service: 0x21, pid: 0x100))
        }

        // 11bit ヘッダー上限 0x7FF 境界と 0x800 拒否
        let boundaryHeader = PIDDiscoverySamplingTarget(
            service: 0x21,
            pid: 0xFF,
            header: 0x7FF,
            responseHeader: 0x7FF
        )
        let boundaryPlan = try policy.buildSamplingPlan(from: [boundaryHeader])
        XCTAssertEqual(boundaryPlan.targets.count, 1)
        XCTAssertFalse(boundaryHeader.isStandardFunctionalRequest)

        let overHeader = PIDDiscoverySamplingTarget(service: 0x22, pid: 0xFFFF, header: 0x800)
        XCTAssertThrowsError(try policy.buildSamplingPlan(from: [overHeader])) {
            XCTAssertEqual($0 as? PIDDiscoverySamplingPlanError, .invalidHeader(0x800))
        }

        let overResponseHeader = PIDDiscoverySamplingTarget(
            service: 0x22,
            pid: 0xFFFF,
            header: 0x7E0,
            responseHeader: 0x800
        )
        XCTAssertThrowsError(try policy.buildSamplingPlan(from: [overResponseHeader])) {
            XCTAssertEqual($0 as? PIDDiscoverySamplingPlanError, .invalidResponseHeader(0x800))
        }

        // Service × ヘッダー組合せ不正
        let standardWithHeader = PIDDiscoverySamplingTarget(service: 0x01, pid: 0x0C, header: 0x7E0)
        XCTAssertThrowsError(try policy.buildSamplingPlan(from: [standardWithHeader])) {
            XCTAssertEqual(
                $0 as? PIDDiscoverySamplingPlanError,
                .invalidHeaderCombination(service: 0x01, header: 0x7E0, responseHeader: nil)
            )
        }

        let standardWithResponseHeader = PIDDiscoverySamplingTarget(
            service: 0x01,
            pid: 0x0C,
            header: nil,
            responseHeader: 0x7E8
        )
        XCTAssertThrowsError(try policy.buildSamplingPlan(from: [standardWithResponseHeader])) {
            XCTAssertEqual(
                $0 as? PIDDiscoverySamplingPlanError,
                .invalidHeaderCombination(service: 0x01, header: nil, responseHeader: 0x7E8)
            )
        }

        for service in [UInt8(0x21), 0x22] {
            let missingHeader = PIDDiscoverySamplingTarget(service: service, pid: 0x10)
            XCTAssertThrowsError(try policy.buildSamplingPlan(from: [missingHeader])) {
                XCTAssertEqual(
                    $0 as? PIDDiscoverySamplingPlanError,
                    .invalidHeaderCombination(service: service, header: nil, responseHeader: nil)
                )
            }
        }
    }
}
