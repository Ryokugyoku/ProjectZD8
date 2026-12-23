#if os(iOS)
import SwiftUI
import ZD8Domain

/// ローカル `@State` ドラフトを保持し、明示保存時のみオイル耐熱しきい値を永続化する編集シートです。
struct IOSThermalAnalysisOilThresholdSheet: View {
    /// 現在の設定・保存状態・エラー状態です。
    let configuration: ThermalAnalysisPresentation.OilThresholdConfiguration
    /// ワークスペース操作の送出クロージャです。
    let send: (AnalysisWorkspaceAction) -> Void

    /// 選択中プリセット種別（ローカルドラフト）です。
    @State private var selectedPreset: OilThermalPresetKind
    /// 未暖気上限温度（ローカルドラフト、°C）です。
    @State private var coldRunTemp: Double
    /// 注意帯下限温度（ローカルドラフト、°C）です。
    @State private var warningTemp: Double
    /// 高負荷帯下限温度（ローカルドラフト、°C）です。
    @State private var severeTemp: Double
    /// 明示保存または自動復帰を送信済みかを追跡します。
    @State private var hasSubmittedChange = false

    /// シートを閉じる環境アクションです。
    @Environment(\.dismiss) private var dismiss

    /// 現在の解決設定から編集用ローカルドラフトを初期化します。
    ///
    /// 責務: 初期表示時点の値を `@State` へ格納し、以降の外部再同期で編集中の値を上書きさせません。
    init(
        configuration: ThermalAnalysisPresentation.OilThresholdConfiguration,
        send: @escaping (AnalysisWorkspaceAction) -> Void
    ) {
        self.configuration = configuration
        self.send = send
        self._selectedPreset = State(initialValue: configuration.presetKind)
        self._coldRunTemp = State(initialValue: configuration.coldRunThresholdCelsius)
        self._warningTemp = State(initialValue: configuration.warningTemperatureCelsius)
        self._severeTemp = State(initialValue: configuration.severeTemperatureCelsius)
    }

    /// プリセット選択・温度ステッパー・自動復帰・明示保存・エラーバナーを描画します。
    ///
    /// 責務: 明示保存時のみ `.oilThermalProfileUpdated` を送出し、保存完了後にのみシートを閉じます。
    var body: some View {
        NavigationStack {
            Form {
                if let failureKey = configuration.preferencesFailureKey {
                    Section {
                        failureRow(key: failureKey)
                    }
                }
                presetSection
                temperatureSection
                resetSection
            }
            .navigationTitle("analysis.thermal.threshold.sheet_title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.close") {
                        dismiss()
                    }
                    .disabled(configuration.isSavingPreferences)
                }
                ToolbarItem(placement: .confirmationAction) {
                    saveButton
                }
            }
            .onChange(of: configuration.isSavingPreferences) { wasSaving, isSaving in
                handleSavingTransition(wasSaving: wasSaving, isSaving: isSaving)
            }
        }
        .accessibilityIdentifier("ios-thermal-oil-threshold-sheet")
    }

    /// プリセット種別ピッカーセクションです。
    private var presetSection: some View {
        Section("analysis.thermal.threshold.preset_section") {
            Picker("analysis.thermal.threshold.preset_label", selection: presetBinding) {
                ForEach(OilThermalPresetKind.allCases, id: \.self) { kind in
                    Text(LocalizedStringKey(kind.localizationKey)).tag(kind)
                }
            }
            .disabled(configuration.isSavingPreferences)
        }
    }

    /// 3 境界温度のステップ調整セクションです。
    private var temperatureSection: some View {
        Section("analysis.thermal.threshold.values_section") {
            Stepper(value: coldRunBinding, in: 40...95, step: 5) {
                thresholdRow(titleKey: "analysis.thermal.threshold.cold_run", value: coldRunTemp)
            }
            .disabled(configuration.isSavingPreferences)

            Stepper(value: warningBinding, in: 95...145, step: 5) {
                thresholdRow(titleKey: "analysis.thermal.threshold.warning", value: warningTemp)
            }
            .disabled(configuration.isSavingPreferences)

            Stepper(value: severeBinding, in: 105...160, step: 5) {
                thresholdRow(titleKey: "analysis.thermal.threshold.severe", value: severeTemp)
            }
            .disabled(configuration.isSavingPreferences)
        }
    }

    /// 自動プリセットへ戻すアクションセクションです。
    private var resetSection: some View {
        Section {
            Button(role: .destructive) {
                hasSubmittedChange = true
                send(.oilThermalProfileUpdated(nil))
            } label: {
                Text("analysis.thermal.threshold.reset_auto")
            }
            .disabled(configuration.isSavingPreferences)
            .accessibilityIdentifier("ios-thermal-reset-auto-button")
        } footer: {
            Text("analysis.thermal.threshold.reset_auto_footer")
        }
    }

    /// ツールバー右上の明示保存ボタンです。
    private var saveButton: some View {
        Button {
            hasSubmittedChange = true
            let profile = OilThermalThresholdProfile(
                warningTemperatureCelsius: warningTemp,
                severeTemperatureCelsius: severeTemp,
                coldRunThresholdCelsius: coldRunTemp,
                sourcePresetKind: selectedPreset
            )
            send(.oilThermalProfileUpdated(profile))
        } label: {
            if configuration.isSavingPreferences {
                ProgressView()
            } else {
                Text("analysis.thermal.threshold.save_button")
                    .fontWeight(.semibold)
            }
        }
        .disabled(configuration.isSavingPreferences)
        .accessibilityIdentifier("ios-thermal-save-thresholds-button")
    }

    /// 1 行分の温度ラベル＋等幅値表示です。
    private func thresholdRow(titleKey: String, value: Double) -> some View {
        HStack {
            Text(LocalizedStringKey(titleKey))
            Spacer(minLength: 0)
            Text(verbatim: "\(Int(value.rounded())) °C")
                .designNumericFont(DesignTypographyTokens.body.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }

    /// 保存失敗時のエラーバナー行です。
    private func failureRow(key: String) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(key))
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            Button {
                send(.preferencesErrorDismissed)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .frame(
                        minWidth: IOSAnalysisMetrics.inspectorButtonSize,
                        minHeight: IOSAnalysisMetrics.inspectorButtonSize
                    )
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("common.close"))
        }
    }

    /// プリセット選択時に推奨温度へ同期するバインディングです。
    private var presetBinding: Binding<OilThermalPresetKind> {
        Binding(
            get: { selectedPreset },
            set: { newKind in
                selectedPreset = newKind
                if newKind != .custom {
                    let preset = OilThermalThresholdProfile.preset(for: newKind)
                    coldRunTemp = preset.coldRunThresholdCelsius
                    warningTemp = preset.warningTemperatureCelsius
                    severeTemp = preset.severeTemperatureCelsius
                }
            }
        )
    }

    /// 未暖気上限温度のバインディングです（`coldRun < warning` を保証）。
    private var coldRunBinding: Binding<Double> {
        Binding(
            get: { coldRunTemp },
            set: { newValue in
                coldRunTemp = newValue
                if warningTemp <= newValue {
                    warningTemp = min(145, newValue + 10)
                }
                if severeTemp <= warningTemp {
                    severeTemp = min(160, warningTemp + 5)
                }
                selectedPreset = .custom
            }
        )
    }

    /// 注意帯下限温度のバインディングです（`coldRun < warning < severe` を保証）。
    private var warningBinding: Binding<Double> {
        Binding(
            get: { warningTemp },
            set: { newValue in
                warningTemp = max(newValue, coldRunTemp + 5)
                if severeTemp <= warningTemp {
                    severeTemp = min(160, warningTemp + 5)
                }
                selectedPreset = .custom
            }
        )
    }

    /// 高負荷帯下限温度のバインディングです（`warning < severe` を保証）。
    private var severeBinding: Binding<Double> {
        Binding(
            get: { severeTemp },
            set: { newValue in
                severeTemp = max(newValue, warningTemp + 5)
                selectedPreset = .custom
            }
        )
    }

    /// 保存完了状態を監視し、成功時のみシートを閉じます。
    ///
    /// 責務: 保存失敗時はエラーバナー表示のためシートを開いたまま維持します。
    private func handleSavingTransition(wasSaving: Bool, isSaving: Bool) {
        guard wasSaving, !isSaving, hasSubmittedChange else { return }
        hasSubmittedChange = false
        if configuration.preferencesFailureKey == nil {
            dismiss()
        }
    }
}
#endif
