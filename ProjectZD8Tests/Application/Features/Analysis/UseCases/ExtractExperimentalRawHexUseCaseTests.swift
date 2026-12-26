import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ExtractExperimentalRawHexUseCase` の所有権検証・Rawログ抽出・定義照合を検証します。
@MainActor
final class ExtractExperimentalRawHexUseCaseTests: XCTestCase {
    private final class SessionRepoStub: ConnectionSessionRepository {
        var sessionsByAccount: [String: [ConnectionSession]] = [:]
        var errorToThrow: (any Error)?
        private(set) var queriedAccounts: [String] = []

        func save(_ session: ConnectionSession) throws {
            sessionsByAccount[session.accountIdentifier, default: []].append(session)
        }

        func sessions(for accountIdentifier: String) throws -> [ConnectionSession] {
            queriedAccounts.append(accountIdentifier)
            if let errorToThrow { throw errorToThrow }
            return sessionsByAccount[accountIdentifier] ?? []
        }
    }

    private final class RawLogRepoSpy: ConnectionSessionRawLogRepository {
        var entriesBySession: [ConnectionSessionID: [ConnectionSessionRawLogEntry]] = [:]
        var errorToThrow: (any Error)?
        private(set) var requestedSessionIDs: [ConnectionSessionID] = []

        func entries(for sessionID: ConnectionSessionID) throws -> [ConnectionSessionRawLogEntry] {
            requestedSessionIDs.append(sessionID)
            if let errorToThrow { throw errorToThrow }
            return entriesBySession[sessionID] ?? []
        }

        func entries(
            for vehicleID: VehicleID,
            accountIdentifier: String
        ) throws -> [VehicleConnectionSessionRawLogEntry] { [] }
        func markCloudUploaded(sessionID: ConnectionSessionID, manifestDigest: String) throws {}
        func markCloudUploadFailed(sessionID: ConnectionSessionID) throws {}
        func markMacImported(_ receipt: ConnectionSessionMacImportReceipt, sessionID: ConnectionSessionID) throws {}
        func importVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws {}
        func removeLocalEntries(for sessionID: ConnectionSessionID) throws {}
    }

    /// 空アカウント・他アカウント所有セッション・不在セッション時にRawログ読取前で拒否することを検証します。
    ///
    /// 責務: C-6 所有権境界として `unauthorizedOrMissingSession` / `emptyAccountIdentifier` 発生時に `entries(for:)` が一切呼ばれないことを確認します。
    func testRejectsEmptyAccountAndUnauthorizedOrMissingSessionBeforeReadingRawLogs() async throws {
        let sessionRepo = SessionRepoStub()
        let rawRepo = RawLogRepoSpy()
        let otherSessionID = ConnectionSessionID()
        let leakedOtherSession = ConnectionSession(id: otherSessionID, accountIdentifier: "acc-other")
        sessionRepo.sessionsByAccount["acc-other"] = [leakedOtherSession]
        // リポジトリ実装が万一別アカウントのセッションを混在返却した場合でも UseCase 側で拒否する
        sessionRepo.sessionsByAccount["acc-self"] = [leakedOtherSession]
        rawRepo.entriesBySession[otherSessionID] = [
            ConnectionSessionRawLogEntry(
                sequence: 1, observedAt: Date(timeIntervalSince1970: 10),
                batchElapsedNanoseconds: 100, service: 0x22, pid: 0x1029, header: 0x7B0, payload: [0x01]
            )
        ]

        let useCase = try makeUseCase(sessionRepo: sessionRepo, rawRepo: rawRepo).useCase

        for invalidAccount in ["", "   \n "] {
            do {
                _ = try await useCase.extractExperimentalRawHex(
                    sessionID: otherSessionID,
                    accountIdentifier: invalidAccount
                )
                XCTFail("空アカウントは拒否されるべきです")
            } catch let error as PIDDiscoverySessionHexError {
                XCTAssertEqual(error, .emptyAccountIdentifier)
            }
        }

        do {
            _ = try await useCase.extractExperimentalRawHex(
                sessionID: otherSessionID,
                accountIdentifier: "acc-self"
            )
            XCTFail("他アカウント所有セッションは拒否されるべきです")
        } catch let error as PIDDiscoverySessionHexError {
            XCTAssertEqual(error, .unauthorizedOrMissingSession)
        }

        do {
            _ = try await useCase.extractExperimentalRawHex(
                sessionID: ConnectionSessionID(),
                accountIdentifier: "acc-self"
            )
            XCTFail("不在セッションは拒否されるべきです")
        } catch let error as PIDDiscoverySessionHexError {
            XCTAssertEqual(error, .unauthorizedOrMissingSession)
        }

        XCTAssertTrue(rawRepo.requestedSessionIDs.isEmpty)
        XCTAssertEqual(sessionRepo.queriedAccounts, ["acc-self", "acc-self"])
    }

    /// キャンセル済みタスクとリポジトリ読込エラーがそのまま伝播することを検証します。
    ///
    /// 責務: `Task.checkCancellation()` および所有権確認失敗・Raw読取失敗時のエラー伝播を確認します。
    func testPropagatesCancellationAndRepositoryErrors() async throws {
        struct ForcedRepoError: Error, Equatable {}
        let sessionRepo = SessionRepoStub()
        let rawRepo = RawLogRepoSpy()
        let sessionID = ConnectionSessionID()
        sessionRepo.sessionsByAccount["acc-1"] = [ConnectionSession(id: sessionID, accountIdentifier: "acc-1")]
        let useCase = try makeUseCase(sessionRepo: sessionRepo, rawRepo: rawRepo).useCase

        let cancelledCall = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            return try await useCase.extractExperimentalRawHex(
                sessionID: sessionID,
                accountIdentifier: "acc-1"
            )
        }
        do {
            _ = try await cancelledCall.value
            XCTFail("取消済みタスクは CancellationError を投げるべきです")
        } catch is CancellationError {}
        XCTAssertTrue(rawRepo.requestedSessionIDs.isEmpty)

        sessionRepo.errorToThrow = ForcedRepoError()
        do {
            _ = try await useCase.extractExperimentalRawHex(sessionID: sessionID, accountIdentifier: "acc-1")
            XCTFail("セッションリポジトリ失敗は伝播するべきです")
        } catch is ForcedRepoError {}

        sessionRepo.errorToThrow = nil
        rawRepo.errorToThrow = ForcedRepoError()
        do {
            _ = try await useCase.extractExperimentalRawHex(sessionID: sessionID, accountIdentifier: "acc-1")
            XCTFail("Rawログリポジトリ失敗は伝播するべきです")
        } catch is ForcedRepoError {}
    }

    /// Rawログが空のセッションでは空配列を返し、正常時のトリム済みアカウントで照会することを検証します。
    ///
    /// 責務: 空ログ境界で空配列を返し、`entries(for:)` が所有権検証後に1回だけ呼ばれることを確認します。
    func testReturnsEmptyArrayWhenRawLogsAreEmpty() async throws {
        let sessionRepo = SessionRepoStub()
        let rawRepo = RawLogRepoSpy()
        let sessionID = ConnectionSessionID()
        sessionRepo.sessionsByAccount["acc-1"] = [ConnectionSession(id: sessionID, accountIdentifier: "acc-1")]
        let useCase = try makeUseCase(sessionRepo: sessionRepo, rawRepo: rawRepo).useCase

        let result = try await useCase.extractExperimentalRawHex(
            sessionID: sessionID,
            accountIdentifier: "  acc-1  "
        )
        XCTAssertTrue(result.isEmpty)
        XCTAssertEqual(rawRepo.requestedSessionIDs, [sessionID])
    }

    /// `.verified` 除外、廃止定義の未定義扱い、`.experimental` と `missingDefinition` の区別、変化統計・整列を検証します。
    ///
    /// 責務: sequence 非昇順の入力から正しい隣接変化数・最新ペイロードを算出し、定義状態別に抽出することを確認します。
    func testExcludesVerifiedDistinguishesExperimentalAndMissingAndSummarizesInSequenceOrder() async throws {
        let sessionRepo = SessionRepoStub()
        let rawRepo = RawLogRepoSpy()
        let deps = try makeUseCase(sessionRepo: sessionRepo, rawRepo: rawRepo)
        let vehicleID = VehicleID()
        let sessionID = ConnectionSessionID()
        let vehicle = VehicleProfile(id: vehicleID, vin: "JF1ZD8A1234567890", name: "BRZ", modelCode: "ZD8")
        try await deps.vehicleRepo.saveVehicle(vehicle, for: "acc-1")
        sessionRepo.sessionsByAccount["acc-1"] = [
            ConnectionSession(id: sessionID, accountIdentifier: "acc-1", vehicle: ConnectionSessionVehicle(profile: vehicle))
        ]

        // 0x01 0x0C: verified（除外される）
        try deps.defRepo.upsert(makeDefinition(
            service: 0x01, pid: 0x0C, nameKey: "obd.pid.01.0C.name", status: .verified
        ))
        // 0x01 0x0D: verified だが deprecated（missingDefinition として残る）
        try deps.defRepo.upsert(makeDefinition(
            service: 0x01, pid: 0x0D, nameKey: "obd.pid.01.0D.name", status: .verified, isDeprecated: true
        ))
        // 0x22 0x1029: experimental（hasExistingDefinition == true）
        try deps.defRepo.upsert(makeDefinition(
            service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8, modelCode: "ZD8",
            nameKey: "obd.pid.22.1029.name", status: .experimental, originKind: .communityApproved
        ))

        let t1 = Date(timeIntervalSince1970: 1_000)
        let t2 = Date(timeIntervalSince1970: 2_000)
        let t3 = Date(timeIntervalSince1970: 3_000)
        // sequence 意図的に逆順入力
        rawRepo.entriesBySession[sessionID] = [
            ConnectionSessionRawLogEntry(sequence: 1, observedAt: t1, batchElapsedNanoseconds: 10, service: 0x01, pid: 0x0C, payload: [0x10, 0x20]),
            ConnectionSessionRawLogEntry(sequence: 5, observedAt: t3, batchElapsedNanoseconds: 10, service: 0x22, pid: 0x2000, header: 0x7E0, payload: [0xAA]),
            ConnectionSessionRawLogEntry(sequence: 3, observedAt: t2, batchElapsedNanoseconds: 10, service: 0x22, pid: 0x2000, header: 0x7E0, payload: [0xBB]),
            ConnectionSessionRawLogEntry(sequence: 2, observedAt: t1, batchElapsedNanoseconds: 10, service: 0x22, pid: 0x2000, header: 0x7E0, payload: [0xAA]),
            ConnectionSessionRawLogEntry(sequence: 4, observedAt: t2, batchElapsedNanoseconds: 10, service: 0x22, pid: 0x1029, header: 0x7B0, payload: [0x02]),
            ConnectionSessionRawLogEntry(sequence: 6, observedAt: t1, batchElapsedNanoseconds: 10, service: 0x01, pid: 0x0D, payload: [0x3C])
        ]

        let entries = try await deps.useCase.extractExperimentalRawHex(sessionID: sessionID, accountIdentifier: "acc-1")
        XCTAssertEqual(entries.count, 3)

        // changeCount=2 の 0x2000 が先頭
        let missing = entries[0]
        XCTAssertEqual(missing.pid, 0x2000)
        XCTAssertEqual(missing.changeCount, 2)
        XCTAssertEqual(missing.distinctValueCount, 2)
        XCTAssertEqual(missing.sampleCount, 3)
        XCTAssertEqual(missing.latestHexPayload, [0xAA])
        XCTAssertFalse(missing.hasExistingDefinition)
        XCTAssertTrue(missing.isUnregistered)
        XCTAssertNil(missing.responseHeader)
        XCTAssertNil(missing.originKind)
        XCTAssertNil(missing.existingNameKey)
        XCTAssertEqual(missing.lastObservedAt, t3)

        // changeCount 同率(0)時は service 昇順のため 0x01 0x0D (deprecated verified → missingDefinition 扱い) が先
        let deprecated = entries[1]
        XCTAssertEqual(deprecated.pid, 0x0D)
        XCTAssertFalse(deprecated.hasExistingDefinition)

        // 0x22 0x1029 は experimental として復元
        let experimental = entries[2]
        XCTAssertEqual(experimental.pid, 0x1029)
        XCTAssertTrue(experimental.hasExistingDefinition)
        XCTAssertFalse(experimental.isUnregistered)
        XCTAssertEqual(experimental.responseHeader, 0x7B8)
        XCTAssertEqual(experimental.originKind, .communityApproved)
        XCTAssertEqual(experimental.existingNameKey, "obd.pid.22.1029.name")
    }

    /// `responseHeader` 復元時の車両一致定義優先・車両固有独自定義優先・更新日時順・他車種除外を検証します。
    ///
    /// 責務: 共通定義内の他車種専用定義や型式不一致定義による `responseHeader` 誤復元が起きないことを確認します。
    func testRestoresResponseHeaderPreferringVehicleSpecificCustomAndExcludingOtherModels() async throws {
        let sessionRepo = SessionRepoStub()
        let rawRepo = RawLogRepoSpy()
        let deps = try makeUseCase(sessionRepo: sessionRepo, rawRepo: rawRepo)
        let vehicleID = VehicleID()
        let otherVehicleID = VehicleID()
        let sessionID = ConnectionSessionID()
        let vehicle = VehicleProfile(id: vehicleID, vin: "JF1ZD8A1234567890", name: "BRZ", modelCode: "ZD8")
        try await deps.vehicleRepo.saveVehicle(vehicle, for: "acc-1")
        sessionRepo.sessionsByAccount["acc-1"] = [
            ConnectionSession(id: sessionID, accountIdentifier: "acc-1", vehicle: ConnectionSessionVehicle(profile: vehicle))
        ]

        // 他車種 (ZC6) の独自定義は共通(vehicleID == nil)に入っていても除外
        try deps.customRepo.upsert(makeCustom(
            vehicleID: nil, pid: 0x3001, header: 0x7E0, responseHeader: 0x7E9, modelCode: "ZC6", updatedAt: 5_000
        ))
        // 共通定義（新しい）より車両固有定義（古い）が優先
        try deps.customRepo.upsert(makeCustom(
            vehicleID: nil, pid: 0x3002, header: 0x7B0, responseHeader: 0x7B9, modelCode: "ZD8", updatedAt: 9_000
        ))
        try deps.customRepo.upsert(makeCustom(
            vehicleID: vehicleID, pid: 0x3002, header: 0x7B0, responseHeader: 0x7B8, modelCode: "ZD8", updatedAt: 1_000
        ))
        // 同一車両固有定義が2件ある場合は updatedAt 降順（他車両IDは無視）
        try deps.customRepo.upsert(makeCustom(
            vehicleID: vehicleID, pid: 0x3003, header: 0x7E0, responseHeader: 0x7EC, modelCode: "ZD8", updatedAt: 2_000
        ))
        try deps.customRepo.upsert(makeCustom(
            vehicleID: vehicleID, pid: 0x3003, header: 0x7E0, responseHeader: 0x7E8, modelCode: "ZD8", updatedAt: 8_000
        ))
        try deps.customRepo.upsert(makeCustom(
            vehicleID: otherVehicleID, pid: 0x3003, header: 0x7E0, responseHeader: 0x7ED, modelCode: "ZD8", updatedAt: 9_999
        ))

        let ts = Date(timeIntervalSince1970: 100)
        rawRepo.entriesBySession[sessionID] = [
            ConnectionSessionRawLogEntry(
                sequence: 1, observedAt: ts, batchElapsedNanoseconds: 1,
                service: 0x22, pid: 0x3001, header: 0x7E0, payload: [0x01]
            ),
            ConnectionSessionRawLogEntry(
                sequence: 2, observedAt: ts, batchElapsedNanoseconds: 1,
                service: 0x22, pid: 0x3002, header: 0x7B0, payload: [0x02]
            ),
            ConnectionSessionRawLogEntry(
                sequence: 3, observedAt: ts, batchElapsedNanoseconds: 1,
                service: 0x22, pid: 0x3003, header: 0x7E0, payload: [0x03]
            )
        ]

        let entries = try await deps.useCase.extractExperimentalRawHex(sessionID: sessionID, accountIdentifier: "acc-1")
        let byPID = Dictionary(uniqueKeysWithValues: entries.map { ($0.pid, $0) })

        XCTAssertNil(byPID[0x3001]?.responseHeader)
        XCTAssertEqual(byPID[0x3002]?.responseHeader, 0x7B8)
        XCTAssertEqual(byPID[0x3002]?.originKind, .localCustom)
        XCTAssertFalse(byPID[0x3002]?.hasExistingDefinition ?? true)
        XCTAssertEqual(byPID[0x3003]?.responseHeader, 0x7E8)
    }

    /// 車両未登録時における `modelCode == nil` ガード、および `explicitModelCode` / `observedVIN` / `distanceSourceModelCode` 補完を検証します。
    ///
    /// 責務: 型式不明時に他車種専用定義が誤って適用されないことと、フォールバック経路で型式復元できることを確認します。
    func testHandlesUnknownModelGuardAndFallbackModelCodeResolution() async throws {
        let sessionRepo = SessionRepoStub()
        let rawRepo = RawLogRepoSpy()
        let deps = try makeUseCase(sessionRepo: sessionRepo, rawRepo: rawRepo)
        let unknownSessionID = ConnectionSessionID()
        let fallbackSessionID = ConnectionSessionID()

        var fallbackSession = ConnectionSession(id: fallbackSessionID, accountIdentifier: "acc-1")
        fallbackSession.distanceSourceModelCode = "zd8"
        sessionRepo.sessionsByAccount["acc-1"] = [
            ConnectionSession(id: unknownSessionID, accountIdentifier: "acc-1"),
            fallbackSession
        ]

        try deps.defRepo.upsert(makeDefinition(
            service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8, modelCode: "ZD8",
            nameKey: "obd.pid.22.1029.name", status: .experimental
        ))
        try deps.customRepo.upsert(CustomOBDPIDDefinition(
            accountIdentifier: "acc-1", vehicleID: nil,
            definition: CustomOBDPIDDefinition.makeLocalOBDPIDDefinition(
                service: 0x22, pid: 0x4001, header: 0x7E0, responseHeader: 0x7E8, vehicleModelCode: "ZD8",
                requiredByteCount: 1, formula: "A", unit: "C", minimumValue: nil, maximumValue: nil
            ),
            displayName: "Shared ZD8", updatedAt: Date(timeIntervalSince1970: 500)
        ))

        let ts = Date(timeIntervalSince1970: 10)
        rawRepo.entriesBySession[unknownSessionID] = [
            ConnectionSessionRawLogEntry(
                sequence: 1, observedAt: ts, batchElapsedNanoseconds: 1,
                service: 0x22, pid: 0x1029, header: 0x7B0, payload: [0x01]
            ),
            ConnectionSessionRawLogEntry(
                sequence: 2, observedAt: ts, batchElapsedNanoseconds: 1,
                service: 0x22, pid: 0x4001, header: 0x7E0, payload: [0x02]
            )
        ]
        rawRepo.entriesBySession[fallbackSessionID] = rawRepo.entriesBySession[unknownSessionID]

        let unknownEntries = try await deps.useCase.extractExperimentalRawHex(
            sessionID: unknownSessionID,
            accountIdentifier: "acc-1"
        )
        XCTAssertTrue(unknownEntries.allSatisfy { $0.responseHeader == nil && !$0.hasExistingDefinition })

        let fallbackEntries = try await deps.useCase.extractExperimentalRawHex(
            sessionID: fallbackSessionID,
            accountIdentifier: "acc-1"
        )
        let byPID = Dictionary(uniqueKeysWithValues: fallbackEntries.map { ($0.pid, $0) })
        XCTAssertEqual(byPID[0x1029]?.hasExistingDefinition, true)
        XCTAssertEqual(byPID[0x1029]?.responseHeader, 0x7B8)
        XCTAssertEqual(byPID[0x4001]?.responseHeader, 0x7E8)

        let explicitEntries = try await deps.useCase.extractExperimentalRawHex(
            sessionID: unknownSessionID,
            accountIdentifier: "acc-1",
            vehicleModelCode: "ZD8"
        )
        XCTAssertEqual(explicitEntries.first(where: { $0.pid == 0x1029 })?.responseHeader, 0x7B8)
    }

    private func makeUseCase(
        sessionRepo: SessionRepoStub,
        rawRepo: RawLogRepoSpy
    ) throws -> (
        useCase: ExtractExperimentalRawHexUseCase,
        defRepo: GRDBOBDPIDDefinitionRepository,
        customRepo: GRDBCustomOBDPIDDefinitionRepository,
        vehicleRepo: AccountScopedVehicleRepositoryFake
    ) {
        let queue = try DatabaseQueue()
        let defRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        let customRepo = try GRDBCustomOBDPIDDefinitionRepository(databaseQueue: queue)
        let vehicleRepo = AccountScopedVehicleRepositoryFake()
        let useCase = ExtractExperimentalRawHexUseCase(
            sessionRepository: sessionRepo,
            rawLogRepository: rawRepo,
            definitionRepository: defRepo,
            customDefinitionRepository: customRepo,
            vehicleRepository: vehicleRepo
        )
        return (useCase, defRepo, customRepo, vehicleRepo)
    }

    private func makeDefinition(
        service: UInt8,
        pid: UInt16,
        header: UInt16? = nil,
        responseHeader: UInt16? = nil,
        modelCode: String? = nil,
        nameKey: String,
        status: OBDPIDVerificationStatus,
        isDeprecated: Bool = false,
        originKind: OBDPIDOriginKind = .officialAdmin
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: service,
            pid: pid,
            header: header,
            responseHeader: responseHeader,
            vehicleModelCode: modelCode,
            nameKey: nameKey,
            requiredByteCount: 1,
            formula: "A",
            unit: "raw",
            minimumValue: nil,
            maximumValue: nil,
            verificationStatus: status,
            isDeprecated: isDeprecated,
            masterSource: originKind == .communityApproved ? .cloudkitPublic : .bundled,
            sourceURI: "https://example.com/spec",
            revision: 1,
            originKind: originKind
        )
    }

    private func makeCustom(
        vehicleID: VehicleID?,
        pid: UInt16,
        header: UInt16,
        responseHeader: UInt16,
        modelCode: String,
        updatedAt: TimeInterval
    ) -> CustomOBDPIDDefinition {
        CustomOBDPIDDefinition(
            accountIdentifier: "acc-1",
            vehicleID: vehicleID,
            definition: CustomOBDPIDDefinition.makeLocalOBDPIDDefinition(
                service: 0x22,
                pid: pid,
                header: header,
                responseHeader: responseHeader,
                vehicleModelCode: modelCode,
                requiredByteCount: 1,
                formula: "A",
                unit: "V",
                minimumValue: nil,
                maximumValue: nil
            ),
            displayName: "Custom \(pid)",
            updatedAt: Date(timeIntervalSince1970: updatedAt)
        )
    }
}
