import XCTest
@testable import ZD8Domain

/// PID更新方針の高優先周期と全件周期を検証します。
@MainActor
final class OBDPIDPollingPolicyTests: XCTestCase {
    /// 高優先tickでは回転数と車速だけを選びます。
    ///
    /// 責務: 通常tickが高優先PIDだけを読取対象にすることを確認します。
    func testNormalTickSelectsHighPriorityDefinitions() {
        let selected = OBDPIDPollingPolicy().definitionsToPoll(from: definitions, tick: 1)

        XCTAssertEqual(selected.map(\.pid), [0x0C, 0x0D])
    }

    /// 8tickごとに低優先PIDも読み直します。
    ///
    /// 責務: 全件tickが高優先PIDの後へ通常PIDを含めることを確認します。
    func testEighthTickIncludesAllSupportedDefinitions() {
        let selected = OBDPIDPollingPolicy().definitionsToPoll(from: definitions, tick: 8)

        XCTAssertEqual(selected.map(\.pid), [0x0C, 0x0D, 0x05])
    }

    /// 高優先4件は周回番号によらず毎周回選ばれます。
    ///
    /// 責務: 0x04/0x0C/0x0D/0x11が8の倍数でない周回にも含まれ、他のPIDは含まれないことを確認します。
    func testFourHighPriorityPIDsAreSelectedEveryTick() {
        let all = [0x04, 0x05, 0x0C, 0x0D, 0x0F, 0x11].map { definition(pid: $0) }
        for tick in [UInt(1), 7, 9] {
            let selected = OBDPIDPollingPolicy().definitionsToPoll(from: all, tick: tick)
            XCTAssertEqual(Set(selected.map(\.pid)), [0x04, 0x0C, 0x0D, 0x11], "tick \(tick)")
        }
    }

    /// 8の倍数の周回(0を含む)だけ他のPIDも選ばれます。
    ///
    /// 責務: 周回番号0・8・16で全件が選ばれることを確認します。
    func testMultiplesOfEightIncludeAllDefinitions() {
        let all = [0x04, 0x05, 0x0C, 0x0D, 0x0F, 0x11].map { definition(pid: $0) }
        for tick in [UInt(0), 8, 16] {
            let selected = OBDPIDPollingPolicy().definitionsToPoll(from: all, tick: tick)
            XCTAssertEqual(Set(selected.map(\.pid)), [0x04, 0x05, 0x0C, 0x0D, 0x0F, 0x11], "tick \(tick)")
        }
    }

    /// 高優先が1件も無い定義集合では毎周回すべて選ばれます。
    ///
    /// 責務: 高優先なしの集合が8の倍数でない周回にも全件選ばれることを確認します。
    func testWithoutHighPriorityAllDefinitionsAreSelectedEveryTick() {
        let others = [0x05, 0x0F].map { definition(pid: $0) }
        for tick in [UInt(0), 1, 7, 9] {
            let selected = OBDPIDPollingPolicy().definitionsToPoll(from: others, tick: tick)
            XCTAssertEqual(Set(selected.map(\.pid)), [0x05, 0x0F], "tick \(tick)")
        }
    }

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

    /// 優先度検証に使う3件のPID定義です。
    private var definitions: [OBDPIDDefinition] {
        [definition(pid: 0x05), definition(pid: 0x0C), definition(pid: 0x0D)]
    }

    /// 指定PIDの最小テスト定義を生成します。
    ///
    /// 責務: 1件のPID番号・サービス・ヘッダー・階層を優先度検証用定義へ変換します。
    /// - Parameters:
    ///   - service: OBDサービス番号。
    ///   - pid: 生成するPID番号。
    ///   - header: 拡張送信ヘッダー。
    ///   - pollingTier: ポーリング階層。
    /// - Returns: 恒等式を持つテスト定義。
    private func definition(
        service: UInt8 = 0x01,
        pid: UInt16,
        header: UInt16? = nil,
        pollingTier: OBDPIDPollingTier = .normal
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: service,
            pid: pid,
            header: header,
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
