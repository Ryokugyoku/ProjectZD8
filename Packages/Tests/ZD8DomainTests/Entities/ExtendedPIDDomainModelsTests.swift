import XCTest
@testable import ZD8Domain

/// 拡張PID対応のDomain型・3段階ポーリング・型式正規化・Codable後方互換を検証します。
final class ExtendedPIDDomainModelsTests: XCTestCase {
    /// `OBDPIDRequest` の16bit DID・ヘッダー・`formattedCode`・`Codable` 往復を検証します。
    ///
    /// 責務: 標準・旧拡張・UDS 0x22 の各表現が衝突せずフォーマットされることを確認します。
    func testOBDPIDRequestFormattingAndEquality() throws {
        let std = OBDPIDRequest(service: 0x01, pid: 0x0C)
        let uds = OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0)
        let otherEcu = OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7A2)

        XCTAssertEqual(std.formattedCode, "01 0C")
        XCTAssertEqual(uds.formattedCode, "7B0 / 22 1029")
        XCTAssertNotEqual(uds, otherEcu)

        let decoded = try JSONDecoder().decode(OBDPIDRequest.self, from: JSONEncoder().encode(uds))
        XCTAssertEqual(decoded, uds)
    }

    /// `OBDPIDDefinition.definitionKey` の8列決定的生成と `request` 導出を検証します。
    ///
    /// 責務: 型式空白・大文字小文字を正規化した決定的キーが生成されることを確認します。
    func testOBDPIDDefinitionKeyDeterminism() {
        let def = OBDPIDDefinition(
            service: 0x22,
            pid: 0x10D2,
            header: 0x7A3,
            responseHeader: 0x7AB,
            vehicleModelCode: " zd8 ",
            canonicalMetricKey: "at_fluid_temperature",
            transmissionType: .at,
            modelYearFrom: 2022,
            modelYearTo: 2026,
            vinPrefix: " jf1zd ",
            nameKey: "obd.pid.zd8.atf",
            requiredByteCount: 1,
            formula: "A - 40",
            unit: "°C",
            minimumValue: -40,
            maximumValue: 215,
            pollingTier: .low,
            sourceURI: "projectzd8://test",
            revision: 2
        )

        let expectedKey = ["s34", "p4306", "h1955", "mZD8", "tAT", "yf2022", "yt2026", "vJF1ZD"].joined(separator: "-")
        XCTAssertEqual(def.definitionKey, expectedKey)
        XCTAssertEqual(def.request, OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3))
    }

    /// `ConnectionSession` と `ConnectionSessionRawLogEntry` の旧v2 JSON後方互換とv3往復を検証します。
    ///
    /// 責務: 拡張キー欠落JSONが既定値（`false` / `nil`）で復号され、拡張値ありJSONも往復することを確認します。
    func testConnectionSessionAndRawLogCodableCompatibility() throws {
        var session = ConnectionSession(accountIdentifier: "acc", startedAt: Date(timeIntervalSince1970: 100))
        let falseData = try JSONEncoder().encode(session)
        let falseObject = try XCTUnwrap(JSONSerialization.jsonObject(with: falseData) as? [String: Any])
        XCTAssertNil(falseObject["requiresExtendedPIDFormat"])

        session.requiresExtendedPIDFormat = true
        let trueDecoded = try JSONDecoder().decode(ConnectionSession.self, from: JSONEncoder().encode(session))
        XCTAssertTrue(trueDecoded.requiresExtendedPIDFormat)

        let legacyRawJSON = """
        {
          "sequence": 1,
          "observedAt": 1000,
          "batchElapsedNanoseconds": 500,
          "service": 1,
          "pid": 12,
          "payload": [26, 248]
        }
        """.data(using: .utf8)!
        let decodedLegacyRaw = try JSONDecoder().decode(ConnectionSessionRawLogEntry.self, from: legacyRawJSON)
        XCTAssertEqual(decodedLegacyRaw.pid, 12)
        XCTAssertNil(decodedLegacyRaw.header)
        XCTAssertEqual(decodedLegacyRaw.request, OBDPIDRequest(service: 0x01, pid: 0x0C))

        let extendedRaw = ConnectionSessionRawLogEntry(
            sequence: 2,
            observedAt: Date(timeIntervalSince1970: 100),
            batchElapsedNanoseconds: 600,
            service: 0x22,
            pid: 0x1029,
            header: 0x7B0,
            payload: [0x00, 0x10]
        )
        let decodedExtendedRaw = try JSONDecoder().decode(
            ConnectionSessionRawLogEntry.self,
            from: JSONEncoder().encode(extendedRaw)
        )
        XCTAssertEqual(decodedExtendedRaw, extendedRaw)
    }

    /// `OBDPIDPollingPolicy` の3段階（`.high` / `.normal` / `.low`）間引き周期を検証します。
    ///
    /// 責務: `.comprehensive` での2スロット配分と既定 `.balanced` での2周回に1回の1スロット配分が仕様どおり選択されることを確認します。
    func testThreeTierPollingPolicy() {
        let high = makePollingDef(pid: 0x1029, tier: .high)
        let normal1 = makePollingDef(pid: 0x1298, tier: .normal)
        let normal2 = makePollingDef(pid: 0x1299, tier: .normal)
        let low = makePollingDef(pid: 0x10D2, tier: .low)
        let comprehensive = OBDPIDPollingPolicy(preset: .comprehensive)
        let balanced = OBDPIDPollingPolicy()
        let all = [high, normal1, normal2, low]

        XCTAssertEqual(comprehensive.definitionsToPoll(from: all, tick: 0).map(\.pid), [0x1029, 0x1298, 0x1299, 0x10D2])
        XCTAssertEqual(comprehensive.definitionsToPoll(from: all, tick: 1).map(\.pid), [0x1029, 0x1298, 0x10D2])
        XCTAssertEqual(comprehensive.definitionsToPoll(from: all, tick: 2).map(\.pid), [0x1029, 0x1299, 0x1298])

        XCTAssertEqual(balanced.preset, .balanced)
        XCTAssertEqual(balanced.definitionsToPoll(from: all, tick: 0).map(\.pid), [0x1029, 0x1298, 0x1299, 0x10D2])
        XCTAssertEqual(balanced.definitionsToPoll(from: all, tick: 1).map(\.pid), [0x1029, 0x10D2])
        XCTAssertEqual(balanced.definitionsToPoll(from: all, tick: 2).map(\.pid), [0x1029])
        XCTAssertEqual(balanced.definitionsToPoll(from: all, tick: 3).map(\.pid), [0x1029, 0x1298])
    }

    /// `VehicleConnectionMatchingPolicy.normalizedModelCode` と `PublicPIDMasterSyncState` / NRC を検証します。
    ///
    /// 責務: 型式コード正規化、24h TTL、NRC永続非対応判定、カテゴリ割当が仕様通り動作することを確認します。
    func testModelCodeNormalizationSyncTTLNegativeResponseAndCategory() {
        let matching = VehicleConnectionMatchingPolicy()
        XCTAssertEqual(matching.normalizedModelCode(" zn8-a \n"), "ZN8-A")
        XCTAssertNil(matching.normalizedModelCode("A"))
        XCTAssertNil(matching.normalizedModelCode("ZD8!"))

        let vehicle = VehicleProfile(vin: "JF1ZN8A0000000001", name: "GR86", modelCode: " zn8 ")
        XCTAssertEqual(matching.vehicleModelCode(vehicle: vehicle), "ZN8")

        let now = Date(timeIntervalSince1970: 100_000)
        let fresh = PublicPIDMasterSyncState(
            vehicleModelCode: "ZD8",
            lastSyncedRevision: 2,
            lastAttemptedAt: now.addingTimeInterval(-3_600)
        )
        XCTAssertFalse(fresh.shouldAutoSync(at: now))
        let stale = PublicPIDMasterSyncState(
            vehicleModelCode: "ZD8",
            lastSyncedRevision: 2,
            lastAttemptedAt: now.addingTimeInterval(-86_400)
        )
        XCTAssertTrue(stale.shouldAutoSync(at: now))

        XCTAssertTrue(OBDPIDNegativeResponseCode(rawByte: 0x11).isPermanentUnsupported)
        XCTAssertTrue(OBDPIDNegativeResponseCode(rawByte: 0x31).isPermanentUnsupported)
        XCTAssertFalse(OBDPIDNegativeResponseCode(rawByte: 0x22).isPermanentUnsupported)
        XCTAssertEqual(OBDPIDCategory.category(for: OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0)), .electrical)
    }

    /// メタデータ統合の `requiresExtendedPIDFormat` 論理和と取得互換ポリシー v2/v3/v4、およびバックオフ境界を検証します。
    ///
    /// 責務: v3 フラグが統合で消えず、取得契約バージョン 2/3/4 が互換で未対応 v5 が `.unknown`、`retryAfterUntil` が尊重されることを確認します。
    func testMetadataReconciliationCompatibilityAndBackoffBoundaries() throws {
        let baseDate = Date(timeIntervalSince1970: 1_000)
        var localV2 = ConnectionSession(accountIdentifier: "acc", startedAt: baseDate)
        var remoteV3 = ConnectionSession(id: localV2.id, accountIdentifier: "acc", startedAt: baseDate)
        remoteV3.requiresExtendedPIDFormat = true
        let merged = ConnectionSessionMetadataReconciliationPolicy.reconcile(existing: localV2, transferred: remoteV3)
        XCTAssertTrue(merged.requiresExtendedPIDFormat)

        localV2.requiresExtendedPIDFormat = true
        remoteV3.requiresExtendedPIDFormat = false
        XCTAssertTrue(ConnectionSessionMetadataReconciliationPolicy.reconcile(existing: localV2, transferred: remoteV3).requiresExtendedPIDFormat)

        let policy = AcquisitionManifestCompatibilityPolicy(
            supportedVersions: SupportedAcquisitionContractVersions(
                manifestVersions: [1],
                schemaContractVersions: [1],
                pollingPolicyVersions: [2, 3, 4],
                modelInputManifestVersions: [1]
            )
        )
        let legacyPolicy = AcquisitionManifestCompatibilityPolicy(
            supportedVersions: SupportedAcquisitionContractVersions(
                manifestVersions: [1],
                schemaContractVersions: [1],
                pollingPolicyVersions: [2, 3],
                modelInputManifestVersions: [1]
            )
        )
        for version in [2, 3, 4] {
            let manifest = try makeManifest(pollingPolicyVersion: version)
            XCTAssertEqual(policy.compatibility(acquired: manifest, candidate: manifest), .exactlyCompatible)
        }
        let v4Manifest = try makeManifest(pollingPolicyVersion: 4)
        XCTAssertEqual(legacyPolicy.compatibility(acquired: v4Manifest, candidate: v4Manifest), .unknown(reasons: [.unknownPollingPolicyVersion]))
        let v5Manifest = try makeManifest(pollingPolicyVersion: 5)
        XCTAssertEqual(policy.compatibility(acquired: v5Manifest, candidate: v5Manifest), .unknown(reasons: [.unknownPollingPolicyVersion]))

        let backedOff = PublicPIDMasterSyncState(
            vehicleModelCode: "ZD8",
            lastSyncedRevision: 1,
            lastAttemptedAt: baseDate,
            retryAfterUntil: baseDate.addingTimeInterval(60)
        )
        XCTAssertFalse(backedOff.canAttempt(at: baseDate.addingTimeInterval(59)))
        XCTAssertTrue(backedOff.canAttempt(at: baseDate.addingTimeInterval(60)))
    }

    /// 指定された `pollingPolicyVersion` で互換性テスト用のマニフェストを生成します。
    ///
    /// 責務: 共通のアプリ・スキーマ・定義スナップショットで指定バージョンのマニフェストを組み立てます。
    private func makeManifest(pollingPolicyVersion: Int) throws -> ConnectionSessionAcquisitionManifest {
        let appVersion = try AcquisitionApplicationVersion(marketingVersion: "1.0", buildVersion: "1")
        let req = OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0)
        let ordered = try OrderedAcquisitionPIDSet(requests: [req])
        let snapshot = try AcquisitionPIDDefinitionSnapshot(
            request: req,
            capabilitySupport: .supported,
            isCollectionEnabled: true,
            definitionRevision: 2,
            requiredByteCount: 2,
            definitionIdentity: AcquisitionPIDDefinitionIdentity(canonicalizationVersion: 1, expression: "s16(A, B)"),
            unit: "deg",
            validityRange: .notDeclared
        )
        return try ConnectionSessionAcquisitionManifest(
            manifestVersion: 1,
            applicationVersion: appVersion,
            schemaContractVersion: 1,
            pollingPolicyVersion: pollingPolicyVersion,
            orderedRequestedPIDs: ordered,
            pidDefinitions: [snapshot],
            acquisitionPlatform: .macOS,
            modelInputManifestVersion: 1
        )
    }

    private func makePollingDef(pid: UInt16, tier: OBDPIDPollingTier) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: 0x22,
            pid: pid,
            header: 0x7A2,
            vehicleModelCode: "ZD8",
            nameKey: "test.\(pid)",
            requiredByteCount: 1,
            formula: "A",
            unit: "u",
            minimumValue: nil,
            maximumValue: nil,
            pollingTier: tier,
            sourceURI: "projectzd8://test",
            revision: 1
        )
    }
}
