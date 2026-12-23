#if os(iOS)
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import ZD8Domain

/// iPhone で書類スキャン・写真ライブラリ・画像/PDF ファイルから端末内 OCR 諸元抽出を開始するビューです。
struct IOSVehicleSpecificationDocumentOCRTab: View {
    /// 現在の編集中プロフィールです。
    let currentProfile: VehicleProfile
    /// 補完処理の実行中フラグです。
    let isBusy: Bool
    /// ローカル入力読み込み失敗時の通知・クリアコールバックです。
    let onLocalFailure: (String?) -> Void
    /// 操作通知クロージャです。
    let send: (VehicleManagementAction) -> Void

    /// 写真ライブラリ選択状態です。
    @State private var selectedPhotoItem: PhotosPickerItem?
    /// 写真ライブラリ非同期読み込みタスクです。
    @State private var photoLoadingTask: Task<Void, Never>?
    /// 写真データの非同期読み込み中フラグです。
    @State private var isPreparingInput = false
    /// ファイルインポータ表示状態です。
    @State private var isFileImporterPresented = false
    /// 書類スキャナカメラ表示状態です。
    @State private var isScannerPresented = false

    /// 入力手段を無効化すべきかを返します。
    private var isInputDisabled: Bool {
        isBusy || isPreparingInput
    }

    /// 原本非保存の安心注記と 3 通りの書類入力手段を表示します。
    ///
    /// 責務: スキャナ対応可否を安全に判定し、選んだ画像・PDF の原本を保持せず OCR アクションへ渡します。
    var body: some View {
        Form {
            privacyNoticeSection
            inputOptionsSection
        }
        .formStyle(.grouped)
        .onChange(of: selectedPhotoItem) { _, item in
            guard let item else { return }
            selectedPhotoItem = nil
            onLocalFailure(nil)
            photoLoadingTask?.cancel()
            isPreparingInput = true
            photoLoadingTask = Task {
                await handlePickedPhoto(item)
            }
        }
        .onDisappear {
            photoLoadingTask?.cancel()
            photoLoadingTask = nil
            isPreparingInput = false
        }
        .fileImporter(isPresented: $isFileImporterPresented, allowedContentTypes: [.pdf, .image]) { result in
            handleImportedFile(result)
        }
        .fullScreenCover(isPresented: $isScannerPresented) {
            IOSVehicleDocumentScannerView(
                onScan: { source in
                    isScannerPresented = false
                    onLocalFailure(nil)
                    send(.specificationDocumentOCRRequested(source: source, currentProfile: currentProfile))
                },
                onCancel: {
                    isScannerPresented = false
                },
                onFailure: {
                    isScannerPresented = false
                    onLocalFailure("garage.spec_lookup.error.ocr_failed")
                }
            )
            .ignoresSafeArea()
        }
    }

    /// 原本非保存および端末内 PII 除去を案内する安心注記セクションです。
    private var privacyNoticeSection: some View {
        Section {
            DesignStatusNoticeRow(
                systemImage: "lock.shield.fill",
                iconColor: DesignColorTokens.accentCyan,
                titleKey: "garage.spec_lookup.ocr.privacy_title",
                messageKey: "garage.spec_lookup.ocr.privacy_message"
            )
            .padding(.vertical, DesignSpacingTokens.xs)
        }
    }

    /// カメラスキャン・写真ライブラリ・ファイル選択ボタンを配置するセクションです。
    private var inputOptionsSection: some View {
        Section {
            scannerRow
            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                Label("garage.spec_lookup.ocr.pick_photo", systemImage: "photo.on.rectangle")
                    .foregroundStyle(DesignColorTokens.accentCyan)
            }
            .disabled(isInputDisabled)
            .accessibilityIdentifier("ios-spec-lookup-ocr-photos")

            Button {
                isFileImporterPresented = true
            } label: {
                Label("garage.spec_lookup.ocr.pick_file", systemImage: "doc.badge.plus")
                    .foregroundStyle(DesignColorTokens.accentCyan)
            }
            .disabled(isInputDisabled)
            .accessibilityIdentifier("ios-spec-lookup-ocr-file")
        } header: {
            Text("garage.spec_lookup.ocr.sources_header")
        } footer: {
            Text("garage.spec_lookup.ocr.supported_formats")
        }
    }

    /// 書類カメラ対応端末ではスキャンボタン、Simulator 等非対応時は案内表示を出します。
    @ViewBuilder
    private var scannerRow: some View {
        if IOSVehicleDocumentScannerView.isSupported {
            Button {
                isScannerPresented = true
            } label: {
                Label("garage.spec_lookup.ocr.scan_document", systemImage: "doc.text.viewfinder")
                    .foregroundStyle(DesignColorTokens.accentCyan)
            }
            .disabled(isInputDisabled)
            .accessibilityIdentifier("ios-spec-lookup-ocr-scan")
        } else {
            Label("garage.spec_lookup.ocr.scanner_unavailable", systemImage: "camera.metering.unknown")
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .accessibilityIdentifier("ios-spec-lookup-ocr-scan-unavailable")
        }
    }

    /// 写真ライブラリから選んだ画像データを読み込み、OCR 抽出を起動します。
    ///
    /// 責務: 非同期読込中のキャンセルを安全に無視し、有効データのみ OCR 要求へ渡します。
    private func handlePickedPhoto(_ item: PhotosPickerItem) async {
        defer {
            isPreparingInput = false
            photoLoadingTask = nil
        }
        do {
            let data = try await item.loadTransferable(type: Data.self)
            guard !Task.isCancelled else { return }
            guard let data, !data.isEmpty else {
                onLocalFailure("garage.spec_lookup.error.ocr_unreadable")
                return
            }
            send(.specificationDocumentOCRRequested(source: .data(data, kind: .image), currentProfile: currentProfile))
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            onLocalFailure("garage.spec_lookup.error.ocr_unreadable")
        }
    }

    /// ファイルインポータで選ばれた画像または PDF を種別判定して OCR 抽出を起動します。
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
}
#endif
