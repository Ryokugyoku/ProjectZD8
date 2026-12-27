#if os(iOS)
import SwiftUI
import ZD8Domain

/// トランスミッション種別・ギア比・ファイナル比・タイヤ外周長をローカルドラフト編集する設定シートです。
struct IOSDrivetrainAnalysisProfileSheet: View {
    /// 編集中の 1 変速段ギア比ドラフト項目です。
    private struct GearRatioDraft: Identifiable, Equatable {
        /// 一意識別子です。
        let id = UUID()
        /// 入力中のギア比文字列です。
        var text: String
    }

    /// 保存中フラグです。
    let isSaving: Bool
    /// 保存失敗エラーキーです。
    let failureKey: String?
    /// 明示保存または自動推定復帰時のコールバックです。
    let onSave: (TransmissionAnalysisProfile?) -> Void
    /// 編集前のプリセットコードです（保存時に引き継ぎます）。
    private let existingPresetCode: String?
    /// 保存失敗バナーを閉じるコールバックです。
    let onDismissError: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var mode: TransmissionKindSelection
    @State private var finalDriveText: String
    @State private var tireCircumferenceText: String
    @State private var gearDrafts: [GearRatioDraft]
    @State private var validationErrorKey: String?
    @State private var hasPendingSave = false

    /// 初期プロフィールからローカル編集ドラフトを初期化します。
    ///
    /// 責務: `@State` に一度だけ初期値を展開し、外部再同期による編集中ドラフトの上書きを防止します。
    init(
        initialProfile: TransmissionAnalysisProfile?,
        isSaving: Bool,
        failureKey: String?,
        onSave: @escaping (TransmissionAnalysisProfile?) -> Void,
        onDismissError: @escaping () -> Void
    ) {
        self.isSaving = isSaving
        self.failureKey = failureKey
        self.existingPresetCode = initialProfile?.presetCode
        self.onSave = onSave
        self.onDismissError = onDismissError
        _mode = State(initialValue: initialProfile?.mode ?? .auto)
        _finalDriveText = State(initialValue: Self.formatOptionalNumber(initialProfile?.finalDriveRatio))
        _tireCircumferenceText = State(initialValue: Self.formatOptionalNumber(initialProfile?.tireCircumferenceMeters))
        let initialGears = (initialProfile?.gearRatios ?? []).map {
            GearRatioDraft(text: Self.formatOptionalNumber($0))
        }
        _gearDrafts = State(initialValue: initialGears)
    }

    /// トランスミッション手動設定フォームと保存・復帰操作を描画します。
    ///
    /// 責務: ドラフト編集・入力検証・保存失敗バナー表示・明示保存操作を提供します。
    var body: some View {
        NavigationStack {
            Form {
                if let failureKey {
                    failureBannerSection(key: failureKey)
                }
                if let validationErrorKey {
                    validationSection(key: validationErrorKey)
                }
                modeSection
                vehicleDimensionsSection
                if mode != .cvt {
                    gearRatiosSection
                }
                resetSection
            }
            .iosKeyboardDoneToolbar()
            .navigationTitle(Text(LocalizedStringKey("analysis.drivetrain.profile.sheet_title")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .onChange(of: isSaving) { oldValue, newValue in
                if oldValue && !newValue && hasPendingSave {
                    hasPendingSave = false
                    if failureKey == nil {
                        dismiss()
                    }
                }
            }
        }
        .accessibilityIdentifier("ios-drivetrain-profile-sheet")
    }

    /// ナビゲーションバーのキャンセル・保存ボタンです。
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(LocalizedStringKey("analysis.common.cancel")) {
                dismiss()
            }
            .disabled(isSaving)
        }
        ToolbarItem(placement: .confirmationAction) {
            if isSaving {
                ProgressView()
            } else {
                Button(LocalizedStringKey("analysis.common.save")) {
                    commitSave()
                }
                .fontWeight(.semibold)
                .accessibilityIdentifier("ios-drivetrain-profile-save-button")
            }
        }
    }

    /// 種別判定モード選択セクションです。
    private var modeSection: some View {
        Section {
            Picker(
                LocalizedStringKey("analysis.drivetrain.profile.mode_label"),
                selection: $mode
            ) {
                ForEach(TransmissionKindSelection.allCases, id: \.self) { selection in
                    Text(LocalizedStringKey(selection.localizationKey))
                        .tag(selection)
                }
            }
            .pickerStyle(.segmented)
        } header: {
            Text(LocalizedStringKey("analysis.drivetrain.profile.mode_section"))
        }
    }

    /// ファイナルギア比・タイヤ外周長入力セクションです。
    private var vehicleDimensionsSection: some View {
        Section {
            HStack {
                Text(LocalizedStringKey("analysis.drivetrain.profile.final_drive"))
                Spacer(minLength: DesignSpacingTokens.sm)
                TextField("3.727", text: $finalDriveText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .designNumericFont()
                    .frame(maxWidth: 140)
            }
            HStack {
                Text(LocalizedStringKey("analysis.drivetrain.profile.tire_circumference"))
                Spacer(minLength: DesignSpacingTokens.sm)
                TextField("2.020", text: $tireCircumferenceText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .designNumericFont()
                    .frame(maxWidth: 140)
            }
        } header: {
            Text(LocalizedStringKey("analysis.drivetrain.profile.dimensions_section"))
        } footer: {
            Text(LocalizedStringKey("analysis.drivetrain.profile.dimensions_footer"))
        }
    }

    /// 各変速段ギア比の追加・編集・削除セクションです。
    private var gearRatiosSection: some View {
        Section {
            ForEach(Array(gearDrafts.enumerated()), id: \.element.id) { index, _ in
                gearRow(at: index)
            }
            Button {
                gearDrafts.append(GearRatioDraft(text: ""))
            } label: {
                Label(
                    LocalizedStringKey("analysis.drivetrain.profile.add_gear"),
                    systemImage: "plus.circle"
                )
            }
        } header: {
            Text(LocalizedStringKey("analysis.drivetrain.profile.gear_ratios"))
        }
    }

    /// 1 変速段分の編集・削除行を構築します。
    ///
    /// 責務: 段数表示・数値入力・個別削除ボタンを安全にバインドします。
    private func gearRow(at index: Int) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text(verbatim: ordinalLabel(index + 1))
                .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .frame(width: 44, alignment: .leading)
            TextField("3.626", text: $gearDrafts[index].text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .designNumericFont()
            Button(role: .destructive) {
                gearDrafts.remove(at: index)
            } label: {
                Image(systemName: "trash")
                    .frame(
                        minWidth: IOSAnalysisMetrics.inspectorButtonSize,
                        minHeight: IOSAnalysisMetrics.inspectorButtonSize
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text(LocalizedStringKey("analysis.common.delete")))
        }
    }

    /// 自動推定復帰操作セクションです。
    private var resetSection: some View {
        Section {
            Button(role: .destructive) {
                validationErrorKey = nil
                hasPendingSave = true
                onSave(nil)
            } label: {
                Label(
                    LocalizedStringKey("analysis.drivetrain.profile.reset_to_auto"),
                    systemImage: "arrow.counterclockwise"
                )
            }
            .disabled(isSaving)
            .accessibilityIdentifier("ios-drivetrain-profile-reset-button")
        } footer: {
            Text(LocalizedStringKey("analysis.drivetrain.profile.reset_footer"))
        }
    }

    /// 保存失敗エラーバナーセクションです。
    ///
    /// 責務: 保存失敗時にドラフトを保持したままエラー理由と閉じるボタンを表示します。
    private func failureBannerSection(key: String) -> some View {
        Section {
            HStack(spacing: DesignSpacingTokens.xs) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(DesignColorTokens.destructiveRed)
                Text(LocalizedStringKey(key))
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.destructiveRed)
                Spacer(minLength: 0)
                Button(action: onDismissError) {
                    Image(systemName: "xmark")
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .frame(
                            minWidth: IOSAnalysisMetrics.inspectorButtonSize,
                            minHeight: IOSAnalysisMetrics.inspectorButtonSize
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(LocalizedStringKey("common.close")))
            }
        }
    }

    /// 入力検証エラー表示セクションです。
    ///
    /// 責務: 正の有限値以外の入力時にインライン案内を提示します。
    private func validationSection(key: String) -> some View {
        Section {
            Text(LocalizedStringKey(key))
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
        }
    }

    /// ローカルドラフトを検証して保存アクションを実行します。
    ///
    /// 責務: 入力値の妥当性検証を通過した場合のみ `TransmissionAnalysisProfile` を送信します。
    private func commitSave() {
        guard let finalDrive = parseOptionalPositive(finalDriveText),
              let tire = parseOptionalPositive(tireCircumferenceText),
              let ratios = parseGearRatios() else {
            validationErrorKey = "analysis.drivetrain.profile.validation_invalid_number"
            return
        }
        validationErrorKey = nil
        hasPendingSave = true
        let profile = TransmissionAnalysisProfile(
            mode: mode,
            finalDriveRatio: finalDrive,
            gearRatios: mode == .cvt ? [] : ratios,
            tireCircumferenceMeters: tire,
            presetCode: existingPresetCode
        )
        onSave(profile)
    }

    /// 空文字を `nil`、正の有限数値を `Double` としてパースします（不正時は二重 Optional `nil`）。
    ///
    /// 責務: 未入力許容項目の安全な数値変換を行います。
    private func parseOptionalPositive(_ raw: String) -> Double?? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return .some(nil)
        }
        guard let value = Self.parsePositiveDouble(trimmed) else {
            return nil
        }
        return .some(value)
    }

    /// 全ギア比ドラフトを検証・変換します（不正値があれば `nil`）。
    ///
    /// 責務: 空行を除外しつつ全入力行が正の有限数値であることを保証します。
    private func parseGearRatios() -> [Double]? {
        var parsed: [Double] = []
        for draft in gearDrafts {
            let trimmed = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            guard let value = Self.parsePositiveDouble(trimmed) else {
                return nil
            }
            parsed.append(value)
        }
        return parsed
    }

    /// 文字列を正の有限 `Double` にパースします。
    ///
    /// 責務: カンマ小数点にも対応しつつ 0 以下・非有限値を弾きます。
    private static func parsePositiveDouble(_ text: String) -> Double? {
        let normalized = text.replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normalized), value.isFinite, value > 0 else {
            return nil
        }
        return value
    }

    /// 任意の `Double` を編集フィールド用の固定小数文字列へ整形します。
    ///
    /// 責務: 初期値表示時の桁揃いと `nil` 時の空文字化を行います。
    private static func formatOptionalNumber(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "" }
        return AnalysisMetricFormatter.fixedDecimal(value, fractionDigits: 3)
    }

    /// ギア段番号の英語序数ラベルを返します。
    ///
    /// 責務: リスト行の簡潔な段数表記を生成します。
    private func ordinalLabel(_ gear: Int) -> String {
        switch gear {
        case 1: "1st"
        case 2: "2nd"
        case 3: "3rd"
        default: "\(gear)th"
        }
    }
}
#endif
