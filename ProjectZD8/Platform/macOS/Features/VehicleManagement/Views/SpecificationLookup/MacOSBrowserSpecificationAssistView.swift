#if os(macOS)
import AppKit
import SwiftUI
import ZD8Domain

/// macOS で既定ブラウザ起動と手動貼付（HTTPS URL / 選択テキスト）から車両諸元を構造化抽出するビューです（`WKWebView` 不使用）。
struct MacOSBrowserSpecificationAssistView: View {
    /// ブラウザ補助タブの入力フォーム状態です。
    @Binding var form: VehicleSpecificationBrowserAssistSupport.Form
    /// 抽出比較の基準となる編集中プロフィールです。
    let currentProfile: VehicleProfile
    /// 補完処理の実行中フラグです。
    let isBusy: Bool
    /// ローカル入力検証失敗時の通知コールバックです。
    let onLocalFailure: (String?) -> Void
    /// 操作通知クロージャです。
    let send: (VehicleManagementAction) -> Void

    /// 自動取得なし注意カード・既定ブラウザ起動カード・URL 抽出カード・選択テキスト抽出カードを描画します。
    ///
    /// 責務: `WKWebView` を使わず `NSWorkspace.shared.open` と手動貼付のみで安全なブラウザ補助連携を提供します。
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                nonAutoCaptureNoticeCard
                browserLaunchCard
                urlExtractionCard
                pastedTextExtractionCard
            }
            .padding(DesignSpacingTokens.lg)
        }
    }

    /// 自動取得なし・HTTPS 限定・`robots.txt` 遵守を明示する注意カードです。
    private var nonAutoCaptureNoticeCard: some View {
        DesignStatusNoticeRow(
            systemImage: "hand.raised.fill",
            iconColor: DesignColorTokens.accentCyan,
            titleKey: "garage.spec_lookup.browser.notice_title",
            messageKey: "garage.spec_lookup.browser.notice_message"
        )
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        .accessibilityIdentifier("macos-spec-lookup-browser-notice")
    }

    /// 既定ブラウザで検索ページまたは HTTPS URL を開くカードです。
    private var browserLaunchCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            Text("garage.spec_lookup.browser.launch_header")
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            TextField("garage.spec_lookup.browser.search_placeholder", text: $form.searchOrURLText)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("macos-spec-lookup-browser-search-field")

            Text("garage.spec_lookup.browser.launch_footer")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)

            HStack {
                Spacer(minLength: 0)
                Button {
                    openInDefaultBrowser()
                } label: {
                    Label("garage.spec_lookup.browser.open_default_browser", systemImage: "safari")
                }
                .buttonStyle(.bordered)
                .tint(DesignColorTokens.accentCyan)
                .controlSize(.large)
                .disabled(isBusy)
                .accessibilityIdentifier("macos-spec-lookup-browser-open")
            }
        }
        .padding(DesignSpacingTokens.lg)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// コピーした HTTPS URL から本文を取得し諸元を抽出するカードです。
    private var urlExtractionCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            Text("garage.spec_lookup.browser.url_header")
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            HStack(spacing: DesignSpacingTokens.sm) {
                TextField("garage.spec_lookup.browser.url_placeholder", text: $form.pageURLText)
                    .textFieldStyle(.roundedBorder)
                    .font(DesignTypographyTokens.body.monospaced())
                    .accessibilityIdentifier("macos-spec-lookup-browser-url-field")

                urlPasteButton(
                    accessibilityLabelKey: "garage.spec_lookup.browser.paste_url",
                    identifier: "macos-spec-lookup-browser-paste-url"
                ) { pastedURL in
                    form.pageURLText = pastedURL
                }
            }

            Text("garage.spec_lookup.browser.url_footer")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)

            HStack {
                Spacer(minLength: 0)
                Button {
                    onLocalFailure(nil)
                    send(
                        .webPageURLSpecificationExtractionRequested(
                            urlText: form.pageURLText,
                            currentProfile: currentProfile
                        )
                    )
                } label: {
                    Label("garage.spec_lookup.browser.extract_url", systemImage: "link.badge.plus")
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignColorTokens.accentCyan)
                .controlSize(.large)
                .disabled(!form.canExtractFromURL || isBusy)
                .accessibilityIdentifier("macos-spec-lookup-browser-extract-url")
            }
        }
        .padding(DesignSpacingTokens.lg)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// コピーした選択テキスト（＋任意出典 URL）から諸元を抽出するカードです。
    private var pastedTextExtractionCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text("garage.spec_lookup.browser.text_header")
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: DesignSpacingTokens.sm)
                textPasteButton(
                    accessibilityLabelKey: "garage.spec_lookup.browser.paste_text",
                    identifier: "macos-spec-lookup-browser-paste-text"
                ) { pastedText in
                    form.pastedText = pastedText
                }
            }

            pastedTextEditorBlock

            HStack(spacing: DesignSpacingTokens.sm) {
                TextField("garage.spec_lookup.browser.source_url_optional_placeholder", text: $form.pastedSourceURLText)
                    .textFieldStyle(.roundedBorder)
                    .font(DesignTypographyTokens.subheadline.monospaced())
                    .accessibilityIdentifier("macos-spec-lookup-browser-source-url-field")

                urlPasteButton(
                    accessibilityLabelKey: "garage.spec_lookup.browser.paste_source_url",
                    identifier: "macos-spec-lookup-browser-paste-source-url"
                ) { pastedURL in
                    form.pastedSourceURLText = pastedURL
                }
            }

            Text("garage.spec_lookup.browser.text_footer")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)

            HStack {
                Spacer(minLength: 0)
                Button {
                    onLocalFailure(nil)
                    send(
                        .pastedTextSpecificationExtractionRequested(
                            text: form.pastedText,
                            sourceURLText: form.pastedSourceURLText,
                            currentProfile: currentProfile
                        )
                    )
                } label: {
                    Label("garage.spec_lookup.browser.extract_text", systemImage: "doc.text.magnifyingglass")
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignColorTokens.accentCyan)
                .controlSize(.large)
                .disabled(!form.canExtractFromPastedText || isBusy)
                .accessibilityIdentifier("macos-spec-lookup-browser-extract-text")
            }
        }
        .padding(DesignSpacingTokens.lg)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 選択テキスト入力欄と枠線・プレースホルダーです。
    private var pastedTextEditorBlock: some View {
        let editorShape = DesignRadiusTokens.shape(DesignRadiusTokens.sm)
        return ZStack(alignment: .topLeading) {
            if form.pastedText.isEmpty {
                Text("garage.spec_lookup.browser.text_placeholder")
                    .font(DesignTypographyTokens.body)
                    .foregroundStyle(DesignColorTokens.textTertiary)
                    .padding(DesignSpacingTokens.sm)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            TextEditor(text: $form.pastedText)
                .font(DesignTypographyTokens.body)
                .scrollContentBackground(.hidden)
                .padding(DesignSpacingTokens.xs)
                .frame(minHeight: 120)
                .accessibilityLabel("garage.spec_lookup.browser.text_header")
                .accessibilityIdentifier("macos-spec-lookup-browser-text-editor")
        }
        .background(DesignColorTokens.backgroundGrouped, in: editorShape)
        .overlay {
            editorShape.strokeBorder(DesignColorTokens.separator, lineWidth: 1)
        }
    }

    /// URL 入力欄向けの `PasteButton` を構築します。
    ///
    /// 責務: クリップボード文字列配列から有効 URL を正規化し、通信を伴わず入力欄への反映のみを行います。
    private func urlPasteButton(
        accessibilityLabelKey: String,
        identifier: String,
        apply: @escaping (String) -> Void
    ) -> some View {
        pasteButton(accessibilityLabelKey: accessibilityLabelKey, identifier: identifier) { payloads in
            guard let normalized = VehicleSpecificationBrowserAssistSupport.normalizedPastedURL(from: payloads) else {
                return
            }
            onLocalFailure(nil)
            apply(normalized)
        }
    }

    /// 選択テキスト入力欄向けの `PasteButton` を構築します。
    ///
    /// 責務: クリップボード文字列配列から非空テキストを正規化し、通信を伴わず入力欄への反映のみを行います。
    private func textPasteButton(
        accessibilityLabelKey: String,
        identifier: String,
        apply: @escaping (String) -> Void
    ) -> some View {
        pasteButton(accessibilityLabelKey: accessibilityLabelKey, identifier: identifier) { payloads in
            guard let normalized = VehicleSpecificationBrowserAssistSupport.normalizedPastedText(from: payloads) else {
                return
            }
            onLocalFailure(nil)
            apply(normalized)
        }
    }

    /// システム標準の `PasteButton` を共通スタイル・アクセシビリティ設定付きで返します。
    ///
    /// 責務: 実行中無効化、アクセント色、VoiceOver 用ラベルおよび UI テスト識別子を統一付与します。
    private func pasteButton(
        accessibilityLabelKey: String,
        identifier: String,
        onPaste: @escaping ([String]) -> Void
    ) -> some View {
        PasteButton(payloadType: String.self, onPaste: onPaste)
            .tint(DesignColorTokens.accentCyan)
            .disabled(isBusy)
            .accessibilityLabel(Text(LocalizedStringKey(accessibilityLabelKey)))
            .accessibilityIdentifier(identifier)
    }

    /// 入力キーワードまたは HTTPS URL を検証して macOS の既定ブラウザを起動します。
    ///
    /// 責務: `NSWorkspace.shared.open` へ安全な HTTPS URL のみを引き渡し、アプリ内ブラウザ表示は行いません。
    private func openInDefaultBrowser() {
        onLocalFailure(nil)
        switch VehicleSpecificationBrowserAssistSupport.resolveBrowserLaunchTarget(
            input: form.searchOrURLText,
            fallbackProfile: currentProfile
        ) {
        case let .url(url):
            if !NSWorkspace.shared.open(url) {
                onLocalFailure("garage.spec_lookup.error.browser_open_failed")
            }
        case .invalidURL:
            onLocalFailure("garage.spec_lookup.error.invalid_web_url")
        case .emptyQuery:
            onLocalFailure("garage.spec_lookup.error.browser_query_empty")
        }
    }
}
#endif
