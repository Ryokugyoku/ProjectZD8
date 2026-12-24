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
    /// 接続または走行記録が進行中かどうかです。
    let isConnectionActive: Bool
    /// 実験的／検証 PID 表示設定の変更を通知するクロージャです。
    let changeShowsExperimentalPIDs: (Bool) -> Void

    /// 名称または Service/PID を探す検索文字列です。
    @State private var query = ""
    /// 一覧へ適用する収集状態条件です。
    @State private var filter: VehiclePIDSelectionContent.FilterOption = .all
    /// 5 系統サイドバーで現在選択中のカテゴリです。
    @State private var selectedCategory: OBDPIDCategory = .engine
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
        isConnectionActive: Bool = false,
        changeShowsExperimentalPIDs: @escaping (Bool) -> Void = { _ in }
    ) {
        self.items = items
        self.send = send
        self.vehicleID = vehicleID
        self.metricPreferences = metricPreferences
        self.isReprobingPIDs = isReprobingPIDs
        self.pidReprobeErrorKey = pidReprobeErrorKey
        self.pidReprobeNoticeKey = pidReprobeNoticeKey
        self.showsExperimentalPIDs = showsExperimentalPIDs
        self.isConnectionActive = isConnectionActive
        self.changeShowsExperimentalPIDs = changeShowsExperimentalPIDs
    }

    /// 上部負荷サマリーバー、5 系統サイドバー、右側 PID 一覧を備えた設定シートを提供します。
    ///
    /// 責務: 検索・状態フィルタ・再探索・シート閉鎖時キャンセル送出を macOS シート構成で統括します。
    var body: some View {
        let loadIndicator = VehiclePIDSelectionContent.pollingLoadIndicator(
            from: items,
            preferences: metricPreferences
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
                changeShowsExperimentalPIDs: changeShowsExperimentalPIDs,
                send: send
            )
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
        .frame(minWidth: 780, minHeight: 620)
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
        resolvedCategory: OBDPIDCategory,
        selectedEntries: [VehiclePIDSelectionEntry],
        hasNoEntries: Bool
    ) -> some View {
        let sidebarSelection = Binding<OBDPIDCategory>(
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
}
#endif
