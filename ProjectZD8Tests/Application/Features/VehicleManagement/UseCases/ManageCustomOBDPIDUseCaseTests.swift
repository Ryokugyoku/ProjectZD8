import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ManageCustomOBDPIDUseCase` と `DeleteVehicleWithSessionsUseCase` 連動の契約・安全性・削除整合を検証します。
@MainActor
final class ManageCustomOBDPIDUseCaseTests: XCTestCase {
    /// 新規登録で `.experimental`/`.localCustom`・固定キーが強制され、車両別・共通スコープで取得できることを検証します。
    ///
    /// 責務: 標準`0x01`・`0x21`・`0x22`の新規登録、既定URI付与、車両共有フィルタ、単一取得の正常系を確認します。
    func testCreateAndQueryDefinitionsApplyLocalDefaultsAndScopes() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBCustomOBDPIDDefinitionRepository(databaseQueue: queue)
        let t1 = Date(timeIntervalSince1970: 1_000)
        let t2 = Date(timeIntervalSince1970: 2_000)
        let t3 = Date(timeIntervalSince1970: 3_000)
        var currentNow = t1
        let id1 = UUID(uuidString: "00000000-0000-0000-0000-000000000101")!
        let id2 = UUID(uuidString: "00000000-0000-0000-0000-000000000102")!
        let id3 = UUID(uuidString: "00000000-0000-0000-0000-000000000103")!
        var nextIDs = [id1, id2, id3]
        let useCase = ManageCustomOBDPIDUseCase(
            repository: repository,
            now: { currentNow },
            makeUUID: { nextIDs.removeFirst() }
        )

        let created01 = try useCase.create(
            accountIdentifier: "account-a",
            input: makeStandardInput(displayName: "Shared Coolant", sourceURI: nil, isDraft: true)
        )
        currentNow = t2
        let created21 = try useCase.create(
            accountIdentifier: "account-a",
            input: makeVehicleSpecificInput(
                vehicleID: vehicleID, service: 0x21, pid: 0xFF,
                header: 0x7E0, responseHeader: 0x7E8,
                displayName: "Vehicle 21", sourceURI: "   ", isDraft: false
            )
        )
        currentNow = t3
        let created22 = try useCase.create(
            accountIdentifier: "account-a",
            input: makeVehicleSpecificInput(
                vehicleID: nil, service: 0x22, pid: 0x1029,
                header: 0x7B0, responseHeader: 0x7B8,
                displayName: "Shared Steering", sourceURI: "https://example.com/zd8/steering",
                isDraft: false, revision: 3
            )
        )

        XCTAssertEqual(created01.id, id1)
        XCTAssertEqual(created01.definition.verificationStatus, .experimental)
        XCTAssertEqual(created01.definition.originKind, .localCustom)
        XCTAssertEqual(created01.definition.nameKey, CustomOBDPIDDefinition.defaultLocalNameKey)
        XCTAssertEqual(created01.definition.sourceURI, CustomOBDPIDDefinition.defaultLocalSourceURI)
        XCTAssertEqual(created01.definition.revision, 1)
        XCTAssertEqual(created01.communitySubmissionStatus, .notSubmitted)
        XCTAssertTrue(created01.isDraft)

        XCTAssertEqual(created21.definition.sourceURI, CustomOBDPIDDefinition.defaultLocalSourceURI)
        XCTAssertEqual(created22.definition.sourceURI, "https://example.com/zd8/steering")
        XCTAssertEqual(created22.definition.revision, 3)

        let all = try useCase.activeDefinitions(for: "account-a")
        XCTAssertEqual(all.map(\.id), [id3, id2, id1])
        let withShared = try useCase.activeDefinitions(for: "account-a", vehicleID: vehicleID)
        XCTAssertEqual(withShared.map(\.id), [id3, id2, id1])
        let vehicleOnly = try useCase.activeDefinitions(for: "account-a", vehicleID: vehicleID, includeShared: false)
        XCTAssertEqual(vehicleOnly.map(\.id), [id2])

        XCTAssertEqual(try useCase.definition(id: id2, for: "account-a"), created21)
        XCTAssertNil(try useCase.definition(id: id2, for: "account-b"))
        XCTAssertNil(try useCase.definition(id: UUID(), for: "account-a"))
    }

    /// `validateCustomLocal` による書込みService拒否・`0x21`/`0x01` PID超過・11bitヘッダー超過・不正数式・テキスト拒否を検証します。
    ///
    /// 責務: 新規登録と更新の双方で不正定義が拒否され、失敗時に既存データへ破壊的変更が及ばないことを確認します。
    func testCreateAndUpdateRejectValidationPolicyViolations() throws {
        let repository = try GRDBCustomOBDPIDDefinitionRepository(databaseQueue: DatabaseQueue())
        let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)
        let useCase = ManageCustomOBDPIDUseCase(repository: repository, now: { fixedNow })
        let saved = try useCase.create(
            accountIdentifier: "account-a",
            input: makeStandardInput(displayName: "Valid Initial")
        )

        let cases: [(ManageCustomOBDPIDUseCase.DraftInput, PIDDefinitionValidationError)] = [
            (
                makeVehicleSpecificInput(service: 0x2E, pid: 0x01, header: 0x7E0),
                .unsupportedService(0x2E)
            ),
            (
                makeVehicleSpecificInput(service: 0x21, pid: 0x0100, header: 0x7E0),
                .invalidPIDRange(service: 0x21, pid: 0x0100)
            ),
            (
                makeStandardInput(service: 0x01, pid: 0x0100, displayName: "Too Large 01"),
                .invalidPIDRange(service: 0x01, pid: 0x0100)
            ),
            (
                makeStandardInput(header: 0x7E0, vehicleModelCode: "ZD8", displayName: "01 With Header"),
                .invalidServiceHeaderCombination(service: 0x01, header: 0x7E0, vehicleModelCode: "ZD8")
            ),
            (
                makeVehicleSpecificInput(service: 0x22, pid: 0x1029, header: nil, vehicleModelCode: nil),
                .invalidServiceHeaderCombination(service: 0x22, header: nil, vehicleModelCode: nil)
            ),
            (
                makeVehicleSpecificInput(service: 0x22, pid: 0x1029, header: 0x800),
                .invalidHeader(0x800)
            ),
            (
                makeVehicleSpecificInput(service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x800),
                .invalidResponseHeader(0x800)
            ),
            (
                makeStandardInput(displayName: "Bad Syntax", requiredByteCount: 1, formula: "A +"),
                .invalidFormulaSyntax(.invalidExpression)
            ),
            (
                makeStandardInput(displayName: "Bad Var", requiredByteCount: 1, formula: "B"),
                .invalidFormulaSyntax(.unavailableVariable("B"))
            ),
            (
                makeStandardInput(displayName: "Empty Unit", requiredByteCount: 1, formula: "A", unit: "  "),
                .invalidUnit
            ),
            (
                makeStandardInput(displayName: "Contract Mismatch", requiredByteCount: 1, formula: nil, unit: ""),
                .invalidFormulaContract
            ),
            (
                makeStandardInput(displayName: "   "),
                .invalidSubmissionText(field: "displayName")
            )
        ]

        for (invalidInput, expectedError) in cases {
            assertThrowsValidationError(expectedError) {
                try useCase.create(accountIdentifier: "account-a", input: invalidInput)
            }
            assertThrowsValidationError(expectedError) {
                try useCase.update(id: saved.id, accountIdentifier: "account-a", input: invalidInput)
            }
        }
        XCTAssertEqual(try useCase.activeDefinitions(for: "account-a"), [saved])
    }

    /// 更新および下書き確定が既存の投稿状態・レコード名・改訂番号を保持し、状態を正しく遷移させることを検証します。
    ///
    /// 責務: `update` と `finalizeDraft` の状態遷移・永続化・既定revision維持を確認します。
    func testUpdateAndFinalizeDraftPreserveCommunityStateAndTransitionDraft() throws {
        let repository = try GRDBCustomOBDPIDDefinitionRepository(databaseQueue: DatabaseQueue())
        var now = Date(timeIntervalSince1970: 500)
        let useCase = ManageCustomOBDPIDUseCase(repository: repository, now: { now })

        let created = try useCase.create(
            accountIdentifier: "account-a",
            input: makeStandardInput(displayName: "Draft Boost", isDraft: true)
        )
        try repository.updateCommunityStatus(
            id: created.id,
            for: "account-a",
            status: .pending,
            recordName: "csub-draft-1",
            updatedAt: Date(timeIntervalSince1970: 600)
        )

        now = Date(timeIntervalSince1970: 700)
        let updated = try useCase.update(
            id: created.id,
            accountIdentifier: "account-a",
            input: makeVehicleSpecificInput(
                vehicleID: vehicleID, service: 0x22, pid: 0x1029,
                header: 0x7B0, displayName: "Edited Boost",
                isDraft: true, revision: nil
            )
        )
        XCTAssertEqual(updated.displayName, "Edited Boost")
        XCTAssertEqual(updated.definition.revision, 1)
        XCTAssertEqual(updated.communitySubmissionStatus, .pending)
        XCTAssertEqual(updated.communityRecordName, "csub-draft-1")
        XCTAssertTrue(updated.isDraft)
        XCTAssertEqual(updated.updatedAt, now)

        now = Date(timeIntervalSince1970: 800)
        let finalized = try useCase.finalizeDraft(id: created.id, for: "account-a")
        XCTAssertFalse(finalized.isDraft)
        XCTAssertEqual(finalized.communitySubmissionStatus, .pending)
        XCTAssertEqual(finalized.communityRecordName, "csub-draft-1")
        XCTAssertEqual(finalized.updatedAt, now)
        XCTAssertEqual(try useCase.definition(id: created.id, for: "account-a"), finalized)

        let bumped = try useCase.update(
            id: created.id,
            accountIdentifier: "account-a",
            input: makeVehicleSpecificInput(
                vehicleID: vehicleID, service: 0x22, pid: 0x1029,
                header: 0x7B0, displayName: "Final Rev 4",
                isDraft: false, revision: 4
            )
        )
        XCTAssertEqual(bumped.definition.revision, 4)
        XCTAssertFalse(bumped.isDraft)
    }

    /// 論理削除後の除外と、未存在・他アカウント・削除済み定義に対する `definitionNotFound` エラーを検証します。
    ///
    /// 責務: `delete` が墓石を記録し、以降の照会・更新・確定・再削除で適切に拒否されることを確認します。
    func testDeleteMarksTombstoneAndRejectsMissingOrCrossAccountDefinitions() throws {
        let repository = try GRDBCustomOBDPIDDefinitionRepository(databaseQueue: DatabaseQueue())
        let useCase = ManageCustomOBDPIDUseCase(repository: repository, now: { Date(timeIntervalSince1970: 900) })

        let first = try useCase.create(accountIdentifier: "account-a", input: makeStandardInput(displayName: "First"))
        let second = try useCase.create(accountIdentifier: "account-a", input: makeStandardInput(displayName: "Second"))

        try useCase.delete(id: first.id, for: "account-a")
        XCTAssertNil(try useCase.definition(id: first.id, for: "account-a"))
        XCTAssertEqual(try useCase.activeDefinitions(for: "account-a"), [second])

        let dummyInput = makeStandardInput(displayName: "Update Attempt")
        for (targetID, account) in [(first.id, "account-a"), (UUID(), "account-a"), (second.id, "account-b")] {
            XCTAssertThrowsError(try useCase.update(id: targetID, accountIdentifier: account, input: dummyInput)) {
                XCTAssertEqual($0 as? ManageCustomOBDPIDUseCase.Error, .definitionNotFound)
            }
            XCTAssertThrowsError(try useCase.finalizeDraft(id: targetID, for: account)) {
                XCTAssertEqual($0 as? ManageCustomOBDPIDUseCase.Error, .definitionNotFound)
            }
            XCTAssertThrowsError(try useCase.delete(id: targetID, for: account)) {
                XCTAssertEqual($0 as? ManageCustomOBDPIDUseCase.Error, .definitionNotFound)
            }
        }
    }

    /// 空または空白のみのアカウント識別子が全7公開操作で `emptyAccountIdentifier` となることを検証します。
    ///
    /// 責務: 未サインイン・空白アカウントによる読取・書込の侵入を入口で確実に遮断することを確認します。
    func testAllOperationsRejectEmptyOrWhitespaceAccountIdentifier() throws {
        let repository = try GRDBCustomOBDPIDDefinitionRepository(databaseQueue: DatabaseQueue())
        let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)
        let useCase = ManageCustomOBDPIDUseCase(repository: repository, now: { fixedNow })
        let input = makeStandardInput(displayName: "Any")
        let targetID = UUID()

        for account in ["", "   \n\t "] {
            assertThrowsEmptyAccount { _ = try useCase.activeDefinitions(for: account) }
            assertThrowsEmptyAccount { _ = try useCase.activeDefinitions(for: account, vehicleID: vehicleID) }
            assertThrowsEmptyAccount { _ = try useCase.definition(id: targetID, for: account) }
            assertThrowsEmptyAccount { _ = try useCase.create(accountIdentifier: account, input: input) }
            assertThrowsEmptyAccount { _ = try useCase.update(id: targetID, accountIdentifier: account, input: input) }
            assertThrowsEmptyAccount { _ = try useCase.finalizeDraft(id: targetID, for: account) }
            assertThrowsEmptyAccount { try useCase.delete(id: targetID, for: account) }
        }
    }

    /// `DeleteVehicleWithSessionsUseCase` 連動で車両固有独自PIDと探索スナップショットのみ削除され、共通定義と他車両が保持されることを検証します。
    ///
    /// 責務: 車両削除カスケードが実GRDBリポジトリと正しく連動し、`vehicleID == nil` の共通定義を残置することを確認します。
    func testDeleteVehicleWithSessionsCascadesCustomPIDAndSnapshotsSafely() async throws {
        let queue = try DatabaseQueue()
        let customRepo = try GRDBCustomOBDPIDDefinitionRepository(databaseQueue: queue)
        let snapshotRepo = try GRDBPIDDiscoverySnapshotRepository(databaseQueue: queue)
        let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)
        let customUseCase = ManageCustomOBDPIDUseCase(repository: customRepo, now: { fixedNow })

        let targetCustom = try customUseCase.create(
            accountIdentifier: "account-a",
            input: makeVehicleSpecificInput(vehicleID: vehicleID, service: 0x22, pid: 0x1029, header: 0x7B0, displayName: "Target Only")
        )
        let sharedCustom = try customUseCase.create(
            accountIdentifier: "account-a",
            input: makeStandardInput(displayName: "Shared Across Vehicles")
        )
        let otherVehicleCustom = try customUseCase.create(
            accountIdentifier: "account-a",
            input: makeVehicleSpecificInput(vehicleID: otherVehicleID, service: 0x22, pid: 0x1030, header: 0x7B0, displayName: "Other Vehicle")
        )
        let otherAccountCustom = try customUseCase.create(
            accountIdentifier: "account-b",
            input: makeVehicleSpecificInput(vehicleID: vehicleID, service: 0x22, pid: 0x1031, header: 0x7B0, displayName: "Other Account")
        )

        let targetSnap = PIDDiscoveryCandidate(
            service: 0x22, pid: 0x1029, header: 0x7B0,
            distinctValueCount: 2, changeCount: 3, sampleCount: 4, latestHexPayload: [0x11], lastObservedAt: fixedNow
        )
        let otherSnap = PIDDiscoveryCandidate(
            service: 0x22, pid: 0x1030, header: 0x7B0,
            distinctValueCount: 2, changeCount: 3, sampleCount: 4, latestHexPayload: [0x22], lastObservedAt: fixedNow
        )
        try snapshotRepo.saveSnapshot([targetSnap], for: "account-a", vehicleID: vehicleID)
        try snapshotRepo.saveSnapshot([otherSnap], for: "account-a", vehicleID: otherVehicleID)
        try snapshotRepo.saveSnapshot([targetSnap], for: "account-b", vehicleID: vehicleID)

        var session = ConnectionSession(
            accountIdentifier: "account-a",
            vehicle: ConnectionSessionVehicle(id: vehicleID, name: "BRZ", displayIdentifier: "test")
        )
        session.endedAt = Date(timeIntervalSince1970: 500)
        session.endReason = .userDisconnected
        let dependencies = VehicleDeletionDependenciesSpy(sessions: [session])
        let deleteUseCase = DeleteVehicleWithSessionsUseCase(
            sessionRepository: dependencies,
            localSessionErasureRepository: dependencies,
            sessionTransferRepository: dependencies,
            vehicleRepository: dependencies,
            customOBDPIDDefinitionRepository: customRepo,
            pidDiscoverySnapshotRepository: snapshotRepo
        )

        try await deleteUseCase.execute(vehicleID: vehicleID, accountIdentifier: "account-a")

        XCTAssertNil(try customUseCase.definition(id: targetCustom.id, for: "account-a"))
        XCTAssertEqual(Set(try customUseCase.activeDefinitions(for: "account-a").map(\.id)), Set([otherVehicleCustom.id, sharedCustom.id]))
        XCTAssertEqual(try customUseCase.activeDefinitions(for: "account-b"), [otherAccountCustom])
        XCTAssertEqual(try snapshotRepo.candidates(for: "account-a", vehicleID: vehicleID), [])
        XCTAssertEqual(try snapshotRepo.candidates(for: "account-a", vehicleID: otherVehicleID), [otherSnap])
        XCTAssertEqual(try snapshotRepo.candidates(for: "account-b", vehicleID: vehicleID), [targetSnap])
        XCTAssertEqual(dependencies.events, [.cloud(session.id), .local(session.id), .vehicle(vehicleID)])
    }

    /// 取得中セッション存在時とスナップショット削除失敗時に、車両墓石や拡張PIDが誤削除されないことを検証します。
    ///
    /// 責務: `DeleteVehicleWithSessionsUseCase` 連動の安全順序・ロールバック防御を確認します。
    func testDeleteVehicleWithSessionsPreservesExtendedPIDDataOnActiveSessionOrSnapshotError() async throws {
        let queue = try DatabaseQueue()
        let customRepo = try GRDBCustomOBDPIDDefinitionRepository(databaseQueue: queue)
        let snapshotRepo = try GRDBPIDDiscoverySnapshotRepository(databaseQueue: queue)
        let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)
        let customUseCase = ManageCustomOBDPIDUseCase(repository: customRepo, now: { fixedNow })
        let keptCustom = try customUseCase.create(
            accountIdentifier: "account-a",
            input: makeVehicleSpecificInput(vehicleID: vehicleID, service: 0x22, pid: 0x1029, header: 0x7B0, displayName: "Kept")
        )
        let keptSnap = PIDDiscoveryCandidate(
            service: 0x01, pid: 0x0C, distinctValueCount: 1, changeCount: 0, sampleCount: 1, latestHexPayload: [0x01], lastObservedAt: fixedNow
        )
        try snapshotRepo.saveSnapshot([keptSnap], for: "account-a", vehicleID: vehicleID)

        let activeSession = ConnectionSession(
            accountIdentifier: "account-a",
            vehicle: ConnectionSessionVehicle(id: vehicleID, name: "BRZ", displayIdentifier: "test")
        )
        let activeDeps = VehicleDeletionDependenciesSpy(sessions: [activeSession])
        let activeDeleteUseCase = DeleteVehicleWithSessionsUseCase(
            sessionRepository: activeDeps,
            localSessionErasureRepository: activeDeps,
            sessionTransferRepository: activeDeps,
            vehicleRepository: activeDeps,
            customOBDPIDDefinitionRepository: customRepo,
            pidDiscoverySnapshotRepository: snapshotRepo
        )
        do {
            try await activeDeleteUseCase.execute(vehicleID: vehicleID, accountIdentifier: "account-a")
            XCTFail("取得中セッションがある場合は拒否される必要があります")
        } catch {
            XCTAssertEqual(error as? DeleteVehicleWithSessionsUseCase.Error, .activeSession)
        }
        XCTAssertEqual(try customUseCase.definition(id: keptCustom.id, for: "account-a"), keptCustom)
        XCTAssertEqual(try snapshotRepo.candidates(for: "account-a", vehicleID: vehicleID), [keptSnap])

        let failingDeps = VehicleDeletionDependenciesSpy(sessions: [])
        let failingDeleteUseCase = DeleteVehicleWithSessionsUseCase(
            sessionRepository: failingDeps,
            localSessionErasureRepository: failingDeps,
            sessionTransferRepository: failingDeps,
            vehicleRepository: failingDeps,
            customOBDPIDDefinitionRepository: customRepo,
            pidDiscoverySnapshotRepository: UnavailablePIDDiscoverySnapshotRepository()
        )
        do {
            try await failingDeleteUseCase.execute(vehicleID: vehicleID, accountIdentifier: "account-a")
            XCTFail("スナップショット削除不能時は失敗する必要があります")
        } catch {
            XCTAssertTrue(failingDeps.events.isEmpty)
        }
    }

    /// 標準`0x01`用のテスト入力値を生成します。
    ///
    /// 責務: 既定値付きの標準PID `DraftInput` を生成します。
    private func makeStandardInput(
        service: UInt8 = 0x01,
        pid: UInt16 = 0x05,
        header: UInt16? = nil,
        vehicleModelCode: String? = nil,
        displayName: String,
        requiredByteCount: Int? = 1,
        formula: String? = "A - 40",
        unit: String = "°C",
        sourceURI: String? = nil,
        isDraft: Bool = true
    ) -> ManageCustomOBDPIDUseCase.DraftInput {
        ManageCustomOBDPIDUseCase.DraftInput(
            vehicleID: nil,
            service: service,
            pid: pid,
            header: header,
            vehicleModelCode: vehicleModelCode,
            displayName: displayName,
            requiredByteCount: requiredByteCount,
            formula: formula,
            unit: unit,
            minimumValue: requiredByteCount == nil ? nil : -40,
            maximumValue: requiredByteCount == nil ? nil : 215,
            sourceURI: sourceURI,
            isDraft: isDraft
        )
    }

    /// 車種専用（`0x21`/`0x22`等）用のテスト入力値を生成します。
    ///
    /// 責務: 既定値付きの拡張PID `DraftInput` を生成します。
    private func makeVehicleSpecificInput(
        vehicleID: VehicleID? = nil,
        service: UInt8,
        pid: UInt16,
        header: UInt16?,
        responseHeader: UInt16? = nil,
        vehicleModelCode: String? = "ZD8",
        displayName: String = "Custom Extended",
        sourceURI: String? = nil,
        isDraft: Bool = true,
        revision: Int? = nil
    ) -> ManageCustomOBDPIDUseCase.DraftInput {
        ManageCustomOBDPIDUseCase.DraftInput(
            vehicleID: vehicleID,
            service: service,
            pid: pid,
            header: header,
            responseHeader: responseHeader,
            vehicleModelCode: vehicleModelCode,
            canonicalMetricKey: "custom_metric",
            category: .drivingBehavior,
            transmissionType: .mt,
            modelYearFrom: 2022,
            modelYearTo: 2025,
            vinPrefix: "JF1ZD8",
            displayName: displayName,
            notes: "Confirmed on vehicle",
            requiredByteCount: 2,
            formula: "s16(A, B) * 0.1",
            unit: "°",
            minimumValue: -720,
            maximumValue: 720,
            pollingTier: .high,
            sourceURI: sourceURI,
            sampleHexPayload: [0x01, 0x02],
            isDraft: isDraft,
            revision: revision
        )
    }

    /// `PIDDefinitionValidationError` の一致送出を検証します。
    ///
    /// 責務: 期待した検証エラー種別で拒否されることを共通検証します。
    private func assertThrowsValidationError(
        _ expected: PIDDefinitionValidationError,
        file: StaticString = #filePath,
        line: UInt = #line,
        operation: () throws -> Any
    ) {
        do {
            _ = try operation()
            XCTFail("PIDDefinitionValidationError.\(expected) が送出される必要があります", file: file, line: line)
        } catch let error as PIDDefinitionValidationError {
            XCTAssertEqual(error, expected, file: file, line: line)
        } catch {
            XCTFail("予期しないエラー: \(error)", file: file, line: line)
        }
    }

    /// `ManageCustomOBDPIDUseCase.Error.emptyAccountIdentifier` の送出を検証します。
    ///
    /// 責務: 空アカウント識別子エラーの共通検証を行います。
    private func assertThrowsEmptyAccount(
        file: StaticString = #filePath,
        line: UInt = #line,
        operation: () throws -> Void
    ) {
        do {
            try operation()
            XCTFail("emptyAccountIdentifier が送出される必要があります", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? ManageCustomOBDPIDUseCase.Error, .emptyAccountIdentifier, file: file, line: line)
        }
    }

    /// 主テスト車両IDです。
    private var vehicleID: VehicleID { VehicleID(rawValue: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!) }
    /// 分離確認用車両IDです。
    private var otherVehicleID: VehicleID { VehicleID(rawValue: UUID(uuidString: "20000000-0000-0000-0000-000000000002")!) }
}
