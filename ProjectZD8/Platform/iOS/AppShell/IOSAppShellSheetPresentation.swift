#if os(iOS)
import SwiftUI

/// iOSシェルの上に出すシートおよびフルスクリーンモーダル(車両登録・編集、車両を特定できなかったログの紐付け、記録開始方法の選択)を接続する修飾子です。
///
/// 表示の要否はそれぞれのモデルの状態だけで決まり、この型は表示状態の Binding とモーダル内容の接続だけを行います。
struct IOSAppShellSheetPresentation: ViewModifier {
    /// 車両を特定できなかったログの警告と紐付けを提供するモデルです。
    let vehicleUnknownSessionModel: VehicleUnknownSessionModel

    /// 紐付け先の候補および登録・編集対象を提供する車両管理モデルです。
    let vehicleManagementModel: VehicleManagementModel

    /// 自動記録設定と記録開始方法の選択画面の状態を提供するモデルです。
    let automaticRecordingModel: AutomaticRecordingPreferenceModel

    /// モーダル内容へ適用する言語のロケール識別子です。
    let localeIdentifier: String

    /// モーダル内容へ適用する外観設定です。
    var appearance: SettingsAppearance = .system

    /// シートとフルスクリーンモーダルを接続した表示を返します。
    ///
    /// 責務: 車両登録・編集モーダル、紐付け画面、選択画面を、それぞれの表示状態と外観・ロケールに結び付けます。
    /// - Parameter content: モーダルを重ねる表示。
    /// - Returns: モーダルを接続した表示。
    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: vehicleEditorBinding, onDismiss: handleVehicleEditorDismiss) {
                vehicleEditorCoverContent
            }
            .sheet(isPresented: vehicleUnknownSessionAssignmentBinding, onDismiss: handleAssignmentSheetDismiss) {
                IOSVehicleUnknownSessionAssignmentView(
                    state: vehicleUnknownSessionModel.assignment,
                    vehicles: vehicleManagementModel.state.vehicles,
                    send: vehicleUnknownSessionModel.send
                )
                .environment(\.locale, Locale(identifier: localeIdentifier))
            }
            .sheet(isPresented: automaticRecordingChoicePromptBinding) {
                IOSAutomaticRecordingChoiceView { automaticRecordingModel.send(.promptChoiceSelected($0)) }
                    .environment(\.locale, Locale(identifier: localeIdentifier))
            }
    }

    /// 車両登録・編集フルスクリーンモーダルの表示状態です。
    ///
    /// 閉じる操作は `IOSVehicleEditorView` 内のキャンセル確定または保存成功の状態遷移に委ねるため、書き込みは無視します。
    private var vehicleEditorBinding: Binding<Bool> {
        Binding(
            get: { IOSVehicleEditorPresentation.isPresented(state: vehicleManagementModel.state) },
            set: { _ in }
        )
    }

    /// 外観およびロケール設定を適用した車両登録・編集フルスクリーンモーダル本体です。
    @ViewBuilder
    private var vehicleEditorCoverContent: some View {
        let baseCover = NavigationStack {
            if let vehicle = vehicleManagementModel.state.editingVehicle {
                IOSVehicleEditorView(
                    vehicle: vehicle,
                    editingSessionID: vehicleManagementModel.state.editingSessionID,
                    photoRevision: vehicleManagementModel.state.photoRevision,
                    specificationLookup: vehicleManagementModel.state.specificationLookup,
                    isSaving: vehicleManagementModel.state.isSaving,
                    isRegistration: vehicleManagementModel.state.phase == .registering,
                    registrationOrigin: vehicleManagementModel.state.registrationOrigin,
                    editorFailureKey: vehicleManagementModel.state.editorFailureKey,
                    send: vehicleManagementModel.send
                )
            }
        }
        .environment(\.locale, Locale(identifier: localeIdentifier))

        switch appearance {
        case .system:
            baseCover
        case .light:
            baseCover.preferredColorScheme(.light)
        case .dark:
            baseCover.preferredColorScheme(.dark)
        }
    }

    /// 車両を特定できなかったログの紐付け画面の表示状態です。
    ///
    /// スワイプで閉じた時は、通常表示中の操作としてモデルへ通知し、車両登録への一時退避中は選択状態を保持します。
    private var vehicleUnknownSessionAssignmentBinding: Binding<Bool> {
        Binding(
            get: { vehicleUnknownSessionModel.assignment.isPresented },
            set: { isPresented in
                if IOSVehicleUnknownAssignmentSheetTransition.shouldDismissAssignmentInteractively(
                    isPresented: isPresented,
                    registrationFlowPhase: vehicleUnknownSessionModel.assignment.registrationFlowPhase
                ) {
                    vehicleUnknownSessionModel.send(.assignmentDismissed)
                }
            }
        )
    }

    /// 記録開始方法の選択画面の表示状態です。
    ///
    /// 選択せずに閉じる経路は持たないため、書き込みは無視し、表示済みになった時だけ閉じます。
    private var automaticRecordingChoicePromptBinding: Binding<Bool> {
        Binding(
            get: { automaticRecordingModel.state.isChoicePromptPresented },
            set: { _ in }
        )
    }

    /// 車両登録・編集モーダルが閉じた時に、紐付け画面からの一時退避中であれば完了復帰を通知します。
    ///
    /// 責務: 紐付け画面からの車両登録完了またはキャンセル時に、最新車両一覧を渡して紐付け画面へ復帰させます。
    private func handleVehicleEditorDismiss() {
        guard IOSVehicleUnknownAssignmentSheetTransition.onVehicleEditorDismiss(
            registrationFlowPhase: vehicleUnknownSessionModel.assignment.registrationFlowPhase
        ) else { return }
        vehicleUnknownSessionModel.send(
            .vehicleRegistrationFinished(vehicles: vehicleManagementModel.state.vehicles)
        )
    }

    /// 車両不明ログの紐付けシートが閉じた時に、車両登録への退避中であれば新規車両登録モーダルを開きます。
    ///
    /// 責務: シート閉鎖完了後に手動新規登録を開始し、開始成否に応じた状態遷移アクションを紐付けモデルへ通知します。
    private func handleAssignmentSheetDismiss() {
        guard IOSVehicleUnknownAssignmentSheetTransition.onAssignmentSheetDismiss(
            registrationFlowPhase: vehicleUnknownSessionModel.assignment.registrationFlowPhase
        ) else { return }
        vehicleManagementModel.send(.manualRegistrationRequested)
        let action = IOSVehicleUnknownAssignmentSheetTransition.resolveEditorStart(
            isEditorPresented: IOSVehicleEditorPresentation.isPresented(state: vehicleManagementModel.state),
            vehicles: vehicleManagementModel.state.vehicles
        )
        vehicleUnknownSessionModel.send(action)
    }
}
#endif
