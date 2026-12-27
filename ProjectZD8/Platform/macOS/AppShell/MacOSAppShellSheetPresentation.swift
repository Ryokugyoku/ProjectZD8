#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS シェルの上に出す PID 設定シートおよび独自 PID 探索シートを接続する修飾子です。
///
/// サイドバー遷移先に関わらず AppShell ルート階層から単一ソースでシートを提示し、
/// `MacOSPIDSettingsExplorerSheetTransition` によって連続シート競合の回避と往復復帰を制御します。
struct MacOSAppShellSheetPresentation: ViewModifier {
    /// PID 設定シートと独自 PID 探索シート間の逐次遷移状態です。
    @State private var transition = MacOSPIDSettingsExplorerSheetTransition()

    /// 独自 PID 探索・数式ラボシートの表示状態です。
    @State private var isPIDExplorerPresented = false

    /// PID 設定対象と登録車両状態を提供する車両管理モデルです。
    let vehicleManagementModel: VehicleManagementModel

    /// 実験的 PID 表示設定を提供するアカウント設定モデルです。
    let accountSettingsModel: AccountSettingsModel

    /// 接続および走行記録の進行状態を提供するライブテレメトリモデルです。
    let liveTelemetryModel: LiveTelemetryModel

    /// 独自 PID 探索のセッション Hex 抽出で参照する接続セッション履歴モデルです。
    let connectionHistoryModel: ConnectionHistoryModel

    /// 独自 PID 探索・数式ラボ・コミュニティ共有のモデルです。未配線時は `nil`。
    let pidExplorerModel: PIDExplorerModel?

    /// AppShell で選択中の車両 ID です。
    let selectedVehicleID: VehicleID?

    /// Authentication が管理するアカウント削除の現在段階です。
    let accountDeletionPhase: AccountDeletionPhase

    /// Authentication が保持する直近のアカウント削除失敗です。
    let accountDeletionFailure: AccountDeletionFailure?

    /// アカウント削除の型付き操作を Authentication へ通知します。
    let sendAuthenticationAction: (AuthenticationAction) -> Void

    /// モーダル内容へ適用する言語のロケール識別子です。
    let localeIdentifier: String

    /// モーダル内容へ適用する外観設定です。
    var appearance: SettingsAppearance = .system

    /// PID 設定シートおよび独自 PID 探索シートを階層分離して接続した表示を返します。
    ///
    /// 責務: AppShell ルートへ PID 設定と独自 PID 探索のシートを接続し、アカウント削除時の安全閉鎖を担保します。
    /// - Parameter content: シートを重ねる表示。
    /// - Returns: シートを接続した表示。
    func body(content: Content) -> some View {
        content
            .sheet(isPresented: pidSettingsBinding, onDismiss: handlePIDSettingsDismiss) {
                pidSettingsSheetContent
            }
            .background {
                Color.clear
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .sheet(isPresented: $isPIDExplorerPresented, onDismiss: handlePIDExplorerDismiss) {
                        pidExplorerSheetContent
                    }
            }
            .overlay {
                applyLocaleAndAppearance(
                    MacOSAccountDeletionFlowView(
                        phase: accountDeletionPhase,
                        failure: accountDeletionFailure,
                        send: sendAuthenticationAction
                    )
                )
            }
            .onChange(of: accountDeletionPhase) { _, newPhase in
                if newPhase != .idle {
                    isPIDExplorerPresented = false
                }
            }
    }

    /// PID 設定シートの表示バインディングです。
    private var pidSettingsBinding: Binding<Bool> {
        Binding(
            get: {
                MacOSPIDSettingsExplorerSheetTransition.isPIDSettingsSheetPresented(
                    pidSettingsVehicleID: vehicleManagementModel.state.pidSettingsVehicleID,
                    vehicles: vehicleManagementModel.state.vehicles,
                    accountDeletionPhase: accountDeletionPhase
                )
            },
            set: { isPresented in
                if transition.shouldClosePIDSettingsInteractively(isPresented: isPresented) {
                    vehicleManagementModel.send(.pidSettingsClosed)
                }
            }
        )
    }

    /// 現在 PID 設定シートを開いている対象車両の実験的 PID 収集フラグです。
    private var collectsExperimentalPIDsForActiveSheet: Bool {
        vehicleManagementModel.state.vehicles
            .first(where: { $0.id == vehicleManagementModel.state.pidSettingsVehicleID })?
            .collectsExperimentalPIDs ?? false
    }

    /// 現在表示中の PID 設定シート本体を構築します。
    private var pidSettingsSheetContent: some View {
        applyLocaleAndAppearance(
            MacOSVehiclePIDSettingsView(
                items: vehicleManagementModel.state.pidSelectionItems,
                send: vehicleManagementModel.send,
                vehicleID: vehicleManagementModel.state.pidSettingsVehicleID,
                metricPreferences: vehicleManagementModel.state.metricPreferenceMap,
                isReprobingPIDs: vehicleManagementModel.state.isReprobingPIDs,
                pidReprobeErrorKey: vehicleManagementModel.state.pidReprobeErrorKey,
                pidReprobeNoticeKey: vehicleManagementModel.state.pidReprobeNoticeKey,
                showsExperimentalPIDs: accountSettingsModel.settings.showsExperimentalPIDs,
                collectsExperimentalPIDs: collectsExperimentalPIDsForActiveSheet,
                isConnectionActive: liveTelemetryModel.state.isConnectionActive,
                changeShowsExperimentalPIDs: { accountSettingsModel.send(.showsExperimentalPIDsChanged($0)) },
                onExperimentalCollectionChanged: handleExperimentalCollectionChange,
                onOpenPIDExplorer: pidExplorerModel.map { explorer in
                    { openPIDExplorer(using: explorer) }
                }
            )
        )
    }

    /// 独自 PID 探索・数式ラボ（Screen #28）シート本体を構築します。
    @ViewBuilder
    private var pidExplorerSheetContent: some View {
        if let pidExplorerModel {
            applyLocaleAndAppearance(
                MacOSPIDExplorerView(
                    state: pidExplorerModel.state,
                    availableSessions: connectionHistoryModel.state.sessions,
                    onClose: { isPIDExplorerPresented = false },
                    send: pidExplorerModel.send
                )
                .frame(
                    minWidth: MacOSVehicleManagementMetrics.pidExplorerSheetMinWidth,
                    idealWidth: MacOSVehicleManagementMetrics.pidExplorerSheetIdealWidth,
                    maxWidth: MacOSVehicleManagementMetrics.pidExplorerSheetMaxWidth,
                    minHeight: MacOSVehicleManagementMetrics.pidExplorerSheetMinHeight,
                    idealHeight: MacOSVehicleManagementMetrics.pidExplorerSheetIdealHeight,
                    maxHeight: MacOSVehicleManagementMetrics.pidExplorerSheetMaxHeight
                )
            )
        }
    }

    /// 指定したシート表示へ現在のロケールと外観設定を一貫して適用します。
    ///
    /// 責務: ロケール環境値と `SettingsAppearance` に応じたカラースキームを全シートへ共通適用します。
    /// - Parameter sheetContent: ロケールと外観を適用するシート表示。
    /// - Returns: ロケールと外観設定を適用済みの表示。
    @ViewBuilder
    private func applyLocaleAndAppearance<SheetContent: View>(_ sheetContent: SheetContent) -> some View {
        let localized = sheetContent.environment(\.locale, Locale(identifier: localeIdentifier))
        switch appearance {
        case .system:
            localized
        case .light:
            localized.preferredColorScheme(.light)
        case .dark:
            localized.preferredColorScheme(.dark)
        }
    }

    /// 対象車両のコンテキストを同期した上で独自 PID 探索・数式ラボシートへの逐次遷移を開始します。
    ///
    /// 責務: 対象車両の ID と型式コードを `PIDExplorerModel` へ通知し、PID 設定シート閉鎖後に探索シートを開きます。
    /// - Parameter explorer: 接続先の独自 PID 探索モデル。
    private func openPIDExplorer(using explorer: PIDExplorerModel) {
        let context = MacOSPIDSettingsExplorerSheetTransition.explorerVehicleContext(
            pidSettingsVehicleID: vehicleManagementModel.state.pidSettingsVehicleID,
            fallbackSelectedVehicleID: selectedVehicleID,
            vehicles: vehicleManagementModel.state.vehicles,
            specialPIDModelCodeByVehicleID: vehicleManagementModel.state.specialPIDModelCodeByVehicleID
        )
        explorer.send(.vehicleContextChanged(
            vehicleID: context.vehicleID,
            modelCode: context.modelCode
        ))
        let outcome = transition.beginOpeningPIDExplorer(
            pidSettingsVehicleID: vehicleManagementModel.state.pidSettingsVehicleID
        )
        if outcome.shouldClosePIDSettings {
            vehicleManagementModel.send(.pidSettingsClosed)
        } else if outcome.shouldPresentExplorerImmediately {
            isPIDExplorerPresented = true
        }
    }

    /// PID 設定シートの閉鎖完了後に、探索画面への遷移予約があれば独自 PID 探索シートを開きます。
    ///
    /// 責務: AppKit の連続シート競合を避けつつ、退避閉鎖完了時のみ探索シートを提示します。
    private func handlePIDSettingsDismiss() {
        if transition.handlePIDSettingsDismiss(accountDeletionPhase: accountDeletionPhase) {
            isPIDExplorerPresented = true
        }
    }

    /// 独自 PID 探索シートの閉鎖完了後に、元の対象車両の PID 設定シートへ復帰します。
    ///
    /// 責務: 閉じるボタンおよび Esc 等による閉鎖の双方で復帰先車両の実在を検証し、安全な場合のみ再表示を要求します。
    private func handlePIDExplorerDismiss() {
        let outcome = transition.handlePIDExplorerDismiss(
            vehicles: vehicleManagementModel.state.vehicles,
            accountDeletionPhase: accountDeletionPhase
        )
        if let restoreVehicleID = outcome.vehicleIDToRestorePIDSettings {
            vehicleManagementModel.send(.pidSettingsRequested(restoreVehicleID))
        }
    }

    /// PID 設定シートから実験的 PID 収集モードの切替を Application へ送出します。
    ///
    /// 責務: 対象車両が特定できている場合のみ `experimentalCollectionUpdated` を送出し、未特定時は失敗結果を返します。
    /// - Parameters:
    ///   - isEnabled: 探索・収集モードを有効にする場合は `true`。
    ///   - completion: 永続化結果を受け取る完了コールバック。
    private func handleExperimentalCollectionChange(
        isEnabled: Bool,
        completion: @escaping @MainActor (Result<VehicleProfile, any Error>) -> Void
    ) {
        guard let vehicleID = vehicleManagementModel.state.pidSettingsVehicleID else {
            completion(.failure(VehicleAnalysisPreferencesUpdateError.vehicleNotFound))
            return
        }
        vehicleManagementModel.send(.experimentalCollectionUpdated(
            vehicleID: vehicleID,
            isEnabled: isEnabled,
            completion: completion
        ))
    }
}
#endif
