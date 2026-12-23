#if os(iOS)
import SwiftUI

/// iPhone の車両編集フォームで車両名称・メーカー・エンジン型式・VIN/OBD 識別子を入力・表示します。
struct IOSVehicleEditorIdentitySection: View {
    /// 車両名称のバインディングです。
    @Binding var name: String
    /// メーカー名のバインディングです。
    @Binding var manufacturer: String
    /// 車両型式のバインディングです。
    @Binding var modelCode: String
    /// エンジン型式のバインディングです。
    @Binding var engineModel: String
    /// 手動追加時に編集する VIN 文字列です。
    @Binding var vinInput: String
    /// 識別子行に表示するラベルキーです。
    let identifierLabelKey: String
    /// 読み取り専用時に表示する識別子文字列です。
    let readOnlyIdentifier: String
    /// VIN 入力を許可するかどうかです。
    let isVINEditable: Bool

    /// 基本情報セクションを Apple HIG の標準リスト行として描画します。
    ///
    /// 責務: 車両の基本識別項目を編集可能なテキスト欄または読み取り専用識別子行として提示します。
    var body: some View {
        Section {
            labeledTextField(titleKey: "garage.field.name", text: $name, capitalization: .words)
            labeledTextField(titleKey: "garage.field.manufacturer", text: $manufacturer, capitalization: .words)
            modelCodeRow
            labeledTextField(
                titleKey: "garage.field.engine_model",
                text: $engineModel,
                capitalization: .characters,
                disablesAutocorrection: true
            )
            identifierRow
        } header: {
            Text("garage.section.identity")
        } footer: {
            if isVINEditable {
                Text("garage.field.vin.manual_hint")
            }
        }
    }

    /// 車両型式コードの入力行を構築します。
    private var modelCodeRow: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Text("garage.field.model_code")
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .frame(minWidth: 100, alignment: .leading)
            TextField("garage.field.model_code.placeholder", text: $modelCode)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .designNumericFont(DesignTypographyTokens.body.monospaced())
                .multilineTextAlignment(.trailing)
                .accessibilityIdentifier("ios-vehicle-editor-model-code")
        }
    }

    /// 1 行分のラベル付きテキスト入力を構築します。
    ///
    /// 責務: フィールドラベルと入力値を 1 行に整理して視認性を高めます。
    /// - Parameters:
    ///   - titleKey: フィールド名のローカライズキー。
    ///   - text: 編集対象の文字列バインディング。
    ///   - capitalization: 自動大文字化設定。
    ///   - disablesAutocorrection: 自動修正を無効にするかどうか。
    /// - Returns: ラベル付き入力行。
    private func labeledTextField(
        titleKey: LocalizedStringKey,
        text: Binding<String>,
        capitalization: TextInputAutocapitalization,
        disablesAutocorrection: Bool = false
    ) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Text(titleKey)
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .frame(minWidth: 100, alignment: .leading)
            TextField(titleKey, text: text)
                .textInputAutocapitalization(capitalization)
                .autocorrectionDisabled(disablesAutocorrection)
                .multilineTextAlignment(.trailing)
        }
    }

    /// 手動登録時は編集可能 VIN 欄、それ以外は読み取り専用識別子行を表示します。
    @ViewBuilder
    private var identifierRow: some View {
        if isVINEditable {
            HStack(spacing: DesignSpacingTokens.md) {
                Text("garage.field.vin")
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .frame(minWidth: 100, alignment: .leading)
                TextField("garage.field.vin.placeholder", text: $vinInput)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .designNumericFont(DesignTypographyTokens.body.monospaced())
                    .multilineTextAlignment(.trailing)
            }
        } else {
            HStack(spacing: DesignSpacingTokens.md) {
                Text(LocalizedStringKey(identifierLabelKey))
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Spacer(minLength: DesignSpacingTokens.sm)
                Text(readOnlyIdentifier)
                    .designNumericFont(DesignTypographyTokens.callout.monospaced())
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .textSelection(.enabled)
            }
        }
    }
}
#endif
