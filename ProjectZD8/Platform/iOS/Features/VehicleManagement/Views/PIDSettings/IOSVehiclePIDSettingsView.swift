#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone で 1 台の対応 PID を 5 系統カテゴリ・重複切替・負荷実数・再探索とともに設定します。
struct IOSVehiclePIDSettingsView: View {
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
    /// 対象車両で実験的 PID の収集（探索・収集モード）を有効にするかどうかです。
    let collectsExperimentalPIDs: Bool
    /// 収集モードの永続化保存を親画面へ要求するクロージャです。
    let changeCollectsExperimentalPIDs: (
        @MainActor (Bool, @escaping @MainActor (Result<VehicleProfile, any Error>) -> Void) -> Void
    )?
    /// 独自 PID 探索・数式ラボ画面を開く任意コールバックです。
    let onOpenPIDExplorer: (() -> Void)?

    /// 名称または Service/PID を探す検索文字列です。
    @State private var query = ""
    /// 一覧へ適用する収集状態条件です。
    @State private var filter: VehiclePIDSelectionContent.FilterOption = .all
    /// 収集モードの永続化保存が進行中かどうかです。
    @State private var isSavingCollectionMode = false
    /// 収集モードの保存失敗時にシート内へ表示するローカライズエラーキーです。
    @State private var collectionModeErrorKey: String?
    /// ローカライズ検索に追従する環境のロケールです。
    @Environment(\.locale) private var locale

    /// 既存呼び出し互換を保ちつつ 5 系統・重複・負荷・再探索・収集モード設定を初期化します。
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
        changeShowsExperimentalPIDs: @escaping (Bool) -> Void = { _ in },
        collectsExperimentalPIDs: Bool = false,
        changeCollectsExperimentalPIDs: (
            @MainActor (Bool, @escaping @MainActor (Result<VehicleProfile, any Error>) -> Void) -> Void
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
        self.isConnectionActive = isConnectionActive
        self.changeShowsExperimentalPIDs = changeShowsExperimentalPIDs
        self.collectsExperimentalPIDs = collectsExperimentalPIDs
        self.changeCollectsExperimentalPIDs = changeCollectsExperimentalPIDs
        self.onOpenPIDExplorer = onOpenPIDExplorer
    }

    /// 負荷概要、再探索操作、5 系統カテゴリ別 PID 一覧を `.insetGrouped` で提供します。
    ///
    /// 責務: iOS 標準シート構造で検索・絞り込み・再探索・シート閉鎖時キャンセル送出を統括します。
    var body: some View {
        let loadIndicator = VehiclePIDSelectionContent.pollingLoadIndicator(
            from: items,
            preferences: metricPreferences,
            collectsExperimentalPIDs: collectsExperimentalPIDs
        )
        let sections = categorizedSections

        NavigationStack {
            List {
                if let onOpenPIDExplorer {
                    pidExplorerSection(onOpenPIDExplorer)
                }
                IOSVehiclePIDSettingsLoadSection(
                    loadIndicator: loadIndicator,
                    totalItemCount: items.count,
                    filter: $filter,
                    showsExperimentalPIDs: showsExperimentalPIDs,
                    changeShowsExperimentalPIDs: changeShowsExperimentalPIDs,
                    collectsExperimentalPIDs: collectsExperimentalPIDs,
                    isSavingCollectionMode: isSavingCollectionMode,
                    collectionModeErrorKey: collectionModeErrorKey,
                    changeCollectsExperimentalPIDs: updateCollectionMode
                )
                IOSVehiclePIDSettingsReprobeSection(
                    vehicleID: vehicleID,
                    isConnectionActive: isConnectionActive,
                    isReprobingPIDs: isReprobingPIDs,
                    pidReprobeErrorKey: pidReprobeErrorKey,
                    pidReprobeNoticeKey: pidReprobeNoticeKey,
                    send: send
                )
                categorySectionsContent(sections)
            }
            .listStyle(.insetGrouped)
            .navigationTitle("garage.pid_settings.title")
            .searchable(text: $query, prompt: "garage.pid_settings.search")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.close") {
                        send(.pidSettingsClosed)
                    }
                    .accessibilityIdentifier("ios-pid-settings-close")
                }
            }
            .onDisappear {
                send(.cancelVehiclePIDReprobe)
            }
            .accessibilityIdentifier("ios-pid-settings-sheet")
        }
    }

    /// 独自 PID 探索・数式ラボ画面へ遷移する先頭導線セクションです。
    ///
    /// 責務: `onOpenPIDExplorer` が接続されている場合のみ、片手操作しやすい行ボタンを表示します。
    private func pidExplorerSection(_ action: @escaping () -> Void) -> some View {
        Section {
            Button(action: action) {
                HStack(spacing: DesignSpacingTokens.sm) {
                    Image(systemName: "function")
                        .foregroundStyle(DesignColorTokens.accentCyan)
                        .accessibilityHidden(true)
                    Text(LocalizedStringKey("garage.pid_settings.open_explorer"))
                        .font(DesignTypographyTokens.body.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.accentCyan)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textTertiary)
                        .accessibilityHidden(true)
                }
                .frame(
                    maxWidth: .infinity,
                    minHeight: IOSPIDExplorerPresentation.Layout.minimumTapTargetHeight,
                    alignment: .leading
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("ios-pid-settings-open-explorer-button")
        }
    }

    /// 5 系統カテゴリ別のセクション群または空状態セクションを構築します。
    ///
    /// 責務: 一覧結果が空の場合も上部負荷・フィルタ・再探索操作を維持したまま空状態案内を提示します。
    @ViewBuilder
    private func categorySectionsContent(_ sections: [VehiclePIDCategorySection]) -> some View {
        if sections.isEmpty {
            Section("garage.pid_settings.results") {
                ContentUnavailableView(
                    query.isEmpty ? "garage.pid_settings.empty" : "garage.pid_settings.no_results",
                    systemImage: query.isEmpty ? "waveform.slash" : "magnifyingglass"
                )
                .frame(maxWidth: .infinity)
                .padding(.vertical, DesignSpacingTokens.lg)
            }
        } else {
            ForEach(sections) { section in
                Section {
                    ForEach(section.entries) { entry in
                        entryRow(entry)
                    }
                } header: {
                    categorySectionHeader(section)
                }
            }
        }
    }

    /// 5 系統カテゴリのアイコン・名称・件数を並べたセクション見出しです。
    ///
    /// 責務: 系統名と項目数を等幅数字で明瞭に区切ります。
    private func categorySectionHeader(_ section: VehiclePIDCategorySection) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Image(systemName: VehiclePIDSettingsPresentation.categorySymbol(for: section.id))
                .foregroundStyle(DesignColorTokens.accentCyan)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(section.titleKey))
            Spacer(minLength: 0)
            Text("telemetry.category.count \(section.entries.count)")
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }

    /// エントリ種別に応じて重複グループ行または単独 PID 行を描画します。
    ///
    /// 責務: `VehiclePIDSelectionEntry` の 2 ケースを対応する専用行コンポーネントへ振り分けます。
    @ViewBuilder
    private func entryRow(_ entry: VehiclePIDSelectionEntry) -> some View {
        switch entry {
        case let .canonicalGroup(group):
            IOSVehiclePIDSettingsCanonicalGroupRow(
                group: group,
                vehicleID: vehicleID,
                send: send
            )
        case let .single(item):
            IOSVehiclePIDSettingsSingleRow(item: item, send: send)
        }
    }

    /// 環境 Locale に追従して 5 系統カテゴリ別エントリを構築します。
    private var categorizedSections: [VehiclePIDCategorySection] {
        VehiclePIDSelectionContent.categorizedSections(
            from: items,
            preferences: metricPreferences,
            filter: filter,
            query: query,
            showsExperimentalPIDs: showsExperimentalPIDs,
            localizedName: VehiclePIDSettingsPresentation.localizedNameResolver(for: locale)
        )
    }

    /// 収集モードの切替要求を保存処理へ引き渡し、結果をインライン状態へ反映します。
    ///
    /// 責務: 二重送信を防ぎ、失敗時は `collectsExperimentalPIDs` を先行変更せずエラーキーを設定します。
    /// - Parameter isEnabled: 変更後の収集モード（探索・収集時は `true`）。
    private func updateCollectionMode(_ isEnabled: Bool) {
        guard isEnabled != collectsExperimentalPIDs, !isSavingCollectionMode else { return }
        isSavingCollectionMode = true
        collectionModeErrorKey = nil

        let handleResult: @MainActor (Result<VehicleProfile, any Error>) -> Void = { result in
            isSavingCollectionMode = false
            switch result {
            case .success:
                collectionModeErrorKey = nil
            case .failure:
                collectionModeErrorKey = "garage.pid_settings.collection_mode.save_error"
            }
        }

        if let changeCollectsExperimentalPIDs {
            changeCollectsExperimentalPIDs(isEnabled, handleResult)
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
