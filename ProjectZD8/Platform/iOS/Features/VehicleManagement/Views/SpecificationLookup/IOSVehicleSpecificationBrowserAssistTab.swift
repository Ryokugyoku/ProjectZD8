#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone で Safari 閲覧補助と手動貼付（HTTPS URL / 選択テキスト）から車両諸元を構造化抽出するビューです。
struct IOSVehicleSpecificationBrowserAssistTab: View {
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

    /// Safari シートで開く検証済み HTTPS URL です。
    @State private var safariTargetURL: URL?
    /// Safari シート表示状態です。
    @State private var isSafariPresented = false

    /// 自動取得なし注意カード・Safari 起動・URL 抽出・選択テキスト抽出セクションを描画します。
    ///
    /// 責務: 自動取得を行わない手動貼付専用の Safari 連携 UI を提供します。
    var body: some View {
        Form {
            nonAutoCaptureNoticeSection
            safariLaunchSection
            urlExtractionSection
            pastedTextExtractionSection
        }
        .formStyle(.grouped)
        .scrollDismissesKeyboard(.interactively)
        .sheet(isPresented: $isSafariPresented) {
            if let safariTargetURL {
                IOSSafariSpecificationBrowserSheet(url: safariTargetURL)
                    .ignoresSafeArea()
            }
        }
    }

    /// 自動取得なし・HTTPS 限定・`robots.txt` 遵守を明示する注意セクションです。
    private var nonAutoCaptureNoticeSection: some View {
        Section {
            DesignStatusNoticeRow(
                systemImage: "hand.raised.fill",
                iconColor: DesignColorTokens.accentCyan,
                titleKey: "garage.spec_lookup.browser.notice_title",
                messageKey: "garage.spec_lookup.browser.notice_message"
            )
            .padding(.vertical, DesignSpacingTokens.xs)
            .accessibilityIdentifier("ios-spec-lookup-browser-notice")
        }
    }

    /// Safari で検索ページまたは HTTPS URL を開くセクションです。
    private var safariLaunchSection: some View {
        Section {
            TextField("garage.spec_lookup.browser.search_placeholder", text: $form.searchOrURLText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .keyboardType(.URL)
                .accessibilityIdentifier("ios-spec-lookup-browser-search-field")

            Button {
                openInSafari()
            } label: {
                Label("garage.spec_lookup.browser.open_safari", systemImage: "safari")
                    .foregroundStyle(DesignColorTokens.accentCyan)
            }
            .disabled(isBusy)
            .accessibilityIdentifier("ios-spec-lookup-browser-open")
        } header: {
            Text("garage.spec_lookup.browser.launch_header")
        } footer: {
            Text("garage.spec_lookup.browser.launch_footer")
        }
    }

    /// コピーした HTTPS URL から本文を取得し諸元を抽出するセクションです。
    private var urlExtractionSection: some View {
        Section {
            TextField("garage.spec_lookup.browser.url_placeholder", text: $form.pageURLText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .keyboardType(.URL)
                .font(DesignTypographyTokens.body.monospaced())
                .accessibilityIdentifier("ios-spec-lookup-browser-url-field")

            urlPasteButton(
                accessibilityLabelKey: "garage.spec_lookup.browser.paste_url",
                identifier: "ios-spec-lookup-browser-paste-url"
            ) { pastedURL in
                form.pageURLText = pastedURL
            }

            Button {
                onLocalFailure(nil)
                send(.webPageURLSpecificationExtractionRequested(urlText: form.pageURLText, currentProfile: currentProfile))
            } label: {
                Label("garage.spec_lookup.browser.extract_url", systemImage: "link.badge.plus")
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .disabled(!form.canExtractFromURL || isBusy)
            .accessibilityIdentifier("ios-spec-lookup-browser-extract-url")
        } header: {
            Text("garage.spec_lookup.browser.url_header")
        } footer: {
            Text("garage.spec_lookup.browser.url_footer")
        }
    }

    /// コピーした選択テキスト（＋任意出典 URL）から諸元を抽出するセクションです。
    private var pastedTextExtractionSection: some View {
        Section {
            pastedTextEditorRow

            textPasteButton(
                accessibilityLabelKey: "garage.spec_lookup.browser.paste_text",
                identifier: "ios-spec-lookup-browser-paste-text"
            ) { pastedText in
                form.pastedText = pastedText
            }

            TextField("garage.spec_lookup.browser.source_url_optional_placeholder", text: $form.pastedSourceURLText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .keyboardType(.URL)
                .font(DesignTypographyTokens.subheadline.monospaced())
                .accessibilityIdentifier("ios-spec-lookup-browser-source-url-field")

            urlPasteButton(
                accessibilityLabelKey: "garage.spec_lookup.browser.paste_source_url",
                identifier: "ios-spec-lookup-browser-paste-source-url"
            ) { pastedURL in
                form.pastedSourceURLText = pastedURL
            }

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
            .disabled(!form.canExtractFromPastedText || isBusy)
            .accessibilityIdentifier("ios-spec-lookup-browser-extract-text")
        } header: {
            Text("garage.spec_lookup.browser.text_header")
        } footer: {
            Text("garage.spec_lookup.browser.text_footer")
        }
    }

    /// 選択テキスト入力欄とプレースホルダーの行です。
    private var pastedTextEditorRow: some View {
        ZStack(alignment: .topLeading) {
            if form.pastedText.isEmpty {
                Text("garage.spec_lookup.browser.text_placeholder")
                    .font(DesignTypographyTokens.body)
                    .foregroundStyle(DesignColorTokens.textTertiary)
                    .padding(.top, 8)
                    .padding(.leading, 4)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            TextEditor(text: $form.pastedText)
                .frame(minHeight: 112)
                .font(DesignTypographyTokens.body)
                .accessibilityLabel("garage.spec_lookup.browser.text_header")
                .accessibilityIdentifier("ios-spec-lookup-browser-text-editor")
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

    /// 入力キーワードまたは HTTPS URL を検証して Safari シートを開きます。
    ///
    /// 責務: 非 HTTPS URL や空クエリを事前拒否し、安全な HTTPS URL のみ `SFSafariViewController` へ渡します。
    private func openInSafari() {
        onLocalFailure(nil)
        switch VehicleSpecificationBrowserAssistSupport.resolveBrowserLaunchTarget(
            input: form.searchOrURLText,
            fallbackProfile: currentProfile
        ) {
        case let .url(url):
            safariTargetURL = url
            isSafariPresented = true
        case .invalidURL:
            onLocalFailure("garage.spec_lookup.error.invalid_web_url")
        case .emptyQuery:
            onLocalFailure("garage.spec_lookup.error.browser_query_empty")
        }
    }
}
#endif
