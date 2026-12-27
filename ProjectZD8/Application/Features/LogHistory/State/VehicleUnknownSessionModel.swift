import Observation
import ZD8Domain

/// 車両を特定できなかったログ(車両なし・観測VINなし)の警告と、登録済みの車両への紐付けを保持するモデルです。
///
/// 照会と紐付けはユースケースに任せ、このモデルは操作を状態へ反映するだけです。照会・紐付けの失敗は空や成功に潰さず、
/// 警告の `.loadFailed` と紐付け画面の `failureKey` で示します。
@MainActor
@Observable
final class VehicleUnknownSessionModel {
    /// ホームと車両画面に表示する警告です。
    private(set) var warning: VehicleUnknownSessionWarning = .hidden

    /// 紐付け画面の状態です。
    private(set) var assignment = VehicleUnknownSessionAssignmentState()

    /// 車両不明ログの照会です。
    @ObservationIgnored private let loadSessions: LoadVehicleUnknownConnectionSessionsUseCase

    /// 車両不明ログの紐付けです。
    @ObservationIgnored private let assignVehicle: AssignVehicleToVehicleUnknownConnectionSessionsUseCase

    /// サインイン中のアカウントの識別子です。
    @ObservationIgnored private var accountIdentifier: String?

    /// 照会と紐付けのユースケースを注入して生成します。
    ///
    /// 責務: 警告と紐付け画面の操作先を結び付けます。
    /// - Parameters:
    ///   - loadSessions: 車両不明ログの照会。
    ///   - assignVehicle: 車両不明ログの紐付け。
    init(
        loadSessions: LoadVehicleUnknownConnectionSessionsUseCase,
        assignVehicle: AssignVehicleToVehicleUnknownConnectionSessionsUseCase
    ) {
        self.loadSessions = loadSessions
        self.assignVehicle = assignVehicle
    }

    /// 1件の操作を反映します。
    ///
    /// 責務: 操作をアカウントの切替・再読込・画面の開閉・選択・紐付けへ振り分けます。
    /// - Parameter action: 画面またはAppから届いた操作。
    func send(_ action: VehicleUnknownSessionAction) {
        switch action {
        case let .accountIdentifierChanged(identifier):
            accountIdentifier = identifier
            assignment = VehicleUnknownSessionAssignmentState()
            reload()
        case .refreshRequested:
            reload()
        case let .warningActionSelected(primaryAction):
            handleWarningAction(primaryAction)
        case .assignmentDismissed:
            assignment = VehicleUnknownSessionAssignmentState(sessions: assignment.sessions)
        case let .sessionSelectionToggled(id):
            toggleSelection(id)
        case let .vehicleSelected(id):
            assignment.selectedVehicleID = id
            assignment.failureKey = nil
        case let .assignRequested(vehicles):
            assign(among: vehicles)
        case .registerVehicleRequested,
             .vehicleRegistrationPresentationStarted,
             .vehicleRegistrationFinished:
            handleVehicleRegistrationAction(action)
        }
    }

    /// 警告カード上の主要操作を反映します。
    ///
    /// 責務: 紐付け画面の表示または再読込へ分岐します。
    /// - Parameter primaryAction: 選ばれた主要操作。
    private func handleWarningAction(_ primaryAction: VehicleUnknownSessionWarningPrimaryAction) {
        switch primaryAction {
        case .reviewSessions:
            assignment.isPresented = true
            assignment.failureKey = nil
            assignment.registrationFlowPhase = .idle
        case .retryLoading:
            reload()
        }
    }

    /// 紐付け画面から車両登録モーダルへの退避と復帰の操作を反映します。
    ///
    /// 責務: 選択中のログを保持したまま登録モーダル起動へ退避し、終了後は最新車両で紐付け画面を再開または終了します。
    /// - Parameter action: 車両登録連携に関する操作。
    private func handleVehicleRegistrationAction(_ action: VehicleUnknownSessionAction) {
        switch action {
        case .registerVehicleRequested:
            guard assignment.isPresented, assignment.registrationFlowPhase == .idle else { return }
            assignment.isPresented = false
            assignment.failureKey = nil
            assignment.registrationFlowPhase = .suspendingSheetForRegistration
        case .vehicleRegistrationPresentationStarted:
            guard assignment.registrationFlowPhase == .suspendingSheetForRegistration else { return }
            assignment.registrationFlowPhase = .awaitingRegistrationCompletion
        case let .vehicleRegistrationFinished(vehicles):
            finishVehicleRegistration(vehicles: vehicles)
        default:
            break
        }
    }

    /// 車両登録モーダル終了後の紐付け画面への復帰状態を決定します。
    ///
    /// 責務: 退避待機中以外の誤通知を無視し、未紐付けログが残っていれば元の選択を保持したまま再表示・新規車両を自動選択します。
    /// - Parameter vehicles: 登録完了・キャンセル時点の最新の登録済み車両一覧。
    private func finishVehicleRegistration(vehicles: [VehicleProfile]) {
        guard assignment.registrationFlowPhase != .idle else { return }
        guard !assignment.sessions.isEmpty else {
            assignment = VehicleUnknownSessionAssignmentState()
            return
        }
        assignment.registrationFlowPhase = .idle
        assignment.isPresented = true
        assignment.failureKey = nil
        if let selectedID = assignment.selectedVehicleID,
           vehicles.contains(where: { $0.id == selectedID }) {
            return
        }
        assignment.selectedVehicleID = vehicles.first?.id
    }

    /// 車両不明ログを読み込み直し、警告と紐付け画面の候補へ反映します。
    ///
    /// 責務: アカウントが未確定なら非表示にし、照会の失敗は `.loadFailed` にします。候補から消えたログの選択は外します。
    private func reload() {
        guard let accountIdentifier else {
            warning = .hidden
            assignment = VehicleUnknownSessionAssignmentState()
            return
        }
        do {
            let sessions = try loadSessions.execute(accountIdentifier: accountIdentifier)
            warning = VehicleUnknownSessionWarning(count: sessions.count)
            assignment.sessions = sessions
            assignment.selectedSessionIDs.formIntersection(sessions.map(\.id))
            if sessions.isEmpty { assignment.isPresented = false }
        } catch {
            warning = .loadFailed
        }
    }

    /// ログの選択を切り替えます。
    ///
    /// 責務: 候補にあるログだけを選択集合へ出し入れし、失敗の表示を消します。
    /// - Parameter id: 切り替えるログのID。
    private func toggleSelection(_ id: ConnectionSessionID) {
        guard assignment.sessions.contains(where: { $0.id == id }) else { return }
        if assignment.selectedSessionIDs.contains(id) {
            assignment.selectedSessionIDs.remove(id)
        } else {
            assignment.selectedSessionIDs.insert(id)
        }
        assignment.failureKey = nil
    }

    /// 選んだログを選んだ車両へ紐付けます。
    ///
    /// 責務: 実行できる選択の時だけ紐付けを依頼し、成功したら選択を消して読み込み直し、失敗したら文言キーを示します。
    /// - Parameter vehicles: 候補の登録済み車両。
    private func assign(among vehicles: [VehicleProfile]) {
        guard let accountIdentifier,
              assignment.canAssign(among: vehicles),
              let vehicle = vehicles.first(where: { $0.id == assignment.selectedVehicleID }) else { return }
        do {
            _ = try assignVehicle.execute(
                vehicle: vehicle,
                sessionIDs: Array(assignment.selectedSessionIDs),
                accountIdentifier: accountIdentifier
            )
            assignment.selectedSessionIDs = []
            assignment.failureKey = nil
            reload()
        } catch {
            assignment.failureKey = "vehicle_unknown.assignment.failure"
        }
    }
}
