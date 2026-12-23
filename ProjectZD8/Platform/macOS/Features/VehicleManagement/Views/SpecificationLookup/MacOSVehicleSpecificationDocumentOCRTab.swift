#if os(macOS)
import SwiftUI
import UniformTypeIdentifiers
import ZD8Domain

/// macOS で画像・PDF ファイル選択およびドラッグ＆ドロップから端末内 OCR 諸元抽出を開始するビューです。
struct MacOSVehicleSpecificationDocumentOCRTab: View {
    /// 現在の編集中プロフィールです。
    let currentProfile: VehicleProfile
    /// 補完処理の実行中フラグです。
    let isBusy: Bool
    /// ローカル入力読み込み失敗時の通知・クリアコールバックです。
    let onLocalFailure: (String?) -> Void
    /// 操作通知クロージャです。
    let send: (VehicleManagementAction) -> Void

    /// ファイル選択ダイアログ表示状態です。
    @State private var isFileImporterPresented = false
    /// ドロップ領域のハイライト状態です。
    @State private var isDropTargeted = false
    /// ドロップ項目の非同期読み込みタスクです。
    @State private var dropLoadingTask: Task<Void, Never>?
    /// ドロップ入力の非同期読み込み中フラグです。
    @State private var isPreparingInput = false

    /// 入力手段を無効化すべきかを返します。
    private var isInputDisabled: Bool {
        isBusy || isPreparingInput
    }

    /// 原本非保存の安心注記・ドラッグ＆ドロップ領域・ファイル選択ボタンを描画します。
    ///
    /// 責務: カメラ権限を使用せず画像・PDF のファイル入力とドロップ入力のみを受け付け、原本を保存せず OCR へ引き渡します。
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                privacyNoticeCard
                dropAndImportCard
            }
            .padding(DesignSpacingTokens.lg)
        }
        .onDisappear {
            dropLoadingTask?.cancel()
            dropLoadingTask = nil
            isPreparingInput = false
        }
        .fileImporter(isPresented: $isFileImporterPresented, allowedContentTypes: [.pdf, .image]) { result in
            handleImportedFile(result)
        }
    }

    /// 原本非保存および端末内 PII 除去を案内する安心注記カードです。
    private var privacyNoticeCard: some View {
        DesignStatusNoticeRow(
            systemImage: "lock.shield.fill",
            iconColor: DesignColorTokens.accentCyan,
            titleKey: "garage.spec_lookup.ocr.privacy_title",
            messageKey: "garage.spec_lookup.ocr.privacy_message"
        )
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// ドラッグ＆ドロップおよびファイル選択ボタンの領域です。
    private var dropAndImportCard: some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.lg)
        let borderColor = isDropTargeted ? DesignColorTokens.accentCyan : DesignColorTokens.separator
        let backgroundColor = isDropTargeted
            ? DesignColorTokens.accentCyan.opacity(0.08)
            : DesignColorTokens.backgroundElevated

        return VStack(spacing: DesignSpacingTokens.md) {
            Image(systemName: "doc.viewfinder")
                .font(.system(size: 36, weight: .semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
                .accessibilityHidden(true)

            Text("garage.spec_lookup.ocr.drop_title")
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            Text("garage.spec_lookup.ocr.supported_formats")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .multilineTextAlignment(.center)

            Button {
                isFileImporterPresented = true
            } label: {
                Label("garage.spec_lookup.ocr.pick_file", systemImage: "doc.badge.plus")
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .controlSize(.large)
            .disabled(isInputDisabled)
            .accessibilityIdentifier("macos-spec-lookup-ocr-file")
        }
        .padding(DesignSpacingTokens.xl)
        .frame(maxWidth: .infinity, minHeight: 220)
        .background(backgroundColor, in: shape)
        .overlay {
            shape.strokeBorder(
                borderColor,
                style: StrokeStyle(lineWidth: isDropTargeted ? 2 : 1, dash: [6, 4])
            )
        }
        .onDrop(of: [.fileURL, .pdf, .image], isTargeted: $isDropTargeted) { providers in
            handleDroppedProviders(providers)
        }
        .accessibilityIdentifier("macos-spec-lookup-ocr-dropzone")
    }

    /// ファイルインポータから選ばれた画像または PDF を OCR 抽出へ渡します。
    ///
    /// 責務: 非対応種別を拒否し、対応 PDF/画像のみ OCR 抽出へ渡します。
    private func handleImportedFile(_ result: Result<URL, any Error>) {
        guard case let .success(url) = result else { return }
        onLocalFailure(nil)
        guard let kind = VehicleSpecificationLookupPresentation.documentKind(for: url) else {
            onLocalFailure("garage.spec_lookup.error.ocr_unreadable")
            return
        }
        send(.specificationDocumentOCRRequested(source: .fileURL(url, kind: kind), currentProfile: currentProfile))
    }

    /// ドラッグ＆ドロップされた項目を非同期で読み込み、OCR 抽出へ渡します。
    ///
    /// 責務: 画面離脱や二重ドロップによる競合を防ぎ、有効入力のみ OCR 抽出へ渡します。
    private func handleDroppedProviders(_ providers: [NSItemProvider]) -> Bool {
        guard !isInputDisabled, let provider = providers.first else { return false }
        let supportedTypes = [UTType.fileURL.identifier, UTType.pdf.identifier, UTType.image.identifier]
        guard supportedTypes.contains(where: { provider.hasItemConformingToTypeIdentifier($0) }) else {
            return false
        }
        onLocalFailure(nil)
        dropLoadingTask?.cancel()
        isPreparingInput = true
        dropLoadingTask = Task { @MainActor in
            defer {
                isPreparingInput = false
                dropLoadingTask = nil
            }
            let source = await loadDocumentSource(from: provider)
            guard !Task.isCancelled else { return }
            if let source {
                send(.specificationDocumentOCRRequested(source: source, currentProfile: currentProfile))
            } else {
                onLocalFailure("garage.spec_lookup.error.ocr_unreadable")
            }
        }
        return true
    }

    /// `NSItemProvider` から安全な `VehicleDocumentSource` を読み込みます。
    ///
    /// 責務: ファイル URL を優先解決し、メモリ上データの場合も PDF/画像を判別して受け渡します。
    private func loadDocumentSource(from provider: NSItemProvider) async -> VehicleDocumentSource? {
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
           let url = await loadFileURL(from: provider),
           let kind = VehicleSpecificationLookupPresentation.documentKind(for: url) {
            return .fileURL(url, kind: kind)
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier),
           let data = await loadData(from: provider, typeIdentifier: UTType.pdf.identifier) {
            return .data(data, kind: .pdf)
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier),
           let data = await loadData(from: provider, typeIdentifier: UTType.image.identifier) {
            return .data(data, kind: .image)
        }
        return nil
    }

    /// 指定 UTType のバイナリデータを `NSItemProvider` から読み込みます。
    ///
    /// 責務: `loadDataRepresentation` コールバックを `async` 値へ変換します。
    private func loadData(from provider: NSItemProvider, typeIdentifier: String) async -> Data? {
        await withCheckedContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier: typeIdentifier) { data, _ in
                continuation.resume(returning: data)
            }
        }
    }

    /// ファイル URL を `NSItemProvider` から読み込みます。
    ///
    /// 責務: `loadItem` で取得した URL または URL データ表現を解決します。
    private func loadFileURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                if let url = item as? URL {
                    continuation.resume(returning: url)
                } else if let data = item as? Data,
                          let url = URL(dataRepresentation: data, relativeTo: nil) {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}
#endif
