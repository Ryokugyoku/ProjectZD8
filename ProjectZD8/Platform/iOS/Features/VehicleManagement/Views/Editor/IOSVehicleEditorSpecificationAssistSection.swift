#if os(iOS)
import SwiftUI

/// iPhone の車両編集フォーム内に「諸元を自動補完」「書類 OCR で読み取る」入口を提供するセクションです。
struct IOSVehicleEditorSpecificationAssistSection: View {
    /// 保存処理の実行中フラグです。
    let isSaving: Bool
    /// オフライン辞書検索から補完シートを開くコールバックです。
    let onOpenCatalogLookup: () -> Void
    /// 書類 OCR から補完シートを開くコールバックです。
    let onOpenDocumentOCR: () -> Void

    /// 車両諸元自動補完と書類 OCR の 2 つの起動行を描画します。
    ///
    /// 責務: ドラフトを上書きせず確認付きで補完シートを開く導線を標準フォーム行として提供します。
    var body: some View {
        Section {
            Button {
                onOpenCatalogLookup()
            } label: {
                Label("garage.editor.spec_lookup.catalog", systemImage: "sparkles")
                    .foregroundStyle(DesignColorTokens.accentCyan)
            }
            .disabled(isSaving)
            .accessibilityIdentifier("ios-vehicle-editor-spec-lookup")

            Button {
                onOpenDocumentOCR()
            } label: {
                Label("garage.editor.spec_lookup.ocr", systemImage: "doc.text.viewfinder")
                    .foregroundStyle(DesignColorTokens.accentCyan)
            }
            .disabled(isSaving)
            .accessibilityIdentifier("ios-vehicle-editor-ocr-lookup")
        } header: {
            Text("garage.editor.spec_lookup.section")
        } footer: {
            Text("garage.editor.spec_lookup.footer")
        }
    }
}
#endif
