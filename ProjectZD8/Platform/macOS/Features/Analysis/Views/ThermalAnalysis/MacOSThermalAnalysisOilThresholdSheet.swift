#if os(macOS)
import SwiftUI
import ZD8Domain

/// ローカル `@State` ドラフトを保持し、明示保存時のみ永続化を行うオイル熱負荷しきい値編集シートです。
///
/// `scenePhase == .active` や親ビューの再描画・外部再同期が発生しても編集中のドラフト値は上書きされません。
struct MacOSThermalAnalysisOilThresholdSheet: View {
    /// 保存状態・エラー表示・明示保存操作を受け渡します。
    let isSaving: Bool
    /// 保存失敗時のエラーキーです（成功・未失敗時は `nil`）。
    let failureKey: String?
    /// 手動プロファイルを保存するコールバックです。
    let onSave: (OilThermalThresholdProfile) -> Void
    /// 手動設定を解除し自動プリセット解決（`nil`）へ復帰するコールバックです。
    let onResetToAuto: () -> Void
    /// 保存失敗エラーバナーを閉じるコールバックです。
    let onDismissError: () -> Void

    /// シートを閉じる環境アクションです。
    @Environment(\.dismiss) private var dismiss

    /// 編集中のプリセット種別ドラフトです（初期化時のみ設定）。
    @State private var draftPresetKind: OilThermalPresetKind
    /// 編集中の未暖気上限温度（°C）ドラフトです。
    @State private var coldRunCelsius: Double
    /// 編集中の注意帯下限温度（°C）ドラフトです。
    @State private var warningCelsius: Double
    /// 編集中の高負荷帯下限温度（°C）ドラフトです。
    @State private var severeCelsius: Double
    /// 明示的な保存または自動リセットを実行済みかを示します。
    @State private var hasSubmittedSave = false

    /// 現在の解決設定からローカルドラフト初期値を構築します。
    ///
    /// 責務: ドラフト `@State` をシート生成時にのみ初期化し、以降の親再描画による上書きを防ぎます。
    /// - Parameters:
    ///   - configuration: シート表示開始時点のしきい値構成。
    ///   - isSaving: 保存中フラグ。
    ///   - failureKey: 保存失敗エラーキー。
    ///   - onSave: 明示保存コールバック。
    ///   - onResetToAuto: 自動プリセット復帰コールバック。
    ///   - onDismissError: エラー消去コールバック。
    init(
        configuration: ThermalAnalysisPresentation.OilThresholdConfiguration,
        isSaving: Bool,
        failureKey: String?,
        onSave: @escaping (OilThermalThresholdProfile) -> Void,
        onResetToAuto: @escaping () -> Void,
        onDismissError: @escaping () -> Void
    ) {
        self.isSaving = isSaving
        self.failureKey = failureKey
        self.onSave = onSave
        self.onResetToAuto = onResetToAuto
        self.onDismissError = onDismissError
        _draftPresetKind = State(initialValue: configuration.presetKind)
        _coldRunCelsius = State(initialValue: configuration.coldRunThresholdCelsius)
        _warningCelsius = State(initialValue: configuration.warningTemperatureCelsius)
        _severeCelsius = State(initialValue: configuration.severeTemperatureCelsius)
    }

    /// ドラフト編集フォーム・検証注記・保存失敗バナー・操作ボタンを描画します。
    ///
    /// 責務: プリセット選択・個別温度ステッパー調整・保存成功時の自動クローズを制御します。
    var body: some View {
        NavigationStack {
            Form {
                if let failureKey {
                    errorSection(key: failureKey)
                }
                presetSection
                temperatureThresholdsSection
                resetSection
            }
            .formStyle(.grouped)
            .navigationTitle(Text(LocalizedStringKey("analysis.thermal.threshold.sheet.title")))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(LocalizedStringKey("analysis.hub.batch_download.confirm.cancel")) {
                        dismiss()
                    }
                    .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    saveButton
                }
            }
        }
        .frame(minWidth: MacOSAnalysisMetrics.sheetMinWidth, minHeight: MacOSAnalysisMetrics.sheetMinHeight)
        .onChange(of: isSaving) { wasSaving, nowSaving in
            if wasSaving && !nowSaving && hasSubmittedSave && failureKey == nil {
                dismiss()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-thermal-threshold-sheet")
    }

    /// 保存失敗時にシート内へ表示するローカルエラーセクションです。
    private func errorSection(key: String) -> some View {
        Section {
            HStack(spacing: DesignSpacingTokens.sm) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(DesignColorTokens.destructiveRed)
                Text(LocalizedStringKey(key))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.destructiveRed)
                Spacer(minLength: 0)
                Button(action: onDismissError) {
                    Image(systemName: "xmark")
                        .font(DesignTypographyTokens.caption)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(LocalizedStringKey("common.close")))
            }
        }
    }

    /// オイル耐熱プリセット選択セクションです。
    private var presetSection: some View {
        Section(LocalizedStringKey("analysis.thermal.threshold.sheet.preset_section")) {
            Picker(LocalizedStringKey("analysis.thermal.threshold.sheet.preset_picker"), selection: presetBinding) {
                ForEach(OilThermalPresetKind.allCases, id: \.self) { kind in
                    Text(LocalizedStringKey(kind.localizationKey)).tag(kind)
                }
            }
            .disabled(isSaving)
        }
    }

    /// 3 境界温度のステッパー調整セクションです。
    private var temperatureThresholdsSection: some View {
        Section {
            temperatureRow(
                titleKey: "analysis.thermal.threshold.cold_run",
                value: $coldRunCelsius,
                range: 40...95
            )
            temperatureRow(
                titleKey: "analysis.thermal.threshold.warning",
                value: $warningCelsius,
                range: 90...140
            )
            temperatureRow(
                titleKey: "analysis.thermal.threshold.severe",
                value: $severeCelsius,
                range: 100...155
            )
            if !isDraftOrderValid {
                Text(LocalizedStringKey("analysis.thermal.threshold.sheet.invalid_order"))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.destructiveRed)
            }
        } header: {
            Text(LocalizedStringKey("analysis.thermal.threshold.sheet.temperatures_section"))
        }
    }

    /// 自動プリセット解決へ戻す `nil` リセットボタンセクションです。
    private var resetSection: some View {
        Section {
            Button(role: .destructive) {
                hasSubmittedSave = true
                onResetToAuto()
            } label: {
                Label(
                    LocalizedStringKey("analysis.thermal.threshold.sheet.reset_to_auto"),
                    systemImage: "arrow.counterclockwise"
                )
            }
            .disabled(isSaving)
            .accessibilityIdentifier("macos-thermal-threshold-reset-button")
        }
    }

    /// 1 行分の温度ステッパーと等幅数字表示です。
    private func temperatureRow(
        titleKey: String,
        value: Binding<Double>,
        range: ClosedRange<Double>
    ) -> some View {
        Stepper(value: customAdjustedBinding(for: value), in: range, step: 1) {
            HStack {
                Text(LocalizedStringKey(titleKey))
                Spacer(minLength: DesignSpacingTokens.sm)
                Text(verbatim: AnalysisMetricFormatter.unitTextOrDash(value.wrappedValue, unit: "°C"))
                    .designNumericFont(DesignTypographyTokens.body.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
            }
        }
        .disabled(isSaving)
    }

    /// 保存ボタンまたは保存中スピナーです。
    @ViewBuilder
    private var saveButton: some View {
        if isSaving {
            ProgressView()
                .controlSize(.small)
        } else {
            Button(LocalizedStringKey("analysis.thermal.threshold.sheet.save")) {
                hasSubmittedSave = true
                onSave(
                    OilThermalThresholdProfile(
                        warningTemperatureCelsius: warningCelsius,
                        severeTemperatureCelsius: severeCelsius,
                        coldRunThresholdCelsius: coldRunCelsius,
                        sourcePresetKind: draftPresetKind
                    )
                )
            }
            .disabled(!isDraftOrderValid)
            .accessibilityIdentifier("macos-thermal-threshold-save-button")
        }
    }

    /// 3 温度の大小関係（`未暖気 < 注意 < 高負荷`）が妥当かを検証します。
    private var isDraftOrderValid: Bool {
        coldRunCelsius.isFinite && warningCelsius.isFinite && severeCelsius.isFinite
            && coldRunCelsius < warningCelsius && warningCelsius < severeCelsius
    }

    /// プリセット変更時に該当プリセットの推奨 3 温度へドラフトを更新する Binding です。
    private var presetBinding: Binding<OilThermalPresetKind> {
        Binding(
            get: { draftPresetKind },
            set: { newKind in
                draftPresetKind = newKind
                guard newKind != .custom else { return }
                let preset = OilThermalThresholdProfile.preset(for: newKind)
                coldRunCelsius = preset.coldRunThresholdCelsius
                warningCelsius = preset.warningTemperatureCelsius
                severeCelsius = preset.severeTemperatureCelsius
            }
        )
    }

    /// 手動で温度ステッパーを変更した際にプリセット種別を `.custom` へ切り替える Binding です。
    private func customAdjustedBinding(for target: Binding<Double>) -> Binding<Double> {
        Binding(
            get: { target.wrappedValue },
            set: { newValue in
                target.wrappedValue = newValue
                draftPresetKind = .custom
            }
        )
    }
}
#endif
