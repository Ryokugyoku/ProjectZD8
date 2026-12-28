import XCTest
@testable import ZD8Domain

/// PID更新方針の各プリセット（`.fast`/`.balanced`/`.comprehensive`）・4周回サイクル・ECUヘッダー順整列・境界条件を検証します。
@MainActor
final class OBDPIDPollingPolicyTests: XCTestCase {
    // MARK: - 既定プリセットと共通境界（tick == 0 / 高優先不在）

    /// 引数なし初期化の既定プリセットが `.balanced` であり、明示指定も保持されることを検証します。
    ///
    /// 責務: `OBDPIDPollingPolicy()` の既定 `preset` が `.standard`（`.balanced`）であることを確認します。
    func testDefaultInitializerUsesBalancedPreset() {
        XCTAssertEqual(OBDPIDPollingPolicy().preset, .balanced)
        XCTAssertEqual(OBDPIDPollingPolicy(preset: .fast).preset, .fast)
        XCTAssertEqual(OBDPIDPollingPolicy(preset: .balanced).preset, .balanced)
        XCTAssertEqual(OBDPIDPollingPolicy(preset: .comprehensive).preset, .comprehensive)
    }

    /// `tick == 0` では全プリセットで全ティアの全定義を各ティア内のECUヘッダー順で返します。
    ///
    /// 責務: 未確定初回探索時にプリセットによらず `.high` / `.normal` / `.low` の全件が間引きなしで選ばれることを確認します。
    func testTickZeroReturnsAllDefinitionsOrderedByTierAndHeader() {
        let low = definition(service: 0x22, pid: 0x10D2, header: 0x7A3, pollingTier: .low)
        let normal = definition(pid: 0x05, pollingTier: .normal)
        let high = definition(pid: 0x0C, pollingTier: .high)

        for preset in OBDPollingPreset.allCases {
            let selected = OBDPIDPollingPolicy(preset: preset).definitionsToPoll(from: [low, normal, high], tick: 0)
            XCTAssertEqual(selected.map(\.request), [high.request, normal.request, low.request], "preset \(preset)")
        }
    }

    /// `.high` が1件も無い定義集合ではプリセットや `tick` によらず毎周回全件が返されます。
    ///
    /// 責務: 高優先不在時にどのプリセットでも間引きが行われず全件返却となることを確認します。
    func testWithoutHighPriorityAllDefinitionsAreSelectedEveryTick() {
        let normal = definition(pid: 0x05, pollingTier: .normal)
        let low = definition(service: 0x22, pid: 0x10D2, header: 0x7A3, pollingTier: .low)
        let others = [low, normal]

        for preset in OBDPollingPreset.allCases {
            let policy = OBDPIDPollingPolicy(preset: preset)
            for tick in [UInt(0), 1, 2, 3, 4, 8] {
                let selected = policy.definitionsToPoll(from: others, tick: tick)
                XCTAssertEqual(selected.map(\.request), [normal.request, low.request], "\(preset) tick \(tick)")
            }
        }
    }

    // MARK: - .balanced / .fast 1スロット間引きモード

    /// `.balanced`（既定）は2周回に1回だけ非 `.high` を1件照会し、8周回サイクルで `.low` と `.normal` を巡回します。
    ///
    /// 責務: 偶数 `roundIndex` のみ背景1件を追加し、奇数 `roundIndex` は `.high` のみとなること及び8件のラップアラウンドを確認します。
    func testBalancedPresetInterleavesEveryTwoRoundsOverEightRoundCycle() {
        let highs = [definition(pid: 0x0C), definition(pid: 0x0D)]
        let normals = (0x20...0x27).map { definition(pid: UInt16($0), pollingTier: .normal) }
        let lows = [definition(pid: 0x30, pollingTier: .low), definition(pid: 0x31, pollingTier: .low)]
        let all = lows + normals.reversed() + highs.reversed()
        let policy = OBDPIDPollingPolicy()

        let expectedByTick: [(tick: UInt, background: [UInt16])] = [
            (1, [0x30]), (2, []), (3, [0x20]), (4, []),
            (5, [0x21]), (6, []), (7, [0x22]), (8, []),
            (9, [0x31]), (10, []), (11, [0x23]), (12, []),
            (13, [0x24]), (14, []), (15, [0x25]), (16, []),
            (17, [0x30]), (19, [0x26]), (21, [0x27]), (23, [0x20])
        ]

        for entry in expectedByTick {
            let selected = policy.definitionsToPoll(from: all, tick: entry.tick)
            XCTAssertEqual(selected.map(\.pid), [0x0C, 0x0D] + entry.background, "tick \(entry.tick)")
        }
    }

    /// `.fast` は4周回に1回だけ非 `.high` を1件照会し、16周回サイクルで `.low` と `.normal` を巡回します。
    ///
    /// 責務: `roundIndex % 4 == 0` のみ背景1件を追加し、残り3/4周回は `.high` のみとなることを確認します。
    func testFastPresetInterleavesEveryFourRoundsOverSixteenRoundCycle() {
        let high = definition(pid: 0x0C)
        let normals = (0x20...0x23).map { definition(pid: UInt16($0), pollingTier: .normal) }
        let lows = [definition(pid: 0x30, pollingTier: .low), definition(pid: 0x31, pollingTier: .low)]
        let all = [high] + normals + lows
        let policy = OBDPIDPollingPolicy(preset: .fast)

        let expectedByTick: [(tick: UInt, background: [UInt16])] = [
            (1, [0x30]), (2, []), (3, []), (4, []),
            (5, [0x20]), (6, []), (7, []), (8, []),
            (9, [0x21]), (10, []), (11, []), (12, []),
            (13, [0x22]), (14, []), (15, []), (16, []),
            (17, [0x31]), (21, [0x23]), (25, [0x20])
        ]

        for entry in expectedByTick {
            let selected = policy.definitionsToPoll(from: all, tick: entry.tick)
            XCTAssertEqual(selected.map(\.pid), [0x0C] + entry.background, "tick \(entry.tick)")
        }
    }

    /// `.balanced` / `.fast` で `.normal` のみ・`.low` のみの単一ティア時は対象間隔ごとに1件ずつ巡回します。
    ///
    /// 責務: 片方ティアが空のときに1スロット間隔で正しくラップアラウンドし、非実行周回は `.high` のみとなることを確認します。
    func testSingleSlotSingleTierRotatesEveryInterval() {
        let high = definition(pid: 0x0C)
        let normals = [0x50, 0x51].map { definition(pid: UInt16($0), pollingTier: .normal) }
        let lows = [0x40, 0x41].map { definition(pid: UInt16($0), pollingTier: .low) }

        let balanced = OBDPIDPollingPolicy(preset: .balanced)
        XCTAssertEqual(balanced.definitionsToPoll(from: [high] + normals, tick: 1).map(\.pid), [0x0C, 0x50])
        XCTAssertEqual(balanced.definitionsToPoll(from: [high] + normals, tick: 2).map(\.pid), [0x0C])
        XCTAssertEqual(balanced.definitionsToPoll(from: [high] + normals, tick: 3).map(\.pid), [0x0C, 0x51])
        XCTAssertEqual(balanced.definitionsToPoll(from: [high] + normals, tick: 5).map(\.pid), [0x0C, 0x50])

        let fast = OBDPIDPollingPolicy(preset: .fast)
        XCTAssertEqual(fast.definitionsToPoll(from: [high] + lows, tick: 1).map(\.pid), [0x0C, 0x40])
        XCTAssertEqual(fast.definitionsToPoll(from: [high] + lows, tick: 2).map(\.pid), [0x0C])
        XCTAssertEqual(fast.definitionsToPoll(from: [high] + lows, tick: 5).map(\.pid), [0x0C, 0x41])
        XCTAssertEqual(fast.definitionsToPoll(from: [high] + lows, tick: 9).map(\.pid), [0x0C, 0x40])
    }

    /// 1スロットモードで対象ティアが `.high` と全重複した場合に反対ティアから1件補完することを検証します。
    ///
    /// 責務: `phase == 0` での `.low` 全重複→`.normal` 補完、および `phase == 1..3` での `.normal` 全重複→`.low` 補完を確認します。
    func testSingleSlotInterleavedBackfillsOppositeTierOnHighDuplication() {
        let balanced = OBDPIDPollingPolicy(preset: .balanced)
        let fast = OBDPIDPollingPolicy(preset: .fast)

        // phase == 0: .low がすべて .high と重複 -> .normal から補完
        let dupLowHigh = definition(pid: 0x30, pollingTier: .high)
        let dupLow = definition(pid: 0x30, pollingTier: .low)
        let normals = (0x20...0x24).map { definition(pid: UInt16($0), pollingTier: .normal) }
        let lowDupSet = [dupLowHigh, dupLow] + normals
        XCTAssertEqual(balanced.definitionsToPoll(from: lowDupSet, tick: 1).map(\.pid), [0x30, 0x20]) // cycle 0 phase 0
        XCTAssertEqual(balanced.definitionsToPoll(from: lowDupSet, tick: 9).map(\.pid), [0x30, 0x23]) // cycle 1 phase 0 (cycle * 3)
        XCTAssertEqual(fast.definitionsToPoll(from: lowDupSet, tick: 1).map(\.pid), [0x30, 0x20])

        // phase == 1..3: .normal がすべて .high と重複 -> .low から補完
        let dupNormalHigh = definition(pid: 0x20, pollingTier: .high)
        let dupNormal = definition(pid: 0x20, pollingTier: .normal)
        let lows = [0x30, 0x31, 0x32].map { definition(pid: UInt16($0), pollingTier: .low) }
        let normalDupSet = [dupNormalHigh, dupNormal] + lows
        XCTAssertEqual(balanced.definitionsToPoll(from: normalDupSet, tick: 3).map(\.pid), [0x20, 0x31]) // phase 1
        XCTAssertEqual(balanced.definitionsToPoll(from: normalDupSet, tick: 5).map(\.pid), [0x20, 0x32]) // phase 2
        XCTAssertEqual(balanced.definitionsToPoll(from: normalDupSet, tick: 7).map(\.pid), [0x20, 0x30]) // phase 3 wrap
        XCTAssertEqual(fast.definitionsToPoll(from: normalDupSet, tick: 5).map(\.pid), [0x20, 0x31]) // fast phase 1
    }

    // MARK: - .comprehensive 2スロット配分と境界条件

    /// `.comprehensive` 時は `.high` 全件に加えて4周回サイクルで `.normal` 7枠と `.low` 1枠がスキップゼロで巡回します。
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
        let policy = OBDPIDPollingPolicy(preset: .comprehensive)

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

    /// `.comprehensive` で `.normal` が空で `.low` のみが存在する場合、確定後は `.low` を2件ずつローテーションします。
    ///
    /// 責務: 単一非高優先ティア（`.low` のみ）の2スロット巡回および1件のみ時の重複回避を確認します。
    func testLowOnlyRotatesTwoPerRoundAndDoesNotDuplicateSingleItem() {
        let high = definition(pid: 0x0C)
        let lows = [0x40, 0x41, 0x42].map { definition(pid: UInt16($0), pollingTier: .low) }
        let policy = OBDPIDPollingPolicy(preset: .comprehensive)

        XCTAssertEqual(policy.definitionsToPoll(from: [high] + lows, tick: 1).map(\.pid), [0x0C, 0x40, 0x41])
        XCTAssertEqual(policy.definitionsToPoll(from: [high] + lows, tick: 2).map(\.pid), [0x0C, 0x42, 0x40])
        XCTAssertEqual(policy.definitionsToPoll(from: [high] + lows, tick: 3).map(\.pid), [0x0C, 0x41, 0x42])

        let singleLow = [definition(pid: 0x40, pollingTier: .low)]
        XCTAssertEqual(policy.definitionsToPoll(from: [high] + singleLow, tick: 1).map(\.pid), [0x0C, 0x40])
    }

    /// `.comprehensive` で `.normal` のみが存在し `.low` が空の場合、確定後は `.normal` を2件ずつローテーションします。
    ///
    /// 責務: 単一非高優先ティア（`.normal` のみ）の2スロット巡回を確認します。
    func testNormalOnlyRotatesTwoPerRound() {
        let high = definition(pid: 0x0C)
        let normals = [0x50, 0x51, 0x52].map { definition(pid: UInt16($0), pollingTier: .normal) }
        let policy = OBDPIDPollingPolicy(preset: .comprehensive)

        XCTAssertEqual(policy.definitionsToPoll(from: [high] + normals, tick: 1).map(\.pid), [0x0C, 0x50, 0x51])
        XCTAssertEqual(policy.definitionsToPoll(from: [high] + normals, tick: 2).map(\.pid), [0x0C, 0x52, 0x50])
    }

    /// `.normal` と `.low` が共に空の場合は `.high` のみを返し、全定義が空の場合は全プリセットで空配列を返します。
    ///
    /// 責務: 非高優先要素ゼロおよび全定義ゼロの境界で全プリセットが安全に動作することを確認します。
    func testHighOnlyAndEmptyDefinitionsBoundaries() {
        let highs = [definition(pid: 0x0D), definition(pid: 0x0C)]
        for preset in OBDPollingPreset.allCases {
            let policy = OBDPIDPollingPolicy(preset: preset)
            XCTAssertEqual(policy.definitionsToPoll(from: highs, tick: 0).map(\.pid), [0x0C, 0x0D], "\(preset)")
            XCTAssertEqual(policy.definitionsToPoll(from: highs, tick: 1).map(\.pid), [0x0C, 0x0D], "\(preset)")
            XCTAssertTrue(policy.definitionsToPoll(from: [], tick: 0).isEmpty, "\(preset)")
            XCTAssertTrue(policy.definitionsToPoll(from: [], tick: 1).isEmpty, "\(preset)")
        }
    }

    /// `.comprehensive` で `.normal` が1件で `.low` が複数ある場合、重複排除しつつ不足スロットをフェーズ巡回で `.low` から補完します。
    ///
    /// 責務: `normal.count == 1 && low.count >= 1` の全フェーズで同一PID重複がなく2スロットが均等巡回することを確認します。
    func testSingleNormalWithMultipleLowsDeduplicatesAndBackfillsFromLow() {
        let high = definition(pid: 0x0C)
        let normal = definition(pid: 0x20, pollingTier: .normal)
        let lows = [0x30, 0x31, 0x32].map { definition(pid: UInt16($0), pollingTier: .low) }
        let all = [high, normal] + lows
        let policy = OBDPIDPollingPolicy(preset: .comprehensive)

        let expectedByTick: [(tick: UInt, pids: [UInt16])] = [
            (1, [0x0C, 0x20, 0x30]), (2, [0x0C, 0x20, 0x31]),
            (3, [0x0C, 0x20, 0x32]), (4, [0x0C, 0x20, 0x30]),
            (5, [0x0C, 0x20, 0x31]), (6, [0x0C, 0x20, 0x32]),
            (7, [0x0C, 0x20, 0x30]), (8, [0x0C, 0x20, 0x31])
        ]
        for entry in expectedByTick {
            XCTAssertEqual(policy.definitionsToPoll(from: all, tick: entry.tick).map(\.pid), entry.pids, "tick \(entry.tick)")
        }

        let singleEach = [high, normal, lows[0]]
        XCTAssertEqual(policy.definitionsToPoll(from: singleEach, tick: 1).map(\.pid), [0x0C, 0x20, 0x30])
        XCTAssertEqual(policy.definitionsToPoll(from: singleEach, tick: 2).map(\.pid), [0x0C, 0x20, 0x30])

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

    /// `UInt.max` 近辺の `tick` でも全プリセットで整数オーバーフローせず正しいスロット数でラップアラウンドすることを検証します。
    ///
    /// 責務: 剰余演算による `UInt` 境界での安全性と全プリセットでの期待件数・重複排除を確認します。
    func testLargeTickNearUIntMaxDoesNotOverflow() {
        let high = definition(pid: 0x0C)
        let normals = (0x20...0x27).map { definition(pid: UInt16($0), pollingTier: .normal) }
        let lows = [definition(pid: 0x30, pollingTier: .low), definition(pid: 0x31, pollingTier: .low)]
        let all = [high] + normals + lows
        let comprehensive = OBDPIDPollingPolicy(preset: .comprehensive)

        let phase0Selected = comprehensive.definitionsToPoll(from: all, tick: UInt.max - 2)
        XCTAssertEqual(phase0Selected.first?.pid, 0x0C)
        XCTAssertEqual(phase0Selected.dropFirst().map(\.pollingTier), [.normal, .low])

        for tick in [UInt.max - 1, UInt.max] {
            let selected = comprehensive.definitionsToPoll(from: all, tick: tick)
            XCTAssertEqual(selected.dropFirst().map(\.pollingTier), [.normal, .normal], "tick \(tick)")
            XCTAssertEqual(Set(selected.map(\.request)).count, 3, "重複なし tick \(tick)")
        }
        if UInt.bitWidth == 64 {
            XCTAssertEqual(phase0Selected.map(\.pid), [0x0C, 0x21, 0x31])
            XCTAssertEqual(comprehensive.definitionsToPoll(from: all, tick: UInt.max - 1).map(\.pid), [0x0C, 0x22, 0x23])
            XCTAssertEqual(comprehensive.definitionsToPoll(from: all, tick: UInt.max).map(\.pid), [0x0C, 0x24, 0x25])
        }

        let balancedCounts = (UInt.max - 3...UInt.max).map { OBDPIDPollingPolicy(preset: .balanced).definitionsToPoll(from: all, tick: $0).count }
        XCTAssertEqual(balancedCounts.filter { $0 == 2 }.count, 2)
        XCTAssertEqual(balancedCounts.filter { $0 == 1 }.count, 2)

        let fastCounts = (UInt.max - 3...UInt.max).map { OBDPIDPollingPolicy(preset: .fast).definitionsToPoll(from: all, tick: $0).count }
        XCTAssertEqual(fastCounts.filter { $0 == 2 }.count, 1)
        XCTAssertEqual(fastCounts.filter { $0 == 1 }.count, 3)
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
