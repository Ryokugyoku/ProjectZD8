import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `AnalysisCacheReusePolicy` および `AnalysisSessionCacheCodec` のキャッシュ再利用・無効化・圧縮符号化規約を検証します。
final class AnalysisCacheReusePolicyTests: XCTestCase {
    private struct SubsecondPayload: Codable, Equatable {
        let timestamp: Date
        let urlText: String
        let ratio: Double
    }

    private let baseDate = Date(timeIntervalSince1970: 1_760_000_000.123456)

    /// 3 日自動退避（`.removed`）後の再利用許可・`.empty`/進行中除外・全 12 指紋項目変更時の無効化を検証します。
    ///
    /// 責務: `canReuseWorkspaceCache` が退避後の一致再利用のみ許可し、任意の属性・環境・定義変更で `false` を返すことを確認します。
    func testCanReuseWorkspaceCacheHandlesEvictionEmptyAndAllFingerprintFields() {
        XCTAssertEqual(AnalysisCacheReusePolicy.currentSchemaVersion, 1)

        let baseSession = makeSession(localState: .available)
        let baseEnv = makeEnvironmentSnapshot(sessionID: baseSession.id, sampleCount: 1)
        let cached = AnalysisSessionFingerprint(
            session: baseSession,
            snapshot: baseEnv,
            elevationSampleCount: 2,
            definitionDigest: 0x1111,
            metricPreferencesDigest: 0x2222
        )
        XCTAssertTrue(AnalysisCacheReusePolicy.canReuseWorkspaceCache(cachedFingerprint: cached, currentFingerprint: cached))

        var evictedSession = baseSession
        evictedSession.rawLogSummary.localState = .removed
        let evictedCurrent = AnalysisSessionFingerprint(
            session: evictedSession,
            snapshot: baseEnv,
            elevationSampleCount: 2,
            definitionDigest: 0x1111,
            metricPreferencesDigest: 0x2222
        )
        XCTAssertTrue(AnalysisCacheReusePolicy.canReuseWorkspaceCache(cachedFingerprint: cached, currentFingerprint: evictedCurrent))
        XCTAssertFalse(AnalysisCacheReusePolicy.canReuseWorkspaceCache(cachedFingerprint: evictedCurrent, currentFingerprint: cached))

        var emptySession = baseSession
        emptySession.rawLogSummary.localState = .empty
        let emptyCached = AnalysisSessionFingerprint(
            session: emptySession, snapshot: baseEnv, elevationSampleCount: 2,
            definitionDigest: 0x1111, metricPreferencesDigest: 0x2222
        )
        XCTAssertFalse(AnalysisCacheReusePolicy.canReuseWorkspaceCache(cachedFingerprint: emptyCached, currentFingerprint: evictedCurrent))

        var ongoingEvicted = evictedSession
        ongoingEvicted.endedAt = nil
        ongoingEvicted.endReason = nil
        let ongoingFP = AnalysisSessionFingerprint(
            session: ongoingEvicted, snapshot: baseEnv, elevationSampleCount: 2,
            definitionDigest: 0x1111, metricPreferencesDigest: 0x2222
        )
        XCTAssertFalse(AnalysisCacheReusePolicy.canReuseWorkspaceCache(cachedFingerprint: cached, currentFingerprint: ongoingFP))

        for mutated in mutatedFingerprints(from: evictedSession, baseEnv: baseEnv) {
            XCTAssertFalse(AnalysisCacheReusePolicy.canReuseWorkspaceCache(cachedFingerprint: cached, currentFingerprint: mutated))
        }
    }

    /// 全体解析ハブおよび単一セッション解析の永続キャッシュ保存対象判定を検証します。
    ///
    /// 責務: 進行中（`endedAt == nil`）・未保持（`.empty`）・退避済み（`.removed`）の各保存可否境界を確認します。
    func testCanPersistPredicatesEnforceEndedAndLocalStateConstraints() {
        let availableEnded = makeSession(localState: .available)
        var ongoing = availableEnded
        ongoing.endedAt = nil
        ongoing.endReason = nil
        let removedEnded = makeSession(localState: .removed)
        let emptyEnded = makeSession(localState: .empty)

        XCTAssertTrue(AnalysisCacheReusePolicy.canPersistWorkspaceCache(session: availableEnded))
        XCTAssertFalse(AnalysisCacheReusePolicy.canPersistWorkspaceCache(session: ongoing))
        XCTAssertFalse(AnalysisCacheReusePolicy.canPersistWorkspaceCache(session: removedEnded))
        XCTAssertFalse(AnalysisCacheReusePolicy.canPersistWorkspaceCache(session: emptyEnded))

        XCTAssertFalse(AnalysisCacheReusePolicy.canPersistSingleSessionAnalysis(session: nil))
        XCTAssertFalse(AnalysisCacheReusePolicy.canPersistSingleSessionAnalysis(session: ongoing))
        XCTAssertTrue(AnalysisCacheReusePolicy.canPersistSingleSessionAnalysis(session: availableEnded))
        XCTAssertTrue(AnalysisCacheReusePolicy.canPersistSingleSessionAnalysis(session: removedEnded))
    }

    /// 単一セッションキャッシュキーダイジェストが全依存項目の個別変更で変化し、同一距離 0.0 や NaN/nil 正規化を行うことを検証します。
    ///
    /// 責務: `recordedDistanceKilometers`・各境界 `nil`/空文字・車両属性各項目・環境各項目・定義・採用元変更の個別検知と 64 文字 Hex 形式を確認します。
    func testSingleSessionCacheKeyDigestDetectsAllInputChangesAndNormalizesEdgeNumbers() {
        let baseSession = makeSession(localState: .available)
        let baseContext = AnalysisWorkspaceDefinitionResolver.VehicleContext(
            fallbackModelCode: "ZD8", explicitModelYear: 2023,
            explicitVINPrefix: "JF1ZD8", explicitTransmissionType: .mt
        )
        let baseEnv = makeEnvironmentSnapshot(sessionID: baseSession.id, sampleCount: 1)
        let baseDigest = AnalysisCacheReusePolicy.singleSessionCacheKeyDigest(
            session: baseSession, vehicleContext: baseContext,
            definitionDigest: 100, metricPreferencesDigest: 200, environmentSnapshot: baseEnv
        )
        XCTAssertEqual(baseDigest.count, 64)
        XCTAssertTrue(baseDigest.allSatisfy { $0.isHexDigit && !$0.isUppercase })
        XCTAssertEqual(
            baseDigest,
            AnalysisCacheReusePolicy.singleSessionCacheKeyDigest(
                session: baseSession, vehicleContext: baseContext,
                definitionDigest: 100, metricPreferencesDigest: 200, environmentSnapshot: baseEnv
            )
        )

        let variants = makeDigestVariants(baseSession: baseSession, baseContext: baseContext, baseEnv: baseEnv)
        XCTAssertTrue(variants.allSatisfy { $0 != baseDigest })
        XCTAssertEqual(Set(variants).count, variants.count)

        let zeroDistA = mutateSession(baseSession) {
            $0.startingOdometerKilometers = 100.0
            $0.endingOdometerKilometers = 100.0
        }
        let zeroDistB = mutateSession(baseSession) {
            $0.startingOdometerKilometers = 200.0
            $0.endingOdometerKilometers = 200.0
        }
        XCTAssertEqual(
            digestWith(session: zeroDistA, ctx: baseContext, def: 100, pref: 200, env: baseEnv),
            digestWith(session: zeroDistB, ctx: baseContext, def: 100, pref: 200, env: baseEnv)
        )
        let nanDist = mutateSession(baseSession) {
            $0.startingOdometerKilometers = .nan
            $0.endingOdometerKilometers = 110.0
        }
        let nilDist = mutateSession(baseSession) {
            $0.startingOdometerKilometers = nil
            $0.endingOdometerKilometers = nil
        }
        XCTAssertEqual(
            digestWith(session: nanDist, ctx: baseContext, def: 100, pref: 200, env: baseEnv),
            digestWith(session: nilDist, ctx: baseContext, def: 100, pref: 200, env: baseEnv)
        )
    }

    private func makeDigestVariants(
        baseSession: ConnectionSession,
        baseContext: AnalysisWorkspaceDefinitionResolver.VehicleContext,
        baseEnv: DrivingEnvironmentSnapshot
    ) -> [String] {
        let contextVariants: [AnalysisWorkspaceDefinitionResolver.VehicleContext] = [
            .init(fallbackModelCode: "ZN8", explicitModelYear: 2023, explicitVINPrefix: "JF1ZD8", explicitTransmissionType: .mt),
            .init(fallbackModelCode: nil, explicitModelYear: 2023, explicitVINPrefix: "JF1ZD8", explicitTransmissionType: .mt),
            .init(fallbackModelCode: "ZD8", explicitModelYear: 2024, explicitVINPrefix: "JF1ZD8", explicitTransmissionType: .mt),
            .init(fallbackModelCode: "ZD8", explicitModelYear: nil, explicitVINPrefix: "JF1ZD8", explicitTransmissionType: .mt),
            .init(fallbackModelCode: "ZD8", explicitModelYear: 2023, explicitVINPrefix: "JF1ZN8", explicitTransmissionType: .mt),
            .init(fallbackModelCode: "ZD8", explicitModelYear: 2023, explicitVINPrefix: nil, explicitTransmissionType: .mt),
            .init(fallbackModelCode: "ZD8", explicitModelYear: 2023, explicitVINPrefix: "JF1ZD8", explicitTransmissionType: .at),
            .init(fallbackModelCode: "ZD8", explicitModelYear: 2023, explicitVINPrefix: "JF1ZD8", explicitTransmissionType: nil)
        ]
        let sessionVariants: [ConnectionSession] = [
            makeSession(localState: .available),
            mutateSession(baseSession) { $0.endedAt = baseDate.addingTimeInterval(60.0001) },
            mutateSession(baseSession) { $0.endedAt = nil; $0.endReason = nil },
            mutateSession(baseSession) { $0.endReason = .connectionLost },
            mutateSession(baseSession) { $0.stopReviewDecision = nil },
            mutateSession(baseSession) { $0.vehicleUpdatedAt = nil },
            mutateSession(baseSession) { $0.endingOdometerKilometers = 112.6 },
            mutateSession(baseSession) { $0.rawLogSummary.recordCount = 99 },
            mutateSession(baseSession) { $0.rawLogSummary.manifestDigest = nil },
            mutateSession(baseSession) { $0.rawLogSummary.manifestDigest = "" }
        ]
        let fetchedEnv = makeEnvironmentSnapshot(sessionID: baseSession.id, fetchedOffset: 99, sampleCount: 1)
        let twoSampleEnv = makeEnvironmentSnapshot(sessionID: baseSession.id, sampleCount: 2)
        return sessionVariants.map { digestWith(session: $0, ctx: baseContext, def: 100, pref: 200, env: baseEnv) }
            + contextVariants.map { digestWith(session: baseSession, ctx: $0, def: 100, pref: 200, env: baseEnv) }
            + [
                digestWith(session: baseSession, ctx: baseContext, def: 101, pref: 200, env: baseEnv),
                digestWith(session: baseSession, ctx: baseContext, def: 100, pref: 201, env: baseEnv),
                digestWith(session: baseSession, ctx: baseContext, def: 100, pref: 200, env: nil),
                digestWith(session: baseSession, ctx: baseContext, def: 100, pref: 200, env: fetchedEnv),
                digestWith(session: baseSession, ctx: baseContext, def: 100, pref: 200, env: twoSampleEnv)
            ]
    }

    /// `AnalysisSessionCacheCodec` の `.deferredToDate` サブ秒精度・決定論的JSON・LZFSE圧縮展開・異常系を検証します。
    ///
    /// 責務: サブ秒切り捨てが起きないこと、LZFSE圧縮往復、空/破損データおよび非有限浮動小数点でのエラー送出を確認します。
    func testAnalysisSessionCacheCodecPreservesSubsecondDatesAndValidatesErrors() throws {
        let payload = SubsecondPayload(timestamp: baseDate, urlText: "https://example.com/a/b", ratio: 0.75)
        let jsonData = try AnalysisSessionCacheCodec.encodeJSON(payload)
        let jsonText = try XCTUnwrap(String(data: jsonData, encoding: .utf8))
        XCTAssertTrue(jsonText.contains("https://example.com/a/b"))

        let decodedJSON = try AnalysisSessionCacheCodec.decodeJSON(SubsecondPayload.self, from: jsonData)
        XCTAssertEqual(decodedJSON.timestamp.timeIntervalSince1970, baseDate.timeIntervalSince1970, accuracy: 1e-6)
        XCTAssertEqual(decodedJSON, payload)

        let compressed = try AnalysisSessionCacheCodec.encodeCompressed(payload)
        let decompressed = try AnalysisSessionCacheCodec.decodeCompressed(SubsecondPayload.self, from: compressed)
        XCTAssertEqual(decompressed, payload)

        XCTAssertThrowsError(try AnalysisSessionCacheCodec.decompress(Data())) { error in
            XCTAssertEqual(error as? AnalysisSessionCacheCodec.CodecError, .decompressionFailed)
        }
        XCTAssertThrowsError(try AnalysisSessionCacheCodec.decompress(Data([0xDE, 0xAD, 0xBE, 0xEF]))) { error in
            XCTAssertEqual(error as? AnalysisSessionCacheCodec.CodecError, .decompressionFailed)
        }
        XCTAssertThrowsError(try AnalysisSessionCacheCodec.encodeJSON(SubsecondPayload(timestamp: baseDate, urlText: "x", ratio: .infinity)))
    }

    // MARK: - Helpers

    /// 12 個の指紋項目それぞれを 1 つずつ変更した指紋配列を構築します。
    ///
    /// 責務: `matchesIgnoringRawLocalState` の全 12 条件の網羅検証用入力を生成します。
    private func mutatedFingerprints(
        from evictedSession: ConnectionSession,
        baseEnv: DrivingEnvironmentSnapshot
    ) -> [AnalysisSessionFingerprint] {
        let otherSession = makeSession(localState: .removed)
        let sEnded = mutateSession(evictedSession) { $0.endedAt = baseDate.addingTimeInterval(61) }
        let sReason = mutateSession(evictedSession) { $0.endReason = .connectionLost }
        let sReview = mutateSession(evictedSession) { $0.stopReviewDecision = nil }
        let sVehicleUpd = mutateSession(evictedSession) { $0.vehicleUpdatedAt = baseDate.addingTimeInterval(5) }
        let sDistance = mutateSession(evictedSession) { $0.endingOdometerKilometers = 113.0 }
        let sCount = mutateSession(evictedSession) { $0.rawLogSummary.recordCount = 20 }
        let diffEnv = makeEnvironmentSnapshot(sessionID: evictedSession.id, fetchedOffset: 99, sampleCount: 1)
        let diffEnvCount = makeEnvironmentSnapshot(sessionID: evictedSession.id, fetchedOffset: 0, sampleCount: 2)

        return [
            fp(otherSession, env: baseEnv, elev: 2, def: 0x1111, pref: 0x2222),
            fp(sEnded, env: baseEnv, elev: 2, def: 0x1111, pref: 0x2222),
            fp(sReason, env: baseEnv, elev: 2, def: 0x1111, pref: 0x2222),
            fp(sReview, env: baseEnv, elev: 2, def: 0x1111, pref: 0x2222),
            fp(sVehicleUpd, env: baseEnv, elev: 2, def: 0x1111, pref: 0x2222),
            fp(sDistance, env: baseEnv, elev: 2, def: 0x1111, pref: 0x2222),
            fp(sCount, env: baseEnv, elev: 2, def: 0x1111, pref: 0x2222),
            fp(evictedSession, env: diffEnv, elev: 2, def: 0x1111, pref: 0x2222),
            fp(evictedSession, env: diffEnvCount, elev: 2, def: 0x1111, pref: 0x2222),
            fp(evictedSession, env: baseEnv, elev: 3, def: 0x1111, pref: 0x2222),
            fp(evictedSession, env: baseEnv, elev: 2, def: 0x9999, pref: 0x2222),
            fp(evictedSession, env: baseEnv, elev: 2, def: 0x1111, pref: 0x8888)
        ]
    }

    private func fp(
        _ session: ConnectionSession,
        env: DrivingEnvironmentSnapshot?,
        elev: Int,
        def: UInt64,
        pref: UInt64
    ) -> AnalysisSessionFingerprint {
        AnalysisSessionFingerprint(
            session: session, snapshot: env, elevationSampleCount: elev,
            definitionDigest: def, metricPreferencesDigest: pref
        )
    }

    private func digestWith(
        session: ConnectionSession,
        ctx: AnalysisWorkspaceDefinitionResolver.VehicleContext,
        def: UInt64,
        pref: UInt64,
        env: DrivingEnvironmentSnapshot?
    ) -> String {
        AnalysisCacheReusePolicy.singleSessionCacheKeyDigest(
            session: session, vehicleContext: ctx,
            definitionDigest: def, metricPreferencesDigest: pref, environmentSnapshot: env
        )
    }

    private func mutateSession(_ base: ConnectionSession, _ mutate: (inout ConnectionSession) -> Void) -> ConnectionSession {
        var copy = base
        mutate(&copy)
        return copy
    }

    private func makeSession(localState: ConnectionSessionLocalRawState) -> ConnectionSession {
        var session = ConnectionSession(accountIdentifier: "acc-policy", startedAt: baseDate)
        session.endedAt = baseDate.addingTimeInterval(60)
        session.endReason = .userDisconnected
        session.stopReviewDecision = .userInitiated
        session.vehicleUpdatedAt = baseDate.addingTimeInterval(2)
        session.startingOdometerKilometers = 100.0
        session.endingOdometerKilometers = 112.5
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 10, byteCount: 512, localState: localState,
            cloudState: .uploaded, manifestDigest: "manifest-v1", macImportReceipt: nil
        )
        return session
    }

    private func makeEnvironmentSnapshot(
        sessionID: ConnectionSessionID,
        fetchedOffset: TimeInterval = 0,
        sampleCount: Int
    ) -> DrivingEnvironmentSnapshot {
        let samples = (0..<sampleCount).map { idx in
            DrivingEnvironmentSample(
                sequence: idx,
                coordinate: GeoCoordinate(latitude: 35.6, longitude: 139.7)!,
                observedAt: baseDate.addingTimeInterval(Double(idx)),
                distanceFromStartMeters: Double(idx * 100),
                temperatureCelsius: 20.0,
                humidityRatio: 0.5,
                pressureHectopascals: 1013.0,
                precipitationIntensityMillimetersPerHour: 0.0,
                windSpeedMetersPerSecond: 1.5,
                windDirectionDegrees: 90.0,
                conditionCode: "clear",
                symbolName: "sun.max"
            )
        }
        return DrivingEnvironmentSnapshot(
            sessionID: sessionID,
            accountIdentifier: "acc-policy",
            fetchedAt: baseDate.addingTimeInterval(10 + fetchedOffset),
            samplingStrategy: .everyFiveKilometers,
            totalDistanceMeters: 5_000,
            samples: samples
        )!
    }
}
