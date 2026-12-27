import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleUnknownSessionModel` における車両登録モーダルとの連携（一時退避・開始確認・復帰・キャンセル・境界）を検証します。
@MainActor
final class VehicleUnknownSessionModelRegistrationTests: XCTestCase {
    /// 共通の fixture です。
    private typealias F = VehicleUnknownSessionFixture

    /// 保存先のフェイクです。
    private var repository: VehicleUnknownConnectionSessionRepositoryFake!

    /// 履歴の再読込の通知回数です。
    private var historyChangeCount = 0

    /// 責務: テストごとに保存先と通知回数を作り直します。
    override func setUp() async throws {
        try await super.setUp()
        repository = VehicleUnknownConnectionSessionRepositoryFake()
        historyChangeCount = 0
    }

    /// 責務: 保存先を片付けます。
    override func tearDown() async throws {
        repository = nil
        try await super.tearDown()
    }

    /// 検証対象を作ります。
    ///
    /// 責務: 実際の照会・紐付けのユースケースを保存先のフェイクと履歴の通知へ結び付けます。
    /// - Returns: 検証対象。
    private func makeModel() -> VehicleUnknownSessionModel {
        VehicleUnknownSessionModel(
            loadSessions: LoadVehicleUnknownConnectionSessionsUseCase(repository: repository),
            assignVehicle: AssignVehicleToVehicleUnknownConnectionSessionsUseCase(repository: repository) { [weak self] in
                self?.historyChangeCount += 1
            }
        )
    }

    /// 指定件数の車両不明ログを保存し、サインイン済みのモデルを返します。
    ///
    /// 責務: 新しい順の一覧を保存先へ置き、アカウントを伝えます。
    /// - Parameter count: 保存する件数。
    /// - Returns: モデルと保存したログ。
    private func signedInModel(sessionCount count: Int) -> (VehicleUnknownSessionModel, [ConnectionSession]) {
        let sessions = (0..<count).map { F.session(startedAt: Double(1_000 - $0 * 100)) }
        repository.sessionsByAccount[F.accountIdentifier] = sessions
        let model = makeModel()
        model.send(.accountIdentifierChanged(F.accountIdentifier))
        return (model, sessions)
    }

    /// 紐付け画面表示中に車両登録を要求すると、選択中のログを保ったままシートを閉じて退避状態へ進みます。
    ///
    /// 責務: `isPresented` が `false`、フェーズが `.suspendingSheetForRegistration`、`failureKey` が `nil`、選択ログが維持されることを確認します。
    func testRegisterVehicleRequestedSuspendsSheetWhileKeepingSelection() {
        let (model, sessions) = signedInModel(sessionCount: 2)
        model.send(.warningActionSelected(.reviewSessions))
        model.send(.sessionSelectionToggled(sessions[0].id))
        model.send(.vehicleSelected(F.vehicle.id))
        repository.assignFailure = VehicleUnknownSessionTestError.storageFailed
        model.send(.assignRequested(vehicles: [F.vehicle]))
        XCTAssertNotNil(model.assignment.failureKey)

        model.send(.registerVehicleRequested)

        XCTAssertFalse(model.assignment.isPresented)
        XCTAssertEqual(model.assignment.registrationFlowPhase, .suspendingSheetForRegistration)
        XCTAssertEqual(model.assignment.selectedSessionIDs, [sessions[0].id])
        XCTAssertNil(model.assignment.failureKey)
    }

    /// 紐付け画面が非表示の時や既に車両登録フロー進行中の時は、車両登録要求を無視します。
    ///
    /// 責務: `isPresented == false` および退避・待機中の `.registerVehicleRequested` が状態を変えないことを確認します。
    func testRegisterVehicleRequestedIgnoredWhenNotPresentedOrInProgress() {
        let (model, sessions) = signedInModel(sessionCount: 1)
        model.send(.sessionSelectionToggled(sessions[0].id))

        model.send(.registerVehicleRequested)
        XCTAssertEqual(model.assignment.registrationFlowPhase, .idle)

        model.send(.warningActionSelected(.reviewSessions))
        model.send(.registerVehicleRequested)
        XCTAssertEqual(model.assignment.registrationFlowPhase, .suspendingSheetForRegistration)

        model.send(.registerVehicleRequested)
        XCTAssertEqual(model.assignment.registrationFlowPhase, .suspendingSheetForRegistration)

        model.send(.vehicleRegistrationPresentationStarted)
        model.send(.registerVehicleRequested)
        XCTAssertEqual(model.assignment.registrationFlowPhase, .awaitingRegistrationCompletion)
    }

    /// 車両登録モーダル開始通知は、一時退避中の時だけ完了待機フェーズへ進みます。
    ///
    /// 責務: `.idle` では無視され、`.suspendingSheetForRegistration` からのみ `.awaitingRegistrationCompletion` に遷移することを確認します。
    func testPresentationStartedTransitionsOnlyFromSuspendingPhase() {
        let (model, _) = signedInModel(sessionCount: 1)
        model.send(.warningActionSelected(.reviewSessions))

        model.send(.vehicleRegistrationPresentationStarted)
        XCTAssertEqual(model.assignment.registrationFlowPhase, .idle)

        model.send(.registerVehicleRequested)
        model.send(.vehicleRegistrationPresentationStarted)
        XCTAssertEqual(model.assignment.registrationFlowPhase, .awaitingRegistrationCompletion)

        model.send(.vehicleRegistrationPresentationStarted)
        XCTAssertEqual(model.assignment.registrationFlowPhase, .awaitingRegistrationCompletion)
    }

    /// 新規車両の登録後に復帰すると、紐付け画面を再表示し、元のログ選択を保ったまま新規車両を自動選択してそのまま紐付けできます。
    ///
    /// 責務: 0台から登録成功で復帰後に `isPresented == true`・`selectedVehicleID` 自動設定・選択保持・紐付け完了まで通ることを確認します。
    func testRegistrationFinishedWithNewVehicleAutoSelectsAndAllowsAssigning() throws {
        let (model, sessions) = signedInModel(sessionCount: 2)
        model.send(.warningActionSelected(.reviewSessions))
        model.send(.sessionSelectionToggled(sessions[0].id))
        model.send(.registerVehicleRequested)
        model.send(.vehicleRegistrationPresentationStarted)

        model.send(.vehicleRegistrationFinished(vehicles: [F.vehicle]))

        XCTAssertEqual(model.assignment.registrationFlowPhase, .idle)
        XCTAssertTrue(model.assignment.isPresented)
        XCTAssertNil(model.assignment.failureKey)
        XCTAssertEqual(model.assignment.selectedSessionIDs, [sessions[0].id])
        XCTAssertEqual(model.assignment.selectedVehicleID, F.vehicle.id)

        model.send(.assignRequested(vehicles: [F.vehicle]))

        let call = try XCTUnwrap(repository.assignCalls.first)
        XCTAssertEqual(call.sessionIDs, [sessions[0].id])
        XCTAssertEqual(model.assignment.sessions, [sessions[1]])
        XCTAssertEqual(historyChangeCount, 1)
    }

    /// 車両登録をキャンセルして車両0台のまま閉じた場合も、紐付け画面へ復帰し元のログ選択を保持します。
    ///
    /// 責務: `vehicles: []` での終了時に `isPresented == true`、`selectedVehicleID == nil`、`selectedSessionIDs` 保持を確認します。
    func testRegistrationCancelledRestoresSheetAndKeepsSelectedSessions() {
        let (model, sessions) = signedInModel(sessionCount: 2)
        model.send(.warningActionSelected(.reviewSessions))
        model.send(.sessionSelectionToggled(sessions[1].id))
        model.send(.registerVehicleRequested)
        model.send(.vehicleRegistrationPresentationStarted)

        model.send(.vehicleRegistrationFinished(vehicles: []))

        XCTAssertEqual(model.assignment.registrationFlowPhase, .idle)
        XCTAssertTrue(model.assignment.isPresented)
        XCTAssertEqual(model.assignment.selectedSessionIDs, [sessions[1].id])
        XCTAssertNil(model.assignment.selectedVehicleID)
    }

    /// 車両登録モーダルの起動が拒否された場合は、待機フェーズを経ずに即座に紐付け画面へ復帰します。
    ///
    /// 責務: `.suspendingSheetForRegistration` 状態から直接 `.vehicleRegistrationFinished` が届くと `.idle`・再表示へ戻ることを確認します。
    func testRegistrationStartRejectedRestoresSheetImmediatelyFromSuspendingPhase() {
        let (model, sessions) = signedInModel(sessionCount: 1)
        model.send(.warningActionSelected(.reviewSessions))
        model.send(.sessionSelectionToggled(sessions[0].id))
        model.send(.registerVehicleRequested)

        model.send(.vehicleRegistrationFinished(vehicles: []))

        XCTAssertEqual(model.assignment.registrationFlowPhase, .idle)
        XCTAssertTrue(model.assignment.isPresented)
        XCTAssertEqual(model.assignment.selectedSessionIDs, [sessions[0].id])
    }

    /// 車両登録中に裏同期等で車両不明ログが0件になった場合は、終了後に紐付け画面を再表示せず状態を初期化します。
    ///
    /// 責務: `sessions.isEmpty` の状態で `.vehicleRegistrationFinished` が届くと `isPresented == false`・選択初期化となることを確認します。
    func testRegistrationFinishedClosesSheetWhenSessionsClearedInBackground() {
        let (model, sessions) = signedInModel(sessionCount: 1)
        model.send(.warningActionSelected(.reviewSessions))
        model.send(.sessionSelectionToggled(sessions[0].id))
        model.send(.registerVehicleRequested)
        model.send(.vehicleRegistrationPresentationStarted)

        repository.sessionsByAccount[F.accountIdentifier] = []
        model.send(.refreshRequested)
        model.send(.vehicleRegistrationFinished(vehicles: [F.vehicle]))

        XCTAssertEqual(model.assignment, VehicleUnknownSessionAssignmentState())
    }

    /// 終了時の車両選択は、既存の有効な選択があれば維持し、候補外のIDなら先頭車両へ切り替えます。
    ///
    /// 責務: 有効ID保持と無効ID時の先頭フォールバックの双方を確認します。
    func testRegistrationFinishedPreservesValidVehicleOrFallsBackToFirst() {
        let (model, _) = signedInModel(sessionCount: 1)
        model.send(.warningActionSelected(.reviewSessions))
        model.send(.vehicleSelected(F.otherVehicle.id))
        model.send(.registerVehicleRequested)
        model.send(.vehicleRegistrationPresentationStarted)

        model.send(.vehicleRegistrationFinished(vehicles: [F.vehicle, F.otherVehicle]))
        XCTAssertEqual(model.assignment.selectedVehicleID, F.otherVehicle.id)

        model.send(.registerVehicleRequested)
        model.send(.vehicleRegistrationPresentationStarted)
        model.send(.vehicleRegistrationFinished(vehicles: [F.vehicle]))
        XCTAssertEqual(model.assignment.selectedVehicleID, F.vehicle.id)
    }

    /// 通常状態で届いた登録終了通知は無視します。
    ///
    /// 責務: `.idle` 中の `.vehicleRegistrationFinished` で表示状態や車両選択が変化しないことを確認します。
    func testRegistrationFinishedIgnoredWhenIdle() {
        let (model, _) = signedInModel(sessionCount: 1)

        model.send(.vehicleRegistrationFinished(vehicles: [F.vehicle]))

        XCTAssertFalse(model.assignment.isPresented)
        XCTAssertNil(model.assignment.selectedVehicleID)
        XCTAssertEqual(model.assignment.registrationFlowPhase, .idle)
    }

    /// 通常の閉じ操作とサインアウトは、進行中の車両登録遷移フェーズも `.idle` へ戻します。
    ///
    /// 責務: `.assignmentDismissed` と `.accountIdentifierChanged(nil)` によるフェーズ初期化を確認します。
    func testDismissAndSignOutResetRegistrationFlowPhase() {
        let (model, sessions) = signedInModel(sessionCount: 1)
        model.send(.warningActionSelected(.reviewSessions))
        model.send(.sessionSelectionToggled(sessions[0].id))
        model.send(.registerVehicleRequested)
        model.send(.assignmentDismissed)

        XCTAssertEqual(model.assignment.registrationFlowPhase, .idle)
        XCTAssertEqual(model.assignment.selectedSessionIDs, [])
        XCTAssertEqual(model.assignment.sessions, sessions)

        model.send(.warningActionSelected(.reviewSessions))
        model.send(.registerVehicleRequested)
        model.send(.vehicleRegistrationPresentationStarted)
        model.send(.accountIdentifierChanged(nil))

        XCTAssertEqual(model.assignment, VehicleUnknownSessionAssignmentState())
    }

    /// 警告カードから再度紐付け画面を開いた時は、退避フェーズを `.idle` へ戻して表示します。
    ///
    /// 責務: `.warningActionSelected(.reviewSessions)` によるフェーズ初期化と再表示を確認します。
    func testReviewSessionsResetsRegistrationFlowPhaseToIdle() {
        let (model, _) = signedInModel(sessionCount: 1)
        model.send(.warningActionSelected(.reviewSessions))
        model.send(.registerVehicleRequested)

        model.send(.warningActionSelected(.reviewSessions))

        XCTAssertTrue(model.assignment.isPresented)
        XCTAssertEqual(model.assignment.registrationFlowPhase, .idle)
        XCTAssertNil(model.assignment.failureKey)
    }
}
