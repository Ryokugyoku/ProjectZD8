import Foundation
import ZD8Domain

/// 車両プロフィールの新規登録・編集の入力開始と終了を車両管理状態へ反映します。
struct VehicleProfileEditingFlow {
    /// CloudKit Asset へ渡す前に許容する車両写真の最大容量（20 MB）です。
    static let maximumPhotoByteCount = 20 * 1_024 * 1_024

    /// 登録・編集の入力に関する1件の操作を現在状態へ反映します。
    ///
    /// 責務: 登録確認・観測 VIN 登録・手動追加・途中登録・写真データ選択・写真削除・編集開始・終了の各操作を、
    /// 対応する状態遷移1件へ振り分けます。
    /// - Parameters:
    ///   - action: Platform または App から通知された操作。
    ///   - state: 更新する車両管理状態。
    func apply(_ action: VehicleManagementAction, to state: inout VehicleManagementState) {
        switch action {
        case .identificationConfirmed:
            beginRegistration(in: &state)
        case .unregisteredConnectionConfirmed:
            state.activeUnregisteredIdentification = state.pendingIdentification
            clearConnectionIdentification(in: &state, clearsConnectionVehicle: true)
        case let .observedVINRegistrationRequested(vin):
            beginObservedVINRegistration(vin, in: &state)
        case .manualRegistrationRequested:
            beginManualRegistration(in: &state)
        case .unregisteredConnectionRegistrationRequested:
            beginUnregisteredConnectionRegistration(in: &state)
        case .registrationCancelled, .editCancelled:
            clearConnectionIdentification(in: &state, clearsConnectionVehicle: false)
        case let .editRequested(id):
            beginEditing(id, in: &state)
        case let .photoDataSelected(data):
            selectEditingPhotoData(data, in: &state)
        case .photoRemoved:
            removeEditingPhoto(in: &state)
        default:
            break
        }
    }

    /// 確認済み OBD 識別子から新規プロフィール入力を開始します。
    ///
    /// 責務: 保持中の VIN または非 VIN 識別観測1件を編集可能な新規プロフィールへ変換します。
    /// - Parameter state: 更新する車両管理状態。
    private func beginRegistration(in state: inout VehicleManagementState) {
        guard state.phase == .confirmingIdentification,
              !state.isSaving,
              !state.isDeleting,
              let snapshot = state.pendingIdentification,
              snapshot.vin != nil || snapshot.obdIdentifier != nil else { return }
        state.failureKey = nil
        state.identificationFailureStage = nil
        startEditingDraft(
            makeDraft(from: snapshot),
            phase: .registering,
            origin: .connectionIdentification,
            in: &state
        )
    }

    /// 未登録ログで観測した VIN から新規プロフィール入力を開始します。
    ///
    /// 責務: 1件の観測 VIN を、OBD 識別観測を持たない編集可能な新規プロフィールへ変換します。
    /// - Parameters:
    ///   - vin: 未登録ログで観測した VIN。空白だけの場合は何もしません。
    ///   - state: 更新する車両管理状態。
    private func beginObservedVINRegistration(_ vin: String, in state: inout VehicleManagementState) {
        guard let normalized = ConnectionSession.normalizedObservedVIN(vin),
              [.idle, .readyToConnect, .failed].contains(state.phase),
              !state.isSaving,
              !state.isDeleting else { return }
        state.pendingIdentification = nil
        state.failureKey = nil
        state.identificationFailureStage = nil
        startEditingDraft(
            VehicleProfile(
                vin: normalized,
                obdIdentifier: nil,
                name: "",
                manufacturer: "",
                engineModel: "",
                isDefault: false
            ),
            phase: .registering,
            origin: .observedVIN,
            in: &state
        )
    }

    /// Garage 一覧の追加導線から手動で新規プロフィール入力を開始します。
    ///
    /// 責務: 識別確認待ちや登録中でなければ空のプロフィールで編集セッションを開始します。
    /// - Parameter state: 更新する車両管理状態。
    private func beginManualRegistration(in state: inout VehicleManagementState) {
        guard [.idle, .readyToConnect, .loading].contains(state.phase),
              !state.isSaving,
              !state.isDeleting else { return }
        state.pendingIdentification = nil
        state.failureKey = nil
        state.identificationFailureStage = nil
        startEditingDraft(
            VehicleProfile(
                vin: "",
                obdIdentifier: nil,
                name: "",
                manufacturer: "",
                engineModel: "",
                isDefault: false
            ),
            phase: .registering,
            origin: .garageManual,
            in: &state
        )
    }

    /// 進行中の未登録接続識別情報を引き継いで途中登録を開始します。
    ///
    /// 責務: 保持中の未登録接続識別情報がある場合のみ、それを初期値にした途中登録セッションを開始します。
    /// - Parameter state: 更新する車両管理状態。
    private func beginUnregisteredConnectionRegistration(in state: inout VehicleManagementState) {
        guard [.idle, .readyToConnect, .loading].contains(state.phase),
              !state.isSaving,
              !state.isDeleting,
              let snapshot = state.activeUnregisteredIdentification else { return }
        state.pendingIdentification = nil
        state.failureKey = nil
        state.identificationFailureStage = nil
        startEditingDraft(
            makeDraft(from: snapshot),
            phase: .registering,
            origin: .unregisteredConnection,
            in: &state
        )
    }

    /// 指定車両のプロフィール編集を開始します。
    ///
    /// 責務: 登録一覧から指定 ID の車両1件を編集状態へ設定します。
    /// - Parameters:
    ///   - id: 編集対象のアプリ内車両 ID。
    ///   - state: 更新する車両管理状態。
    private func beginEditing(_ id: VehicleID, in state: inout VehicleManagementState) {
        guard [.idle, .readyToConnect, .loading].contains(state.phase),
              !state.isSaving,
              !state.isDeleting,
              let vehicle = state.vehicles.first(where: { $0.id == id }) else { return }
        startEditingDraft(vehicle, phase: .editing, origin: nil, in: &state)
    }

    /// 選択された画像データを検証して編集中プロフィールへ反映します。
    ///
    /// 責務: 空データや上限超過データ時は `editorFailureKey` のみを設定し、有効データ時は写真と `photoRevision` を更新します。
    /// - Parameters:
    ///   - data: 写真ライブラリ等から取得した画像データ。
    ///   - state: 更新する車両管理状態。
    private func selectEditingPhotoData(_ data: Data, in state: inout VehicleManagementState) {
        guard state.editingVehicle != nil, !state.isPersistenceBusy else { return }
        guard Self.isValidPhotoData(data) else {
            state.editorFailureKey = "garage.error.photo"
            return
        }
        state.editingVehicle?.photoData = data
        state.photoRevision &+= 1
        state.editorFailureKey = nil
    }

    /// 車両写真データが空でなく許容容量内であるかを判定します。
    ///
    /// 責務: 取得失敗による空データや極端に巨大な画像を保存対象から除外する境界判定を提供します。
    /// - Parameter data: 判定対象の画像データ。
    /// - Returns: 採用可能なサイズの場合は `true`。
    static func isValidPhotoData(_ data: Data) -> Bool {
        !data.isEmpty && data.count <= maximumPhotoByteCount
    }

    /// 編集中プロフィールの写真を削除し、エディタ側へ差分を通知します。
    ///
    /// 責務: `editingVehicle.photoData` を破棄し、`photoRevision` を進めて同一写真の再選択も反映可能にします。
    /// - Parameter state: 更新する車両管理状態。
    private func removeEditingPhoto(in state: inout VehicleManagementState) {
        guard state.editingVehicle != nil else { return }
        state.editingVehicle?.photoData = nil
        state.photoRevision &+= 1
        state.editorFailureKey = nil
    }

    /// 識別確認や登録・編集の一時状態を消去して操作待ちへ戻します。
    ///
    /// 責務: 保持中の識別観測・編集ドラフト・セッション ID・接続終端を解放し、未登録接続確定時のみ接続車両も消去します。
    /// - Parameters:
    ///   - state: 更新する車両管理状態。
    ///   - clearsConnectionVehicle: 接続対象車両も併せて消去する場合は `true`。
    private func clearConnectionIdentification(
        in state: inout VehicleManagementState,
        clearsConnectionVehicle: Bool
    ) {
        state.pendingIdentification = nil
        state.editingVehicle = nil
        state.editingSessionID = nil
        state.registrationOrigin = nil
        state.isSaving = false
        state.editorFailureKey = nil
        state.failureKey = nil
        state.identificationFailureStage = nil
        state.connectionEndpoint = nil
        if clearsConnectionVehicle {
            state.connectionVehicle = nil
        }
        state.phase = .idle
    }

    /// 編集ドラフトと編集セッション ID・エラー状態を統一初期化します。
    ///
    /// 責務: すべての新規登録・既存編集開始で `editingSessionID` 発番と失敗状態初期化を漏れなく揃えます。
    private func startEditingDraft(
        _ vehicle: VehicleProfile,
        phase: VehicleManagementState.Phase,
        origin: VehicleManagementState.RegistrationOrigin?,
        in state: inout VehicleManagementState
    ) {
        state.editingVehicle = vehicle
        state.editingSessionID = UUID()
        state.registrationOrigin = origin
        state.editorFailureKey = nil
        state.isSaving = false
        state.photoRevision &+= 1
        state.phase = phase
    }

    /// OBD 識別スナップショットから編集初期プロフィールを生成します。
    ///
    /// 責務: 観測した VIN・OBD 識別子・メーカー・エンジン型式を新規登録用ドラフトへ写します。
    private func makeDraft(from snapshot: VehicleIdentificationSnapshot) -> VehicleProfile {
        let manufacturer = snapshot.fields.first(where: { $0.id == "manufacturer" })?.value ?? ""
        let engineModel = snapshot.fields.first(where: { $0.id == "engineModel" })?.value ?? ""
        return VehicleProfile(
            vin: snapshot.vin ?? "",
            obdIdentifier: snapshot.obdIdentifier,
            name: manufacturer.isEmpty ? "" : manufacturer,
            manufacturer: manufacturer,
            engineModel: engineModel,
            isDefault: false
        )
    }
}
