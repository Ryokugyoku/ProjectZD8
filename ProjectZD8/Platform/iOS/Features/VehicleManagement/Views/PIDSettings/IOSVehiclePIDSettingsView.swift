#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone で 1 台の対応 PID を検索と収集状態条件で絞り込み、有効／停止を切り替えます。
struct IOSVehiclePIDSettingsView: View {
    /// Application が提供する対応 PID 選択一覧です。
    let items: [VehiclePIDSelectionItem]
    /// 車両管理操作の通知先です。
    let send: (VehicleManagementAction) -> Void
    /// 名称または Service/PID を探す検索文字列です。
    @State private var query = ""
    /// 一覧へ適用する収集状態条件です。
    @State private var filter: VehiclePIDSelectionContent.FilterOption = .all

    /// 件数概要、状態条件、検索、注記を備えた PID 選択一覧を提供します。
    ///
    /// 責務: 車両別対応 PID 設定を iPhone 用の絞り込み可能な `.insetGrouped` 一覧へ変換します。
    var body: some View {
        let enabledCount = VehiclePIDSelectionContent.enabledCount(in: items)
        let filtered = filteredItems
        NavigationStack {
            List {
                filterSection(enabledCount: enabledCount)
                resultsSection(filtered)
            }
            .listStyle(.insetGrouped)
            .navigationTitle("garage.pid_settings.title")
            .searchable(text: $query, prompt: "garage.pid_settings.search")
            .overlay {
                if filtered.isEmpty {
                    ContentUnavailableView(
                        query.isEmpty ? "garage.pid_settings.empty" : "garage.pid_settings.no_results",
                        systemImage: query.isEmpty ? "waveform.slash" : "magnifyingglass"
                    )
                }
            }
            .toolbar {
                Button("common.close") {
                    send(.pidSettingsClosed)
                }
            }
        }
    }

    /// 収集状態セグメントフィルタと次回接続時反映の注記セクションです。
    ///
    /// 責務: 全体件数・絞り込み操作・反映タイミングの注記を先頭セクションに整理します。
    /// - Parameter enabledCount: 収集有効な PID 件数。
    /// - Returns: フィルタセクションビュー。
    private func filterSection(enabledCount: Int) -> some View {
        Section {
            Picker("garage.pid_settings.filter", selection: $filter) {
                ForEach(VehiclePIDSelectionContent.FilterOption.allCases) { option in
                    Text(LocalizedStringKey(option.titleKey)).tag(option)
                }
            }
            .pickerStyle(.segmented)
        } header: {
            Text("garage.pid_settings.summary \(enabledCount) \(items.count)")
        } footer: {
            Text("garage.pid_settings.next_connection_note")
        }
    }

    /// 絞り込み済み PID 項目のトグル一覧セクションです。
    ///
    /// 責務: 各 PID の名称・16 進識別子・収集状態・車種専用バッジを標準リスト行で表示します。
    /// - Parameter filtered: フィルタおよび検索適用後の PID 項目一覧。
    /// - Returns: 一覧セクションビュー。
    private func resultsSection(_ filtered: [VehiclePIDSelectionItem]) -> some View {
        Section("garage.pid_settings.results") {
            ForEach(filtered) { item in
                Toggle(isOn: Binding(
                    get: { item.isEnabled },
                    set: { send(.pidCollectionChanged(item.id, $0)) }
                )) {
                    VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                        Text(item.nameKey.map { LocalizedStringKey($0) } ?? "garage.pid_settings.unconfirmed")
                            .font(DesignTypographyTokens.body.weight(.medium))
                            .foregroundStyle(DesignColorTokens.textPrimary)
                        HStack(spacing: DesignSpacingTokens.sm) {
                            Text(VehiclePIDSelectionContent.servicePIDText(item.id))
                                .designNumericFont(DesignTypographyTokens.caption.monospaced().weight(.semibold))
                                .foregroundStyle(DesignColorTokens.textSecondary)
                            Text(item.isEnabled ? "garage.pid_settings.collecting" : "garage.pid_settings.paused")
                                .font(DesignTypographyTokens.caption.weight(.semibold))
                                .foregroundStyle(
                                    item.isEnabled
                                        ? DesignColorTokens.connectedGreen
                                        : DesignColorTokens.textSecondary
                                )
                            if let modelCode = item.vehicleModelCode {
                                VehicleModelBadge(modelCode: modelCode)
                                    .scaleEffect(0.72)
                                    .frame(width: 28, height: 28)
                            }
                        }
                    }
                }
                .tint(DesignColorTokens.accentCyan)
                .accessibilityIdentifier("ios-pid-\(item.id.service)-\(item.id.pid)")
            }
        }
    }

    /// 共通ロジックを用いて検索・状態フィルタを適用した PID 項目一覧です。
    private var filteredItems: [VehiclePIDSelectionItem] {
        VehiclePIDSelectionContent.filteredItems(
            from: items,
            filter: filter,
            query: query
        ) { key in
            String(localized: String.LocalizationValue(key))
        }
    }
}
#endif
