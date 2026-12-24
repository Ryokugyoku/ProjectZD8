#if os(iOS)
import SwiftUI

/// iPhone の PID 設定シート上部に負荷実数サマリー・高負荷注意・収集状態フィルタ・実験表示トグルを描画します。
struct IOSVehiclePIDSettingsLoadSection: View {
    /// 上部へ表示するポーリング負荷の実数インジケータです。
    let loadIndicator: VehiclePIDPollingLoadIndicator
    /// 全対応 PID 件数です。
    let totalItemCount: Int
    /// 一覧の収集状態フィルタです。
    @Binding var filter: VehiclePIDSelectionContent.FilterOption
    /// 実験的／検証 PID を一覧へ表示するかどうかです。
    let showsExperimentalPIDs: Bool
    /// 実験的／検証 PID の表示設定変更を通知します。
    let changeShowsExperimentalPIDs: (Bool) -> Void

    /// 実数負荷指標、状態フィルタ、実験 PID トグル、次回接続時反映の注記をまとめた先頭セクションです。
    ///
    /// 責務: 未計測の推定レートは表示せず、有効件数・高頻度件数・裏収集実験件数の実数と表示設定を提供します。
    var body: some View {
        Section {
            loadMetricsGrid
            if loadIndicator.isElevatedLoad {
                elevatedLoadNotice
            }
            filterPicker
            experimentalToggleRow
        } header: {
            Text("garage.pid_settings.summary \(loadIndicator.totalEnabledCount) \(totalItemCount)")
                .designNumericFont(DesignTypographyTokens.footnote)
        } footer: {
            Text("garage.pid_settings.next_connection_note")
        }
    }

    /// 総有効件数・高頻度（`.high`）件数・裏収集中の実験 PID 件数を実数のみで表示します。
    private var loadMetricsGrid: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.sm) {
                metricPill(
                    key: "garage.pid_settings.load.total \(loadIndicator.totalEnabledCount)",
                    tint: DesignColorTokens.accentCyan
                )
                metricPill(
                    key: "garage.pid_settings.load.high_frequency \(loadIndicator.highFrequencyEnabledCount)",
                    tint: loadIndicator.isElevatedLoad
                        ? DesignColorTokens.warningPeakOrange
                        : DesignColorTokens.textSecondary
                )
            }
            metricPill(
                key: "garage.pid_settings.load.background_experimental \(loadIndicator.backgroundExperimentalEnabledCount)",
                tint: DesignColorTokens.textSecondary
            )
        }
        .padding(.vertical, DesignSpacingTokens.xs)
        .accessibilityIdentifier("ios-pid-load-indicator")
    }

    /// 実数メトリクスを表示する等幅数字ピルです。
    ///
    /// 責務: 1 指標の現在件数を角丸ピルと等幅数字で視認性よく表示します。
    private func metricPill(key: LocalizedStringKey, tint: Color) -> some View {
        Text(key)
            .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, DesignSpacingTokens.sm)
            .padding(.vertical, DesignSpacingTokens.xs)
            .background(tint.opacity(0.12), in: Capsule(style: DesignRadiusTokens.cornerStyle))
    }

    /// 目安超過時（`.high >= 8` または総有効 `>= 25`）のみ表示する控えめなオレンジ注意表示です。
    private var elevatedLoadNotice: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
                .accessibilityHidden(true)
            Text("garage.pid_settings.load.elevated_warning")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, DesignSpacingTokens.xs)
        .accessibilityIdentifier("ios-pid-load-elevated-warning")
    }

    /// 収集状態によるセグメント絞り込みピッカーです。
    private var filterPicker: some View {
        Picker("garage.pid_settings.filter", selection: $filter) {
            ForEach(VehiclePIDSelectionContent.FilterOption.allCases) { option in
                Text(LocalizedStringKey(option.titleKey)).tag(option)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("ios-pid-filter-picker")
    }

    /// 実験的／検証 PID 表示設定トグルと裏収集独立性の補助説明です。
    private var experimentalToggleRow: some View {
        Toggle(
            isOn: Binding(
                get: { showsExperimentalPIDs },
                set: { changeShowsExperimentalPIDs($0) }
            )
        ) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text("garage.pid_settings.experimental_toggle.title")
                    .font(DesignTypographyTokens.subheadline.weight(.medium))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("garage.pid_settings.experimental_toggle.note")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(DesignColorTokens.accentCyan)
        .accessibilityIdentifier("ios-pid-experimental-toggle")
    }
}
#endif
