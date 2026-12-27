#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS で 1 台の対応 PID を上部負荷サマリーバー＋5 系統サイドバー構成で設定します。
struct MacOSVehiclePIDSettingsView: View {
    /// Application が提供する対応 PID 選択一覧です。
    let items: [VehiclePIDSelectionItem]
    /// 車両管理操作の通知先です。
    let send: (VehicleManagementAction) -> Void
    /// 設定対象の車両 ID です。
    let vehicleID: VehicleID?
    /// 車両に保存されている同一 `canonicalMetricKey` の採用元辞書です。
    let metricPreferences: [String: OBDPIDRequest]
    /// 手動 PID 再探索の実行中フラグです。
    let isReprobingPIDs: Bool
    /// 手動再探索失敗時のシート内インラインバナーキーです。
    let pidReprobeErrorKey: String?
    /// 手動再探索完了時のシート内インラインバナーキーです。
    let pidReprobeNoticeKey: String?
    /// 実験的／検証 PID を一覧へ表示するかどうかです。
    let showsExperimentalPIDs: Bool
    /// 対象車両で実験的 PID を裏側で収集するかどうかです。
    let collectsExperimentalPIDs: Bool
    /// 接続または走行記録が進行中かどうかです。
    let isConnectionActive: Bool
    /// 実験的／検証 PID 表示設定の変更を通知するクロージャです。
    let changeShowsExperimentalPIDs: (Bool) -> Void
    /// 収集モード（通常走行／探索・収集）の変更を永続化するクロージャです。
    let onExperimentalCollectionChanged: (
        (Bool, @escaping @MainActor (Result<VehicleProfile, any Error>) -> Void) -> Void
    )?
    /// 独自PID探索・数式ラボ画面を開くクロージャです。
    let onOpenPIDExplorer: (() -> Void)?

    /// 名称または Service/PID を探す検索文字列です。
    @State private var query = ""
    /// 一覧へ適用する収集状態条件です。
    @State private var filter: VehiclePIDSelectionContent.FilterOption = .all
    /// サイドバーで現在選択中のカテゴリです。
    @State private var selectedCategory: VehiclePIDSettingsCategory = .classified(.engine)
    /// 収集モード保存処理の実行中フラグです。
    @State private var isSavingCollectionMode = false
    /// 収集モード保存失敗時のシート内インラインエラーキーです。
    @State private var collectionModeErrorKey: String?
    /// ローカライズ検索に追従する環境のロケールです。
    @Environment(\.locale) private var locale

    /// 既存呼び出し互換を保ちつつ 5 系統・重複・負荷・再探索設定を初期化します。
    ///
    /// 責務: AppShell / Garage からの追加状態とコールバックをデフォルト引数付きで受け取ります。
    init(
        items: [VehiclePIDSelectionItem],
        send: @escaping (VehicleManagementAction) -> Void,
        vehicleID: VehicleID? = nil,
        metricPreferences: [String: OBDPIDRequest] = [:],
        isReprobingPIDs: Bool = false,
        pidReprobeErrorKey: String? = nil,
        pidReprobeNoticeKey: String? = nil,
        showsExperimentalPIDs: Bool = false,
        collectsExperimentalPIDs: Bool = false,
        isConnectionActive: Bool = false,
        changeShowsExperimentalPIDs: @escaping (Bool) -> Void = { _ in },
        onExperimentalCollectionChanged: (
            (Bool, @escaping @MainActor (Result<VehicleProfile, any Error>) -> Void) -> Void
        )? = nil,
        onOpenPIDExplorer: (() -> Void)? = nil
    ) {
        self.items = items
        self.send = send
        self.vehicleID = vehicleID
        self.metricPreferences = metricPreferences
        self.isReprobingPIDs = isReprobingPIDs
        self.pidReprobeErrorKey = pidReprobeErrorKey
        self.pidReprobeNoticeKey = pidReprobeNoticeKey
        self.showsExperimentalPIDs = showsExperimentalPIDs
        self.collectsExperimentalPIDs = collectsExperimentalPIDs
        self.isConnectionActive = isConnectionActive
        self.changeShowsExperimentalPIDs = changeShowsExperimentalPIDs
        self.onExperimentalCollectionChanged = onExperimentalCollectionChanged
        self.onOpenPIDExplorer = onOpenPIDExplorer
    }

    /// 上部負荷サマリーバー、5 系統サイドバー、右側 PID 一覧を備えた設定シートを提供します。
    ///
    /// 責務: 検索・状態フィルタ・再探索・シート閉鎖時キャンセル送出を macOS シート構成で統括します。
    var body: some View {
        let loadIndicator = VehiclePIDSelectionContent.pollingLoadIndicator(
            from: items,
            preferences: metricPreferences,
            collectsExperimentalPIDs: collectsExperimentalPIDs
        )
        let sections = allCategorySections
        let resolvedCategory = MacOSVehiclePIDSettingsState.resolvedSelectedCategory(
            current: selectedCategory,
            in: sections
        )
        let selectedEntries = MacOSVehiclePIDSettingsState.entries(for: resolvedCategory, in: sections)
        let hasNoEntries = MacOSVehiclePIDSettingsState.hasNoMatchingEntries(in: sections)

        VStack(spacing: 0) {
            MacOSVehiclePIDSettingsHeaderBar(
                loadIndicator: loadIndicator,
                totalItemCount: items.count,
                vehicleID: vehicleID,
                isConnectionActive: isConnectionActive,
                isReprobingPIDs: isReprobingPIDs,
                pidReprobeErrorKey: pidReprobeErrorKey,
                pidReprobeNoticeKey: pidReprobeNoticeKey,
                filter: $filter,
                showsExperimentalPIDs: showsExperimentalPIDs,
                collectsExperimentalPIDs: collectsExperimentalPIDs,
                isSavingCollectionMode: isSavingCollectionMode,
                collectionModeErrorKey: collectionModeErrorKey,
                changeShowsExperimentalPIDs: changeShowsExperimentalPIDs,
                onExperimentalCollectionChanged: updateExperimentalCollection,
                send: send
            )
            if let onOpenPIDExplorer {
                pidExplorerHeaderStrip(action: onOpenPIDExplorer)
            }
            Rectangle()
                .fill(DesignColorTokens.separator)
                .frame(height: 1)
            workspaceSplit(
                sections: sections,
                resolvedCategory: resolvedCategory,
                selectedEntries: selectedEntries,
                hasNoEntries: hasNoEntries
            )
        }
        .frame(
            minWidth: MacOSVehicleManagementMetrics.pidSettingsSheetMinWidth,
            idealWidth: MacOSVehicleManagementMetrics.pidSettingsSheetIdealWidth,
            maxWidth: MacOSVehicleManagementMetrics.pidSettingsSheetMaxWidth,
            minHeight: MacOSVehicleManagementMetrics.pidSettingsSheetMinHeight,
            idealHeight: MacOSVehicleManagementMetrics.pidSettingsSheetIdealHeight,
            maxHeight: MacOSVehicleManagementMetrics.pidSettingsSheetMaxHeight
        )
        .background(DesignColorTokens.backgroundPrimary)
        .onDisappear {
            send(.cancelVehiclePIDReprobe)
        }
        .accessibilityIdentifier("macos-pid-settings-sheet")
    }

    /// 左側 5 系統サイドバーと右側 PID 一覧ペインを分割表示します。
    ///
    /// 責務: 1pt ヘアライン区切りで 5 系統ナビゲーションと詳細トグルリストを分離します。
    private func workspaceSplit(
        sections: [VehiclePIDCategorySection],
        resolvedCategory: VehiclePIDSettingsCategory,
        selectedEntries: [VehiclePIDSelectionEntry],
        hasNoEntries: Bool
    ) -> some View {
        let sidebarSelection = Binding<VehiclePIDSettingsCategory>(
            get: { resolvedCategory },
            set: { selectedCategory = $0 }
        )
        return HStack(spacing: 0) {
            MacOSVehiclePIDSettingsSidebar(
                items: MacOSVehiclePIDSettingsState.sidebarItems(from: sections),
                selectedCategory: sidebarSelection
            )
            Rectangle()
                .fill(DesignColorTokens.separator)
                .frame(width: 1)
            entryList(selectedEntries, hasNoEntries: hasNoEntries)
        }
    }

    /// 選択系統に属する PID エントリ一覧と空状態オーバーレイを描画します。
    ///
    /// 責務: グループ行と単独行を一覧表示し、一致 0 件時は空状態ビューを表示します。
    private func entryList(_ entries: [VehiclePIDSelectionEntry], hasNoEntries: Bool) -> some View {
        List(entries) { entry in
            switch entry {
            case let .canonicalGroup(group):
                MacOSVehiclePIDSettingsCanonicalGroupRow(
                    group: group,
                    vehicleID: vehicleID,
                    send: send
                )
            case let .single(item):
                MacOSVehiclePIDSettingsSingleRow(item: item, send: send)
            }
        }
        .overlay {
            if entries.isEmpty {
                ContentUnavailableView(
                    hasNoEntries && !query.isEmpty ? "garage.pid_settings.no_results" : "garage.pid_settings.empty",
                    systemImage: query.isEmpty ? "waveform.slash" : "magnifyingglass"
                )
            }
        }
        .searchable(text: $query, prompt: "garage.pid_settings.search")
    }

    /// ヘッダー下部に配置する独自PID探索・数式ラボへの導線バーです。
    ///
    /// 責務: 呼び出し元が導線クロージャを接続している場合のみ、探索・数式ラボ画面を開く操作ボタンを表示します。
    private func pidExplorerHeaderStrip(action: @escaping () -> Void) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Spacer(minLength: 0)
            Button(action: action) {
                Label(LocalizedStringKey("garage.pid_settings.open_explorer"), systemImage: "waveform.path.ecg")
            }
            .buttonStyle(.bordered)
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("macos-pid-settings-open-explorer-button")
        }
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.bottom, DesignSpacingTokens.md)
    }

    /// 環境 Locale に追従して 5 系統全カテゴリのエントリ一覧を構築します。
    private var allCategorySections: [VehiclePIDCategorySection] {
        VehiclePIDSelectionContent.categorizedSections(
            from: items,
            preferences: metricPreferences,
            filter: filter,
            query: query,
            showsExperimentalPIDs: showsExperimentalPIDs,
            includeEmptyCategories: true,
            localizedName: VehiclePIDSettingsPresentation.localizedNameResolver(for: locale)
        )
    }

    /// 探索・収集モードの切替保存を開始し、結果に応じてインラインエラー表示を更新します。
    ///
    /// 責務: 保存中は二重送信を抑止し、失敗時は状態を変更せずエラー文言のみをシート内へ表示します。
    /// - Parameter isEnabled: 探索・収集モードを有効にする場合は `true`。
    private func updateExperimentalCollection(to isEnabled: Bool) {
        guard !isSavingCollectionMode,
              isEnabled != collectsExperimentalPIDs else {
            return
        }
        collectionModeErrorKey = nil
        isSavingCollectionMode = true
        let handleResult: @MainActor (Result<VehicleProfile, any Error>) -> Void = { result in
            isSavingCollectionMode = false
            switch result {
            case .success:
                collectionModeErrorKey = nil
            case .failure:
                collectionModeErrorKey = "garage.pid_settings.collection_mode.save_error"
            }
        }
        if let onExperimentalCollectionChanged {
            onExperimentalCollectionChanged(isEnabled, handleResult)
        } else if let vehicleID {
            send(.experimentalCollectionUpdated(
                vehicleID: vehicleID,
                isEnabled: isEnabled,
                completion: handleResult
            ))
        } else {
            handleResult(.failure(VehicleAnalysisPreferencesUpdateError.vehicleNotFound))
        }
    }
}
#endif
