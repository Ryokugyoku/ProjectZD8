#if os(iOS)
import SwiftUI

/// iPhone の PID 設定シート上部に負荷実数サマリー・高負荷注意・収集状態フィルタ・実験表示・収集モード切替を描画します。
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
    /// 対象車両で実験的 PID の収集（探索・収集モード）を有効にするかどうかです。
    let collectsExperimentalPIDs: Bool
    /// 収集モードの永続化保存が進行中かどうかです。
    let isSavingCollectionMode: Bool
    /// 収集モードの保存失敗時に表示するローカライズエラーキーです。
    let collectionModeErrorKey: String?
    /// 収集モードの切替選択を通知します。
    let changeCollectsExperimentalPIDs: (Bool) -> Void

    /// 負荷サマリー・収集状態フィルタ・実験表示・収集モード切替を受け取ってセクションを生成します。
    ///
    /// 責務: 既定引数を備え、表示専用設定と永続化を伴う収集モード切替の双方を扱います。
    init(
        loadIndicator: VehiclePIDPollingLoadIndicator,
        totalItemCount: Int,
        filter: Binding<VehiclePIDSelectionContent.FilterOption>,
        showsExperimentalPIDs: Bool,
        changeShowsExperimentalPIDs: @escaping (Bool) -> Void,
        collectsExperimentalPIDs: Bool = false,
        isSavingCollectionMode: Bool = false,
        collectionModeErrorKey: String? = nil,
        changeCollectsExperimentalPIDs: @escaping (Bool) -> Void = { _ in }
    ) {
        self.loadIndicator = loadIndicator
        self.totalItemCount = totalItemCount
        self._filter = filter
        self.showsExperimentalPIDs = showsExperimentalPIDs
        self.changeShowsExperimentalPIDs = changeShowsExperimentalPIDs
        self.collectsExperimentalPIDs = collectsExperimentalPIDs
        self.isSavingCollectionMode = isSavingCollectionMode
        self.collectionModeErrorKey = collectionModeErrorKey
        self.changeCollectsExperimentalPIDs = changeCollectsExperimentalPIDs
    }

    /// 実数負荷指標、状態フィルタ、実験 PID トグル、収集モード切替、次回接続時反映の注記をまとめた先頭セクションです。
    ///
    /// 責務: 未計測の推定レートは表示せず、有効件数・高頻度件数・裏収集実験件数の実数と表示・収集設定を提供します。
    var body: some View {
        Section {
            loadMetricsGrid
            if loadIndicator.isElevatedLoad {
                elevatedLoadNotice
            }
            filterPicker
            experimentalToggleRow
            collectionModeRow
        } header: {
            Text("garage.pid_settings.summary \(loadIndicator.totalEnabledCount) \(totalItemCount)")
                .designNumericFont(DesignTypographyTokens.footnote)
        } footer: {
            Text("garage.pid_settings.next_connection_note")
        }
    }

    /// 総有効件数・高頻度（`.high`）件数・裏収集中の実験 PID 件数を自動折り返しで表示します。
    private var loadMetricsGrid: some View {
        DesignFlowLayout(
            horizontalSpacing: DesignSpacingTokens.sm,
            verticalSpacing: DesignSpacingTokens.xs,
            alignment: .center
        ) {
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
            metricPill(
                key: "garage.pid_settings.load.background_experimental \(loadIndicator.backgroundExperimentalEnabledCount)",
                tint: DesignColorTokens.textSecondary
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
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

    /// 収集状態による絞り込みピッカーです。狭幅・多言語・大文字環境でも省略されないメニュー表示で提供します。
    private var filterPicker: some View {
        Picker("garage.pid_settings.filter", selection: $filter) {
            ForEach(VehiclePIDSelectionContent.FilterOption.allCases) { option in
                Text(LocalizedStringKey(option.titleKey)).tag(option)
            }
        }
        .pickerStyle(.menu)
        .tint(DesignColorTokens.accentCyan)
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
                    .fixedSize(horizontal: false, vertical: true)
                Text("garage.pid_settings.experimental_toggle.note")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(DesignColorTokens.accentCyan)
        .accessibilityIdentifier("ios-pid-experimental-toggle")
    }

    /// 通常走行モードと探索・収集モードの切替コントロール、説明文、保存失敗エラーを描画します。
    private var collectionModeRow: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            collectionModeHeader
            collectionModePicker
            Text("garage.pid_settings.collection_mode.description")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let collectionModeErrorKey {
                collectionModeErrorBanner(key: collectionModeErrorKey)
            }
        }
        .padding(.vertical, DesignSpacingTokens.xs)
        .accessibilityIdentifier("ios-pid-collection-mode-section")
    }

    /// 収集モード見出しと保存中プログレス表示の横並び行です。
    private var collectionModeHeader: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text("garage.pid_settings.collection_mode.title")
                .font(DesignTypographyTokens.subheadline.weight(.medium))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if isSavingCollectionMode {
                ProgressView()
                    .controlSize(.small)
                    .tint(DesignColorTokens.accentCyan)
                    .accessibilityIdentifier("ios-pid-collection-mode-saving")
            }
        }
    }

    /// 通常走行モード（`false`）と探索・収集モード（`true`）を切り替えるメニューピッカーです。
    private var collectionModePicker: some View {
        Picker(
            "garage.pid_settings.collection_mode.title",
            selection: Binding(
                get: { collectsExperimentalPIDs },
                set: { changeCollectsExperimentalPIDs($0) }
            )
        ) {
            Text("garage.pid_settings.collection_mode.normal").tag(false)
            Text("garage.pid_settings.collection_mode.explore").tag(true)
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .tint(DesignColorTokens.accentCyan)
        .disabled(isSavingCollectionMode)
        .accessibilityIdentifier("ios-pid-collection-mode-picker")
    }

    /// 収集モード保存失敗をシート内インラインで通知するエラーバナーです。
    ///
    /// 責務: 失敗をサイレントにせず赤色インラインバナーとして即時表示します。
    /// - Parameter key: 表示するローカライズエラーキー。
    /// - Returns: エラーアイコンと文言を収めた角丸バナー。
    private func collectionModeErrorBanner(key: String) -> some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.sm)
        return HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(DesignColorTokens.destructiveRed)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(key))
                .font(DesignTypographyTokens.caption.weight(.medium))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(DesignSpacingTokens.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.destructiveRed.opacity(0.10), in: shape)
        .overlay {
            shape.strokeBorder(DesignColorTokens.destructiveRed.opacity(0.35), lineWidth: 1)
        }
        .accessibilityIdentifier("ios-pid-collection-mode-error")
    }
}
#endif
