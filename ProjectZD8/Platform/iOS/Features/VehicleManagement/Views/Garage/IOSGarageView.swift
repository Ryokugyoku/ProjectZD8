#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone で登録車両の一覧・サマリー・新規追加・編集・PID 設定導線を表示します。
struct IOSGarageView<WarningHeader: View>: View {
    /// 削除確認中の車両です。
    @State private var deletionCandidate: VehicleProfile? = nil
    /// Application が公開する車両管理状態です。
    let state: VehicleManagementState
    /// 車両管理操作の通知先です。
    let send: (VehicleManagementAction) -> Void
    /// 指定車両の全体解析ハブを開くコールバックです。
    let onOpenAnalysisHub: (VehicleID) -> Void
    /// 上部設定歯車ボタン押下時に設定シートを開くクロージャです。
    let openSettings: () -> Void
    /// スクロール領域先頭に差し込む警告ヘッダーです。
    private let warningHeader: WarningHeader

    /// 車両管理状態と警告ヘッダーを指定して iOS Garage 画面を生成します。
    ///
    /// 責務: AppShell から渡される車両管理状態・操作クロージャ・設定導線・警告ヘッダースロットを受け取ります。
    /// - Parameters:
    ///   - state: 車両管理状態。
    ///   - send: 車両管理操作の通知先。
    ///   - onOpenAnalysisHub: 指定車両の全体解析ハブを開くコールバック。
    ///   - openSettings: 上部設定歯車ボタン押下時に設定シートを開くクロージャ。
    ///   - warningHeader: スクロール先頭に差し込む警告カード群。
    init(
        state: VehicleManagementState,
        send: @escaping (VehicleManagementAction) -> Void,
        onOpenAnalysisHub: @escaping (VehicleID) -> Void,
        openSettings: @escaping () -> Void = {},
        @ViewBuilder warningHeader: () -> WarningHeader
    ) {
        self.state = state
        self.send = send
        self.onOpenAnalysisHub = onOpenAnalysisHub
        self.openSettings = openSettings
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

    /// ナビゲーションバー左上の設定導線と右上の同期・車両追加アクション群です。
    @ToolbarContentBuilder
    private var garageToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button(action: openSettings) {
                Image(systemName: "gearshape")
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .tint(DesignColorTokens.accentCyan)
            .accessibilityLabel(Text("ios.navigation.settings"))
            .accessibilityIdentifier("ios-garage-settings-button")
        }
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
    ///   - openSettings: 上部設定歯車ボタン押下時に設定シートを開くクロージャ。
    init(
        state: VehicleManagementState,
        send: @escaping (VehicleManagementAction) -> Void,
        onOpenAnalysisHub: @escaping (VehicleID) -> Void,
        openSettings: @escaping () -> Void = {}
    ) {
        self.init(
            state: state,
            send: send,
            onOpenAnalysisHub: onOpenAnalysisHub,
            openSettings: openSettings,
            warningHeader: { EmptyView() }
        )
    }
}
#endif
