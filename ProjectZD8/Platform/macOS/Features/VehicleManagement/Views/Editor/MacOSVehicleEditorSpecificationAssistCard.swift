#if os(macOS)
import SwiftUI

/// macOS 車両エディタ内に「諸元を自動補完」「書類 OCR で読み取る」入口を提供するカードです。
struct MacOSVehicleEditorSpecificationAssistCard: View {
    /// 保存処理の実行中フラグです。
    let isSaving: Bool
    /// オフライン辞書検索から補完シートを開くコールバックです。
    let onOpenCatalogLookup: () -> Void
    /// 書類 OCR から補完シートを開くコールバックです。
    let onOpenDocumentOCR: () -> Void

    /// 自動補完と書類 OCR の 2 つのアクションボタンをカード形式で描画します。
    ///
    /// 責務: 編集ドラフトを保持したまま車両諸元自動補完・書類 OCR シートを開く導線を提供します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(alignment: .center, spacing: DesignSpacingTokens.md) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("garage.editor.spec_lookup.section")
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    Text("garage.editor.spec_lookup.footer")
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                Spacer(minLength: DesignSpacingTokens.md)
                actionButtons
            }
        }
        .padding(DesignSpacingTokens.lg)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 自動補完と OCR 起動の横並びボタン群です。
    private var actionButtons: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Button {
                onOpenCatalogLookup()
            } label: {
                Label("garage.editor.spec_lookup.catalog", systemImage: "sparkles")
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .disabled(isSaving)
            .accessibilityIdentifier("macos-vehicle-editor-spec-lookup")

            Button {
                onOpenDocumentOCR()
            } label: {
                Label("garage.editor.spec_lookup.ocr", systemImage: "doc.text.viewfinder")
            }
            .buttonStyle(.bordered)
            .disabled(isSaving)
            .accessibilityIdentifier("macos-vehicle-editor-ocr-lookup")
        }
    }
}
#endif
