import XCTest
@testable import ZD8Domain

/// PID更新方針の4周回サイクル・2スロット配分・ECUヘッダー順整列・境界条件を検証します。
@MainActor
final class OBDPIDPollingPolicyTests: XCTestCase {
    // MARK: - tick == 0 と高優先不在

    /// `tick == 0` では全ティアの全定義を各ティア内のECUヘッダー順で返します。
    ///
    /// 責務: 未確定初回探索時に `.high` / `.normal` / `.low` の全件が間引きなしで選ばれることを確認します。
    func testTickZeroReturnsAllDefinitionsOrderedByTierAndHeader() {
        let low = definition(service: 0x22, pid: 0x10D2, header: 0x7A3, pollingTier: .low)
        let normal = definition(pid: 0x05, pollingTier: .normal)
        let high = definition(pid: 0x0C, pollingTier: .high)

        let selected = OBDPIDPollingPolicy().definitionsToPoll(from: [low, normal, high], tick: 0)

        XCTAssertEqual(selected.map(\.request), [high.request, normal.request, low.request])
    }

    /// `.high` が1件も無い定義集合では `tick` によらず毎周回全件が返されます。
    ///
    /// 責務: 高優先不在時に2スロット間引きが行われず全件返却となることを確認します。
    func testWithoutHighPriorityAllDefinitionsAreSelectedEveryTick() {
        let normal = definition(pid: 0x05, pollingTier: .normal)
        let low = definition(service: 0x22, pid: 0x10D2, header: 0x7A3, pollingTier: .low)
        let others = [low, normal]

        for tick in [UInt(0), 1, 2, 3, 4, 8] {
            let selected = OBDPIDPollingPolicy().definitionsToPoll(from: others, tick: tick)
            XCTAssertEqual(selected.map(\.request), [normal.request, low.request], "tick \(tick)")
        }
    }

    // MARK: - 確定後4周回サイクルと2スロット配分

    /// 確定後は `.high` 全件に加えて4周回サイクルで `.normal` 7枠と `.low` 1枠がスキップゼロで巡回します。
    ///
    /// 責務: `cycle*7 + [0,1,3,5]` のオフセット計算で `.normal` 8件・`.low` 2件が重複や漏れなく順送りされることを確認します。
    func testConfirmedFourRoundCycleInterleavesNormalAndLowWithoutSkipping() {
        let highs = [definition(pid: 0x0C), definition(pid: 0x0D)]
        let normals = (0x20...0x27).map { definition(pid: UInt16($0), pollingTier: .normal) }
        let lows = [
            definition(pid: 0x30, pollingTier: .low),
            definition(pid: 0x31, pollingTier: .low)
        ]
        let all = lows + normals.reversed() + highs.reversed()
        let policy = OBDPIDPollingPolicy()

        let expectedBackgroundByTick: [(tick: UInt, pids: [UInt16])] = [
            (1, [0x20, 0x30]), // cycle 0 phase 0: normal 1 + low 1
            (2, [0x21, 0x22]), // cycle 0 phase 1: normal 2
            (3, [0x23, 0x24]), // cycle 0 phase 2: normal 2
            (4, [0x25, 0x26]), // cycle 0 phase 3: normal 2
            (5, [0x27, 0x31]), // cycle 1 phase 0: normal 1 + low 1
            (6, [0x20, 0x21]), // cycle 1 phase 1: wrap around
            (7, [0x22, 0x23]), // cycle 1 phase 2: normal 2
            (8, [0x24, 0x25])  // cycle 1 phase 3: cycle 1 完結
        ]

        for entry in expectedBackgroundByTick {
            let selected = policy.definitionsToPoll(from: all, tick: entry.tick)
            XCTAssertEqual(selected.map(\.pid), [0x0C, 0x0D] + entry.pids, "tick \(entry.tick)")
        }
    }

    /// `.normal` が空で `.low` のみが存在する場合、確定後は `.low` を2件ずつローテーションします。
    ///
    /// 責務: 単一非高優先ティア（`.low` のみ）の2スロット巡回および1件のみ時の重複回避を確認します。
    func testLowOnlyRotatesTwoPerRoundAndDoesNotDuplicateSingleItem() {
        let high = definition(pid: 0x0C)
        let lows = [0x40, 0x41, 0x42].map { definition(pid: UInt16($0), pollingTier: .low) }
        let policy = OBDPIDPollingPolicy()

        XCTAssertEqual(policy.definitionsToPoll(from: [high] + lows, tick: 1).map(\.pid), [0x0C, 0x40, 0x41])
        XCTAssertEqual(policy.definitionsToPoll(from: [high] + lows, tick: 2).map(\.pid), [0x0C, 0x42, 0x40])
        XCTAssertEqual(policy.definitionsToPoll(from: [high] + lows, tick: 3).map(\.pid), [0x0C, 0x41, 0x42])

        let singleLow = [definition(pid: 0x40, pollingTier: .low)]
        XCTAssertEqual(policy.definitionsToPoll(from: [high] + singleLow, tick: 1).map(\.pid), [0x0C, 0x40])
    }

    /// `.normal` のみが存在し `.low` が空の場合、確定後は `.normal` を2件ずつローテーションします。
    ///
    /// 責務: 単一非高優先ティア（`.normal` のみ）の2スロット巡回を確認します。
    func testNormalOnlyRotatesTwoPerRound() {
        let high = definition(pid: 0x0C)
        let normals = [0x50, 0x51, 0x52].map { definition(pid: UInt16($0), pollingTier: .normal) }
        let policy = OBDPIDPollingPolicy()

        XCTAssertEqual(policy.definitionsToPoll(from: [high] + normals, tick: 1).map(\.pid), [0x0C, 0x50, 0x51])
        XCTAssertEqual(policy.definitionsToPoll(from: [high] + normals, tick: 2).map(\.pid), [0x0C, 0x52, 0x50])
    }

    /// `.normal` と `.low` が共に空の場合は `.high` のみを返し、全定義が空の場合は空配列を返します。
    ///
    /// 責務: 非高優先要素ゼロおよび全定義ゼロの境界で安全に動作することを確認します。
    func testHighOnlyAndEmptyDefinitionsBoundaries() {
        let policy = OBDPIDPollingPolicy()
        let highs = [definition(pid: 0x0D), definition(pid: 0x0C)]

        XCTAssertEqual(policy.definitionsToPoll(from: highs, tick: 0).map(\.pid), [0x0C, 0x0D])
        XCTAssertEqual(policy.definitionsToPoll(from: highs, tick: 1).map(\.pid), [0x0C, 0x0D])
        XCTAssertTrue(policy.definitionsToPoll(from: [], tick: 0).isEmpty)
        XCTAssertTrue(policy.definitionsToPoll(from: [], tick: 1).isEmpty)
    }

    /// `.normal` が1件で `.low` が複数ある場合、重複排除しつつ不足スロットをフェーズ巡回で `.low` から補完します。
    ///
    /// 責務: `normal.count == 1 && low.count >= 1` の全フェーズで同一PID重複がなく2スロットが均等巡回することを確認します。
    func testSingleNormalWithMultipleLowsDeduplicatesAndBackfillsFromLow() {
        let high = definition(pid: 0x0C)
        let normal = definition(pid: 0x20, pollingTier: .normal)
        let lows = [0x30, 0x31, 0x32].map { definition(pid: UInt16($0), pollingTier: .low) }
        let all = [high, normal] + lows
        let policy = OBDPIDPollingPolicy()

        let expectedByTick: [(tick: UInt, pids: [UInt16])] = [
            (1, [0x0C, 0x20, 0x30]), // cycle 0 phase 0
            (2, [0x0C, 0x20, 0x31]), // cycle 0 phase 1 (補完 +1)
            (3, [0x0C, 0x20, 0x32]), // cycle 0 phase 2 (補完 +2)
            (4, [0x0C, 0x20, 0x30]), // cycle 0 phase 3 (補完 +3 wrap)
            (5, [0x0C, 0x20, 0x31]), // cycle 1 phase 0
            (6, [0x0C, 0x20, 0x32]), // cycle 1 phase 1 (補完 +1)
            (7, [0x0C, 0x20, 0x30]), // cycle 1 phase 2 (補完 +2)
            (8, [0x0C, 0x20, 0x31])  // cycle 1 phase 3 (補完 +3 wrap)
        ]
        for entry in expectedByTick {
            XCTAssertEqual(policy.definitionsToPoll(from: all, tick: entry.tick).map(\.pid), entry.pids, "tick \(entry.tick)")
        }

        // 1件ずつの場合も重複追加されず [high, normal, low] のみ返却
        let singleEach = [high, normal, lows[0]]
        XCTAssertEqual(policy.definitionsToPoll(from: singleEach, tick: 1).map(\.pid), [0x0C, 0x20, 0x30])
        XCTAssertEqual(policy.definitionsToPoll(from: singleEach, tick: 2).map(\.pid), [0x0C, 0x20, 0x30])

        // high と同一 request の normal が入力にあっても重複排除して low で補完（非標準PIDで .normal 判定させる）
        let customHigh = definition(pid: 0x20, pollingTier: .high)
        let duplicateNormal = definition(pid: 0x20, pollingTier: .normal)
        XCTAssertEqual(policy.definitionsToPoll(from: [customHigh, duplicateNormal] + lows, tick: 1).map(\.pid), [0x20, 0x30, 0x31])
        XCTAssertEqual(policy.definitionsToPoll(from: [customHigh, duplicateNormal] + lows, tick: 2).map(\.pid), [0x20, 0x31, 0x32])
        XCTAssertEqual(policy.definitionsToPoll(from: [customHigh, duplicateNormal] + lows, tick: 3).map(\.pid), [0x20, 0x32, 0x30])
    }

    // MARK: - ECUヘッダー順ソートとオーバーフロー境界

    /// 各ティア内が `(header ?? 0, responseHeader ?? 0, service, pid)` 順で連続整列されることを検証します。
    ///
    /// 責務: 同一ECUヘッダーのPIDが連続し、`responseHeader`・`service`・`pid` の辞書順で決定的に並ぶことを確認します。
    func testSortsEachTierByECUHeaderResponseHeaderServiceAndPID() {
        let std1 = definition(service: 0x01, pid: 0x05, header: nil, responseHeader: nil, pollingTier: .normal)
        let ecu7A2Resp7AA = definition(service: 0x22, pid: 0x1002, header: 0x7A2, responseHeader: 0x7AA, pollingTier: .normal)
        let ecu7A2Resp7AB = definition(service: 0x22, pid: 0x1001, header: 0x7A2, responseHeader: 0x7AB, pollingTier: .normal)
        let ecu7A2Service21 = definition(service: 0x21, pid: 0x0100, header: 0x7A2, responseHeader: 0x7AA, pollingTier: .normal)
        let ecu7E0 = definition(service: 0x22, pid: 0x0010, header: 0x7E0, responseHeader: 0x7E8, pollingTier: .normal)

        let shuffled = [ecu7E0, ecu7A2Resp7AB, ecu7A2Resp7AA, std1, ecu7A2Service21]
        let ordered = OBDPIDPollingPolicy().definitionsToPoll(from: shuffled, tick: 0)

        XCTAssertEqual(
            ordered.map(\.request),
            [std1.request, ecu7A2Service21.request, ecu7A2Resp7AA.request, ecu7A2Resp7AB.request, ecu7E0.request]
        )
    }

    /// `UInt.max` 近辺の `tick` でも整数オーバーフローせず正しいスロット数でラップアラウンドすることを検証します。
    ///
    /// 責務: 剰余演算による `UInt` 境界での安全性と期待添字選択を確認します。
    func testLargeTickNearUIntMaxDoesNotOverflow() {
        let high = definition(pid: 0x0C)
        let normals = (0x20...0x27).map { definition(pid: UInt16($0), pollingTier: .normal) }
        let lows = [definition(pid: 0x30, pollingTier: .low), definition(pid: 0x31, pollingTier: .low)]
        let all = [high] + normals + lows
        let policy = OBDPIDPollingPolicy()

        let tickPhase0 = UInt.max - 2 // roundIndex % 4 == 0 (UInt64環境)
        let phase0Selected = policy.definitionsToPoll(from: all, tick: tickPhase0)
        XCTAssertEqual(phase0Selected.first?.pid, 0x0C)
        XCTAssertEqual(phase0Selected.count, 3)
        XCTAssertEqual(phase0Selected.dropFirst().map(\.pollingTier), [.normal, .low])

        for tick in [UInt.max - 1, UInt.max] {
            let selected = policy.definitionsToPoll(from: all, tick: tick)
            XCTAssertEqual(selected.first?.pid, 0x0C)
            XCTAssertEqual(selected.count, 3, "tick \(tick)")
            XCTAssertEqual(selected.dropFirst().map(\.pollingTier), [.normal, .normal], "tick \(tick)")
            XCTAssertEqual(Set(selected.map(\.request)).count, 3, "重複なし tick \(tick)")
        }

        if UInt.bitWidth == 64 {
            XCTAssertEqual(phase0Selected.map(\.pid), [0x0C, 0x21, 0x31])
            XCTAssertEqual(policy.definitionsToPoll(from: all, tick: UInt.max - 1).map(\.pid), [0x0C, 0x22, 0x23])
            XCTAssertEqual(policy.definitionsToPoll(from: all, tick: UInt.max).map(\.pid), [0x0C, 0x24, 0x25])
        }
    }

    // MARK: - 標準高優先判定・実効ティア

    /// 標準高優先4項目判定が標準4PIDのみをtrueとし、他PID・他サービス・拡張ヘッダー付きをfalseにすることを検証します。
    ///
    /// 責務: `isStandardHighPriorityRequest(_:)` が定義DB不在時フォールバックとして標準高頻度4件だけを識別することを確認します。
    func testIsStandardHighPriorityRequestMatchesOnlyFourStandardPIDs() {
        let policy = OBDPIDPollingPolicy()
        for pid: UInt16 in [0x04, 0x0C, 0x0D, 0x11] {
            XCTAssertTrue(policy.isStandardHighPriorityRequest(OBDPIDRequest(service: 0x01, pid: pid)))
            XCTAssertFalse(policy.isStandardHighPriorityRequest(OBDPIDRequest(service: 0x01, pid: pid, header: 0x7E0)))
            XCTAssertFalse(policy.isStandardHighPriorityRequest(OBDPIDRequest(service: 0x22, pid: pid)))
        }
        XCTAssertFalse(policy.isStandardHighPriorityRequest(OBDPIDRequest(service: 0x01, pid: 0x05)))
        XCTAssertFalse(policy.isStandardHighPriorityRequest(OBDPIDRequest(service: 0x01, pid: 0x5C)))
    }

    /// `effectiveTier(for:)` が標準高頻度4件を `.high` に昇格し、それ以外は定義の `pollingTier` を維持することを検証します。
    ///
    /// 責務: DB定義の階層が `.normal`/`.low` でも標準高優先4件は `.high` となり、拡張PID等は自身の階層に従うことを確認します。
    func testEffectiveTierPromotesStandardHighPriorityAndPreservesOtherTiers() {
        let policy = OBDPIDPollingPolicy()
        XCTAssertEqual(policy.effectiveTier(for: definition(pid: 0x0C, pollingTier: .low)), .high)
        XCTAssertEqual(policy.effectiveTier(for: definition(pid: 0x0D, pollingTier: .normal)), .high)
        XCTAssertEqual(policy.effectiveTier(for: definition(pid: 0x05, pollingTier: .normal)), .normal)
        XCTAssertEqual(policy.effectiveTier(for: definition(pid: 0x05, pollingTier: .low)), .low)
        XCTAssertEqual(policy.effectiveTier(for: definition(service: 0x22, pid: 0x1001, header: 0x7E0, pollingTier: .high)), .high)
        XCTAssertEqual(policy.effectiveTier(for: definition(service: 0x22, pid: 0x1002, header: 0x7E0, pollingTier: .normal)), .normal)
    }

    /// 指定PIDの最小テスト定義を生成します。
    ///
    /// 責務: 1件のPID番号・サービス・ヘッダー・階層を優先度検証用定義へ変換します。
    private func definition(
        service: UInt8 = 0x01,
        pid: UInt16,
        header: UInt16? = nil,
        responseHeader: UInt16? = nil,
        pollingTier: OBDPIDPollingTier = .normal
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: service,
            pid: pid,
            header: header,
            responseHeader: responseHeader,
            nameKey: "test",
            requiredByteCount: 1,
            formula: "A",
            unit: "",
            minimumValue: nil,
            maximumValue: nil,
            pollingTier: pollingTier,
            sourceURI: "test://polling",
            revision: 1
        )
    }
}
