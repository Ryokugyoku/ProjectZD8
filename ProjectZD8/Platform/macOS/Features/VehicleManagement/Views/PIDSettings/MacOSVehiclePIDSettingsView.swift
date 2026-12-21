#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS で 1 台の対応 PID を検索と収集状態条件で絞り込み、有効／停止を切り替えます。
struct MacOSVehiclePIDSettingsView: View {
    /// Application が提供する対応 PID 選択一覧です。
    let items: [VehiclePIDSelectionItem]
    /// 車両管理操作の通知先です。
    let send: (VehicleManagementAction) -> Void
    /// 名称または Service/PID を探す検索文字列です。
    @State private var query = ""
    /// 一覧へ適用する収集状態条件です。
    @State private var filter: VehiclePIDSelectionContent.FilterOption = .all

    /// 検索、件数概要、収集状態条件、次回接続時反映の注記を備えた PID 選択一覧を提供します。
    ///
    /// 責務: 車両別対応 PID 設定を macOS 用の絞り込み可能な収集 Toggle 一覧へ変換します。
    var body: some View {
        let enabledCount = VehiclePIDSelectionContent.enabledCount(in: items)
        let filtered = filteredItems
        VStack(spacing: 0) {
            headerSection(enabledCount: enabledCount)
            Rectangle()
                .fill(DesignColorTokens.separator)
                .frame(height: 1)
            pidList(filtered)
        }
        .frame(minWidth: 620, minHeight: 580)
        .background(DesignColorTokens.backgroundPrimary)
    }

    /// 件数概要・フィルタ切替・次回接続反映注記・閉じるボタンを備えた上部ヘッダーです。
    ///
    /// 責務: 絞り込み条件と反映仕様を明確に提示します。
    /// - Parameter enabledCount: 収集有効な PID 件数。
    /// - Returns: ヘッダービュー。
    private func headerSection(enabledCount: Int) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.lg) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("garage.pid_settings.title")
                        .font(DesignTypographyTokens.screenTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    Text("garage.pid_settings.summary \(enabledCount) \(items.count)")
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                Spacer()
                Picker("garage.pid_settings.filter", selection: $filter) {
                    ForEach(VehiclePIDSelectionContent.FilterOption.allCases) { option in
                        Text(LocalizedStringKey(option.titleKey)).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 260)
                Button("common.close") {
                    send(.pidSettingsClosed)
                }
            }
            Text("garage.pid_settings.next_connection_note")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .padding(DesignSpacingTokens.lg)
    }

    /// 絞り込み済み PID 項目のリスト本体です。
    ///
    /// 責務: 各 PID 行の Toggle 操作と検索結果空状態の表示を管理します。
    /// - Parameter filtered: 検索・フィルタ適用済みの PID 項目配列。
    /// - Returns: リストビュー。
    private func pidList(_ filtered: [VehiclePIDSelectionItem]) -> some View {
        List(filtered) { item in
            Toggle(isOn: Binding(
                get: { item.isEnabled },
                set: { send(.pidCollectionChanged(item.id, $0)) }
            )) {
                HStack(spacing: DesignSpacingTokens.md) {
                    Image(systemName: item.isEnabled ? "waveform.path.ecg" : "pause.circle")
                        .foregroundStyle(
                            item.isEnabled ? DesignColorTokens.connectedGreen : DesignColorTokens.textSecondary
                        )
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.nameKey.map { LocalizedStringKey($0) } ?? "garage.pid_settings.unconfirmed")
                            .font(DesignTypographyTokens.body.weight(.medium))
                            .foregroundStyle(DesignColorTokens.textPrimary)
                        Text(VehiclePIDSelectionContent.servicePIDText(item.id))
                            .designNumericFont(DesignTypographyTokens.caption.monospaced().weight(.semibold))
                            .foregroundStyle(DesignColorTokens.textSecondary)
                    }
                    Spacer()
                    if let modelCode = item.vehicleModelCode {
                        VehicleModelBadge(modelCode: modelCode)
                            .scaleEffect(0.78)
                            .frame(width: 30, height: 30)
                    }
                    Text(item.isEnabled ? "garage.pid_settings.collecting" : "garage.pid_settings.paused")
                        .font(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(
                            item.isEnabled ? DesignColorTokens.connectedGreen : DesignColorTokens.textSecondary
                        )
                }
                .padding(.vertical, DesignSpacingTokens.xs)
            }
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("macos-pid-\(item.id.service)-\(item.id.pid)")
        }
        .overlay {
            if filtered.isEmpty {
                ContentUnavailableView(
                    query.isEmpty ? "garage.pid_settings.empty" : "garage.pid_settings.no_results",
                    systemImage: query.isEmpty ? "waveform.slash" : "magnifyingglass"
                )
            }
        }
        .searchable(text: $query, prompt: "garage.pid_settings.search")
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
