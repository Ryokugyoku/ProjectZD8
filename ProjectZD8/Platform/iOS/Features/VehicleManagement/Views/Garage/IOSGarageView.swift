#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone で登録車両の一覧・サマリー・新規追加・編集・PID 設定導線を表示します。
struct IOSGarageView<WarningHeader: View>: View {
    /// 親 View から引き継ぐ現在のロケールです。
    @Environment(\.locale) private var locale
    /// 削除確認中の車両です。
    @State private var deletionCandidate: VehicleProfile? = nil
    /// 独自 PID 探索・数式ラボシートの表示状態です。
    @State private var isPIDExplorerPresented = false
    /// Application が公開する車両管理状態です。
    let state: VehicleManagementState
    /// 車両管理操作の通知先です。
    let send: (VehicleManagementAction) -> Void
    /// 指定車両の全体解析ハブを開くコールバックです。
    let onOpenAnalysisHub: (VehicleID) -> Void
    /// 実験的／検証 PID を PID 設定一覧へ表示するかどうかです。
    let showsExperimentalPIDs: Bool
    /// 現在接続または走行記録が進行中かどうかです。
    let isConnectionActive: Bool
    /// 実験的／検証 PID 表示設定の変更を通知するクロージャです。
    let changeShowsExperimentalPIDs: (Bool) -> Void
    /// 独自 PID 探索・数式ラボ・コミュニティ共有モデルです。
    let pidExplorer: PIDExplorerModel?
    /// 探索画面のセッション Hex 抽出で参照可能な接続セッション一覧です。
    let availableSessions: [ConnectionSession]
    /// スクロール領域先頭に差し込む警告ヘッダーです。
    private let warningHeader: WarningHeader

    /// 車両管理状態、実験 PID・接続状態の中継引数、警告ヘッダーを指定して iOS Garage 画面を生成します。
    ///
    /// 責務: AppShell から渡される車両管理状態・PID 設定シート向け引数・警告ヘッダースロットを受け取ります。
    /// - Parameters:
    ///   - state: 車両管理状態。
    ///   - send: 車両管理操作の通知先。
    ///   - onOpenAnalysisHub: 指定車両の全体解析ハブを開くコールバック。
    ///   - showsExperimentalPIDs: 実験的／検証 PID を PID 設定一覧へ表示するかどうか。
    ///   - isConnectionActive: 現在接続または走行記録が進行中かどうか。
    ///   - changeShowsExperimentalPIDs: 実験的／検証 PID 表示設定の変更通知クロージャ。
    ///   - pidExplorer: 独自 PID 探索・数式ラボ・コミュニティ共有モデル。
    ///   - availableSessions: 探索画面で参照可能な接続セッション一覧。
    ///   - warningHeader: スクロール先頭に差し込む警告カード群。
    init(
        state: VehicleManagementState,
        send: @escaping (VehicleManagementAction) -> Void,
        onOpenAnalysisHub: @escaping (VehicleID) -> Void,
        showsExperimentalPIDs: Bool = false,
        isConnectionActive: Bool = false,
        changeShowsExperimentalPIDs: @escaping (Bool) -> Void = { _ in },
        pidExplorer: PIDExplorerModel? = nil,
        availableSessions: [ConnectionSession] = [],
        @ViewBuilder warningHeader: () -> WarningHeader
    ) {
        self.state = state
        self.send = send
        self.onOpenAnalysisHub = onOpenAnalysisHub
        self.showsExperimentalPIDs = showsExperimentalPIDs
        self.isConnectionActive = isConnectionActive
        self.changeShowsExperimentalPIDs = changeShowsExperimentalPIDs
        self.pidExplorer = pidExplorer
        self.availableSessions = availableSessions
        self.warningHeader = warningHeader()
    }

    /// 登録車両一覧を表示します。
    ///
    /// 責務: 一覧表示、ツールバー導線、PID 設定シート、削除確認を統括します。
    var body: some View {
        garageContent
    }

    /// 車両一覧のメインスクロール画面です。
    private var garageContent: some View {
        let summaryMetrics = GaragePresentationContent.summaryMetrics(
            vehicles: state.vehicles,
            activityByVehicleID: state.activityByVehicleID
        )
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                warningHeader
                IOSGarageStatusBanner(state: state, send: send)
                IOSGarageSummarySection(metrics: summaryMetrics)
                vehicleListSection
            }
            .padding(.horizontal, DesignSpacingTokens.margin)
            .padding(.top, DesignSpacingTokens.sm)
            .padding(.bottom, DesignSpacingTokens.xl)
        }
        .background(DesignColorTokens.backgroundGrouped.ignoresSafeArea())
        .scrollIndicators(.hidden)
        .refreshable { send(.refreshRequested) }
        .navigationTitle("garage.title")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            garageToolbar
        }
        .accessibilityIdentifier("ios-garage-screen")
        .sheet(isPresented: pidSettingsBinding) {
            pidSettingsSheetContent
        }
        .onChange(of: state.pidSettingsVehicleID) { _, newValue in
            if newValue == nil { isPIDExplorerPresented = false }
        }
        .alert(
            "garage.delete.title",
            isPresented: deletionAlertBinding,
            presenting: deletionCandidate
        ) { vehicle in
            Button("garage.delete.action", role: .destructive) {
                deletionCandidate = nil
                send(.vehicleDeleted(vehicle.id))
            }
            Button("garage.cancel", role: .cancel) {
                deletionCandidate = nil
            }
        } message: { _ in
            Text("garage.delete.message")
        }
    }

    /// 読込中・空状態・車両カード群を切り替える一覧本体です。
    @ViewBuilder
    private var vehicleListSection: some View {
        if state.vehicles.isEmpty, state.phase == .loading {
            ProgressView("garage.status.loading")
                .controlSize(.large)
                .frame(maxWidth: .infinity)
                .padding(.vertical, DesignSpacingTokens.xl)
                .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        } else if state.vehicles.isEmpty {
            ContentUnavailableView(
                "garage.empty.title",
                systemImage: "car.side",
                description: Text("garage.empty.description")
            )
            .frame(maxWidth: .infinity, minHeight: 220)
            .padding(DesignSpacingTokens.lg)
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        } else {
            LazyVStack(spacing: DesignSpacingTokens.md) {
                ForEach(state.vehicles) { vehicle in
                    IOSGarageVehicleCard(
                        vehicle: vehicle,
                        activity: state.activityByVehicleID[vehicle.id] ?? VehicleActivitySummary(),
                        specialModelCode: state.specialPIDModelCodeByVehicleID[vehicle.id],
                        send: send,
                        onDelete: { deletionCandidate = $0 },
                        onOpenAnalysisHub: { onOpenAnalysisHub($0.id) }
                    )
                }
            }
        }
    }

    /// ナビゲーションバー右上の同期・車両追加アクション群です。
    @ToolbarContentBuilder
    private var garageToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                send(.refreshRequested)
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .accessibilityLabel("garage.refresh")

            Button {
                send(.manualRegistrationRequested)
            } label: {
                Label("garage.add_vehicle", systemImage: "plus")
            }
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("ios-garage-add")
        }
    }

    /// PID 設定シートの表示バインディングです。
    private var pidSettingsBinding: Binding<Bool> {
        Binding(
            get: { state.pidSettingsVehicleID != nil },
            set: { if !$0 { send(.pidSettingsClosed) } }
        )
    }

    /// PID 設定シート本体と独自 PID 探索シートへの遷移配線です。
    private var pidSettingsSheetContent: some View {
        IOSVehiclePIDSettingsView(
            items: state.pidSelectionItems,
            send: send,
            vehicleID: state.pidSettingsVehicleID,
            metricPreferences: state.metricPreferenceMap,
            isReprobingPIDs: state.isReprobingPIDs,
            pidReprobeErrorKey: state.pidReprobeErrorKey,
            pidReprobeNoticeKey: state.pidReprobeNoticeKey,
            showsExperimentalPIDs: showsExperimentalPIDs,
            isConnectionActive: isConnectionActive,
            changeShowsExperimentalPIDs: changeShowsExperimentalPIDs,
            collectsExperimentalPIDs: selectedPIDSettingsVehicleCollectsExperimentalPIDs,
            changeCollectsExperimentalPIDs: { isEnabled, completion in
                updateExperimentalCollection(isEnabled: isEnabled, completion: completion)
            },
            onOpenPIDExplorer: pidExplorer.map { explorer in
                { openPIDExplorer(with: explorer) }
            }
        )
        .environment(\.locale, locale)
        .sheet(isPresented: $isPIDExplorerPresented) {
            pidExplorerSheetContent
        }
    }

    /// 独自 PID 探索シートの本体です。
    @ViewBuilder
    private var pidExplorerSheetContent: some View {
        if let pidExplorer {
            NavigationStack {
                IOSPIDExplorerView(
                    model: pidExplorer,
                    availableSessions: availableSessions,
                    onClose: { isPIDExplorerPresented = false }
                )
            }
            .environment(\.locale, locale)
        }
    }

    /// 対象車両コンテキストを同期した上で独自 PID 探索シートを表示します。
    ///
    /// 責務: 設定シートの対象車両 ID と型式コードを `PIDExplorerModel` へ通知してから探索画面を開きます。
    /// - Parameter explorer: 接続先の独自 PID 探索モデル。
    private func openPIDExplorer(with explorer: PIDExplorerModel) {
        let vehicleID = state.pidSettingsVehicleID
        let vehicle = vehicleID.flatMap { id in state.vehicles.first(where: { $0.id == id }) }
        let modelCode = VehicleConnectionMatchingPolicy().vehicleModelCode(vehicle: vehicle)
            ?? vehicleID.flatMap { state.specialPIDModelCodeByVehicleID[$0] }
        explorer.send(.vehicleContextChanged(vehicleID: vehicleID, modelCode: modelCode))
        isPIDExplorerPresented = true
    }

    /// PID 設定シートの対象車両が実験的 PID の裏収集を有効にしているかを返します。
    private var selectedPIDSettingsVehicleCollectsExperimentalPIDs: Bool {
        guard let vehicleID = state.pidSettingsVehicleID else { return false }
        return state.vehicles.first(where: { $0.id == vehicleID })?.collectsExperimentalPIDs ?? false
    }

    /// 対象車両の収集モード変更を `VehicleManagementAction.experimentalCollectionUpdated` として送出します。
    ///
    /// 責務: 対象車両が特定できない場合はサイレント成功を防ぎ失敗結果を返します。
    /// - Parameters:
    ///   - isEnabled: 探索・収集モード（実験的 PID 収集）を有効にする場合は `true`。
    ///   - completion: 永続化結果を受け取るコールバック。
    private func updateExperimentalCollection(
        isEnabled: Bool,
        completion: @escaping @MainActor (Result<VehicleProfile, any Error>) -> Void
    ) {
        guard let vehicleID = state.pidSettingsVehicleID else {
            completion(.failure(VehicleAnalysisPreferencesUpdateError.vehicleNotFound))
            return
        }
        send(.experimentalCollectionUpdated(
            vehicleID: vehicleID,
            isEnabled: isEnabled,
            completion: completion
        ))
    }

    /// 削除確認アラートの表示バインディングです。
    private var deletionAlertBinding: Binding<Bool> {
        Binding(
            get: { deletionCandidate != nil },
            set: { if !$0 { deletionCandidate = nil } }
        )
    }
}

extension IOSGarageView where WarningHeader == EmptyView {
    /// 警告ヘッダーを省略して iOS Garage 画面を生成する互換イニシャライザです。
    ///
    /// 責務: 既存呼び出し元向けに警告ヘッダーを `EmptyView` として主イニシャライザへ委譲します。
    /// - Parameters:
    ///   - state: 車両管理状態。
    ///   - send: 車両管理操作の通知先。
    ///   - onOpenAnalysisHub: 指定車両の全体解析ハブを開くコールバック。
    ///   - showsExperimentalPIDs: 実験的／検証 PID を PID 設定一覧へ表示するかどうか。
    ///   - isConnectionActive: 現在接続または走行記録が進行中かどうか。
    ///   - changeShowsExperimentalPIDs: 実験的／検証 PID 表示設定の変更通知クロージャ。
    ///   - pidExplorer: 独自 PID 探索・数式ラボ・コミュニティ共有モデル。
    ///   - availableSessions: 探索画面で参照可能な接続セッション一覧。
    init(
        state: VehicleManagementState,
        send: @escaping (VehicleManagementAction) -> Void,
        onOpenAnalysisHub: @escaping (VehicleID) -> Void,
        showsExperimentalPIDs: Bool = false,
        isConnectionActive: Bool = false,
        changeShowsExperimentalPIDs: @escaping (Bool) -> Void = { _ in },
        pidExplorer: PIDExplorerModel? = nil,
        availableSessions: [ConnectionSession] = []
    ) {
        self.init(
            state: state,
            send: send,
            onOpenAnalysisHub: onOpenAnalysisHub,
            showsExperimentalPIDs: showsExperimentalPIDs,
            isConnectionActive: isConnectionActive,
            changeShowsExperimentalPIDs: changeShowsExperimentalPIDs,
            pidExplorer: pidExplorer,
            availableSessions: availableSessions,
            warningHeader: { EmptyView() }
        )
    }
}
#endif
