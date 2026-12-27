#if os(macOS)
import SwiftUI
import ZD8Domain

/// トランスミッション種別・ギア比・ファイナル比・タイヤ外周長をローカル `@State` ドラフトで編集するシートです。
struct MacOSDrivetrainAnalysisProfileSheet: View {
    /// 設定保存中状態かを示します。
    let isSaving: Bool
    /// 永続化失敗時のエラーキーです。
    let failureKey: String?
    /// 明示保存（`nil` で自動推定復帰）時のコールバックです。
    let onSave: (TransmissionAnalysisProfile?) -> Void
    /// 保存失敗バナーを閉じるコールバックです。
    let onDismissError: () -> Void
    /// 保持していたプリセット識別子です。
    private let existingPresetCode: String?

    /// シートを閉じるための環境アクションです。
    @Environment(\.dismiss) private var dismiss
    /// 選択中のトランスミッション判定モードドラフトです。
    @State private var draftMode: TransmissionKindSelection
    /// ファイナルギア比の入力ドラフト文字列です。
    @State private var draftFinalDriveText: String
    /// 各変速段ギア比の入力ドラフト文字列配列です。
    @State private var draftGearRatioTexts: [String]
    /// タイヤ外周長（m）の入力ドラフト文字列です。
    @State private var draftTireCircumferenceText: String
    /// ローカル入力検証エラーキーです。
    @State private var validationErrorKey: String?
    /// このシートから明示保存操作を実行したかを示します。
    @State private var didSubmitSave = false

    /// 初期プロフィールからローカル `@State` ドラフトを初期化します。
    ///
    /// 責務: シート表示開始時の値だけをドラフトへ取り込み、外部再同期による編集中上書きを防止します。
    init(
        initialProfile: TransmissionAnalysisProfile?,
        isSaving: Bool,
        failureKey: String?,
        onSave: @escaping (TransmissionAnalysisProfile?) -> Void,
        onDismissError: @escaping () -> Void
    ) {
        self.isSaving = isSaving
        self.failureKey = failureKey
        self.onSave = onSave
        self.onDismissError = onDismissError
        self.existingPresetCode = initialProfile?.presetCode

        _draftMode = State(initialValue: initialProfile?.mode ?? .auto)
        _draftFinalDriveText = State(
            initialValue: initialProfile?.finalDriveRatio.map { String(format: "%.3f", $0) } ?? ""
        )
        _draftGearRatioTexts = State(
            initialValue: (initialProfile?.gearRatios ?? []).map { String(format: "%.3f", $0) }
        )
        _draftTireCircumferenceText = State(
            initialValue: initialProfile?.tireCircumferenceMeters.map { String(format: "%.3f", $0) } ?? ""
        )
    }

    /// 設定編集シートを描画します。
    ///
    /// 責務: モード選択・数値入力・ギア比追加削除・エラーバナー・明示保存操作を提供します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            sheetHeader
            if let activeErrorKey {
                errorBanner(activeErrorKey)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                    modePickerSection
                    drivetrainGeometrySection
                    if draftMode != .cvt {
                        gearRatiosSection
                    }
                }
                .padding(.vertical, DesignSpacingTokens.xs)
            }
            Divider().overlay(DesignColorTokens.separatorSubtle)
            footerButtons
        }
        .padding(DesignSpacingTokens.lg)
        .frame(
            minWidth: MacOSAnalysisMetrics.drivetrainProfileSheetMinWidth,
            idealWidth: MacOSAnalysisMetrics.drivetrainProfileSheetIdealWidth,
            maxWidth: MacOSAnalysisMetrics.drivetrainProfileSheetMaxWidth,
            minHeight: MacOSAnalysisMetrics.drivetrainProfileSheetMinHeight,
            idealHeight: MacOSAnalysisMetrics.drivetrainProfileSheetIdealHeight,
            maxHeight: MacOSAnalysisMetrics.drivetrainProfileSheetMaxHeight
        )
        .background(DesignColorTokens.backgroundPrimary)
        .onChange(of: isSaving) { oldValue, newValue in
            handleSavingTransition(wasSaving: oldValue, nowSaving: newValue)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-drivetrain-profile-sheet")
    }

    /// シート見出しと自動推定復帰ボタンの行です。
    private var sheetHeader: some View {
        HStack {
            Text(LocalizedStringKey("analysis.drivetrain.profile.sheet_title"))
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            Button(LocalizedStringKey("analysis.drivetrain.profile.reset_auto")) {
                validationErrorKey = nil
                didSubmitSave = true
                onSave(nil)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(isSaving)
            .accessibilityIdentifier("macos-drivetrain-profile-reset")
        }
    }

    /// トランスミッション判定モード選択ブロックです。
    private var modePickerSection: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey("analysis.drivetrain.profile.mode_title"))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
            Picker(LocalizedStringKey("analysis.drivetrain.profile.mode_title"), selection: $draftMode) {
                ForEach(TransmissionKindSelection.allCases, id: \.self) { mode in
                    Text(LocalizedStringKey(mode.localizationKey)).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    /// ファイナルギア比・タイヤ外周長の任意入力ブロックです。
    private var drivetrainGeometrySection: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey("analysis.drivetrain.profile.geometry_title"))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
            labeledDecimalField(
                titleKey: "analysis.drivetrain.profile.final_drive",
                placeholder: "4.100",
                text: $draftFinalDriveText
            )
            labeledDecimalField(
                titleKey: "analysis.drivetrain.profile.tire_circumference",
                placeholder: "1.990",
                text: $draftTireCircumferenceText
            )
        }
        .padding(DesignSpacingTokens.md)
        .designSurface(.contentGrouped(cornerRadius: DesignRadiusTokens.standard))
    }

    /// 各変速段ギア比の追加・編集・削除ブロックです。
    private var gearRatiosSection: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack {
                Text(LocalizedStringKey("analysis.drivetrain.profile.gear_ratios"))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: 0)
                Button {
                    draftGearRatioTexts.append("")
                } label: {
                    Label(LocalizedStringKey("analysis.drivetrain.profile.add_gear"), systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isSaving)
            }
            if draftGearRatioTexts.isEmpty {
                Text(LocalizedStringKey("analysis.drivetrain.profile.gear_ratios_empty"))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            } else {
                ForEach(draftGearRatioTexts.indices, id: \.self) { index in
                    gearRatioRow(index: index)
                }
            }
        }
        .padding(DesignSpacingTokens.md)
        .designSurface(.contentGrouped(cornerRadius: DesignRadiusTokens.standard))
    }

    /// 1 変速段分のギア比入力行を構築します。
    ///
    /// 責務: 段数インデックス表記・数値入力枠・削除ボタンを 1 行に配置します。
    private func gearRatioRow(index: Int) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text(verbatim: "\(index + 1)G")
                .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .frame(width: 32, alignment: .leading)
            TextField("3.626", text: bindingForGearRatio(at: index))
                .textFieldStyle(.roundedBorder)
                .designNumericFont(DesignTypographyTokens.body)
            Button(role: .destructive) {
                if draftGearRatioTexts.indices.contains(index) {
                    draftGearRatioTexts.remove(at: index)
                }
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.plain)
            .foregroundStyle(DesignColorTokens.destructiveRed)
            .disabled(isSaving)
            .accessibilityLabel(Text(LocalizedStringKey("analysis.drivetrain.profile.remove_gear")))
        }
    }

    /// ラベル付き小数入力行を生成します。
    ///
    /// 責務: 項目ラベルと等幅数字対応 `TextField` を横並びに配置します。
    private func labeledDecimalField(
        titleKey: String,
        placeholder: String,
        text: Binding<String>
    ) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Spacer(minLength: DesignSpacingTokens.sm)
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .designNumericFont(DesignTypographyTokens.body)
                .frame(width: 140)
        }
    }

    /// 入力検証または保存失敗エラーバナーを構築します。
    ///
    /// 責務: シート内の編集状態を保ったままユーザーへ失敗理由を明示します。
    private func errorBanner(_ key: String) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(DesignColorTokens.destructiveRed)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(key))
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            Button {
                validationErrorKey = nil
                onDismissError()
            } label: {
                Image(systemName: "xmark")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(LocalizedStringKey("common.close")))
        }
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.destructiveRed.opacity(0.12), in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// キャンセル・保存操作フッターです。
    private var footerButtons: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            if isSaving {
                ProgressView()
                    .controlSize(.small)
                Text(LocalizedStringKey("analysis.drivetrain.profile.saving"))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: 0)
            Button(LocalizedStringKey("analysis.drivetrain.profile.cancel")) {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            .disabled(isSaving)
            Button(LocalizedStringKey("analysis.drivetrain.profile.save")) {
                submitDraft()
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .keyboardShortcut(.defaultAction)
            .disabled(isSaving)
            .accessibilityIdentifier("macos-drivetrain-profile-save")
        }
    }

    /// ドラフト配列への安全なインデックスバインディングを返します。
    ///
    /// 責務: 削除操作に伴う範囲外アクセスを防ぎつつ文字列編集を反映します。
    private func bindingForGearRatio(at index: Int) -> Binding<String> {
        Binding(
            get: { draftGearRatioTexts.indices.contains(index) ? draftGearRatioTexts[index] : "" },
            set: { newValue in
                if draftGearRatioTexts.indices.contains(index) {
                    draftGearRatioTexts[index] = newValue
                }
            }
        )
    }

    /// ドラフト入力を検証し、妥当なら明示保存アクションを呼び出します。
    ///
    /// 責務: 正の有限小数のみを受け入れ、不正入力時はローカルエラーを表示して保存を中断します。
    private func submitDraft() {
        guard let finalDrive = parseOptionalPositive(draftFinalDriveText),
              let tire = parseOptionalPositive(draftTireCircumferenceText),
              let ratios = parseGearRatios() else {
            validationErrorKey = "analysis.drivetrain.profile.validation_error"
            return
        }
        validationErrorKey = nil
        didSubmitSave = true
        let profile = TransmissionAnalysisProfile(
            mode: draftMode,
            finalDriveRatio: finalDrive,
            gearRatios: draftMode == .cvt ? [] : ratios,
            tireCircumferenceMeters: tire,
            presetCode: existingPresetCode
        )
        onSave(profile)
    }

    /// 保存中フラグの終了遷移を監視し、成功時のみシートを閉じます。
    ///
    /// 責務: 保存失敗時はシートを閉じずドラフトとエラーバナーを保持します。
    private func handleSavingTransition(wasSaving: Bool, nowSaving: Bool) {
        guard wasSaving, !nowSaving, didSubmitSave else { return }
        didSubmitSave = false
        if failureKey == nil {
            dismiss()
        }
    }

    /// 任意入力文字列を正の有限値（空欄時は `.some(nil)`、不正時は `nil`）へ解析します。
    ///
    /// 責務: 空欄と不正文字列を区別し、入力検証に利用します。
    private func parseOptionalPositive(_ text: String) -> Double?? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .some(nil) }
        guard let value = Double(trimmed.replacingOccurrences(of: ",", with: ".")),
              value.isFinite,
              value > 0 else {
            return nil
        }
        return .some(value)
    }

    /// 各段ギア比入力文字列配列を正の有限値配列へ変換します。
    ///
    /// 責務: 空行は無視し、値がある行がすべて正の有限値の場合のみ配列を返します。
    private func parseGearRatios() -> [Double]? {
        guard draftMode != .cvt else { return [] }
        var result: [Double] = []
        for raw in draftGearRatioTexts {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            guard let value = Double(trimmed.replacingOccurrences(of: ",", with: ".")),
                  value.isFinite,
                  value > 0 else {
                return nil
            }
            result.append(value)
        }
        return result
    }

    /// 表示優先度の高いエラーキーを返します。
    private var activeErrorKey: String? {
        validationErrorKey ?? failureKey
    }
}
#endif
