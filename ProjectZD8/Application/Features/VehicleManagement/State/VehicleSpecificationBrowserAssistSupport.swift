import Foundation
import ZD8Domain

/// Safari / 既定ブラウザ補助連携（#22）の入力保持・安全 HTTPS 検索 URL 構築・入力判定を担う純粋ロジックです。
enum VehicleSpecificationBrowserAssistSupport {
    /// ブラウザ補助タブの入力フォーム状態です。
    struct Form: Equatable, Sendable {
        /// ブラウザで開く検索キーワードまたは直接入力した HTTPS URL です。
        var searchOrURLText: String
        /// ブラウザからコピーして貼付された抽出対象ページ URL です。
        var pageURLText: String
        /// ブラウザからコピーして貼付された選択テキスト本文です。
        var pastedText: String
        /// 選択テキスト貼付時の任意の参照元 URL です。
        var pastedSourceURLText: String

        /// 編集中プロフィールから初期キーワードを引き継いでフォームを生成します。
        ///
        /// 責務: VIN 等の PII を含めない車両キーワードだけを検索初期値へ引き継ぎます。
        /// - Parameter profile: 参照元となる編集中プロフィール。
        init(from profile: VehicleProfile?) {
            self.searchOrURLText = VehicleSpecificationBrowserAssistSupport.defaultSearchKeyword(from: profile)
            self.pageURLText = ""
            self.pastedText = ""
            self.pastedSourceURLText = ""
        }

        /// URL 貼付欄に抽出開始可能な非空入力があるかを返します。
        var canExtractFromURL: Bool {
            VehicleSpecificationBrowserAssistSupport.hasNonEmptyInput(pageURLText)
        }

        /// 選択テキスト貼付欄に抽出開始可能な非空入力があるかを返します。
        var canExtractFromPastedText: Bool {
            VehicleSpecificationBrowserAssistSupport.hasNonEmptyInput(pastedText)
        }
    }

    /// ブラウザ起動要求の解決結果です。
    enum BrowserLaunchTarget: Equatable, Sendable {
        /// 安全制約を満たす起動可能な HTTPS URL です。
        case url(URL)
        /// ユーザーが入力した URL 文字列が HTTPS 安全制約を満たさない状態です。
        case invalidURL
        /// 検索キーワードも URL も空のため起動できない状態です。
        case emptyQuery
    }

    /// 直接 URL と解釈すべきスキーム接頭辞です（`http:` や `javascript:` 等の危険スキームも検知して拒否するため）。
    private static let explicitSchemePrefixes = [
        "https:", "http:", "javascript:", "data:", "file:", "ftp:", "about:"
    ]

    /// プロフィールから VIN を除いた非 PII 車種検索キーワードを組み立てます。
    ///
    /// 責務: メーカー・車種名・型式・年式のみを空白連結し、VIN や識別子は一切含めません。
    /// - Parameter profile: 参照元となる編集中プロフィール。
    /// - Returns: 連結済みの検索キーワード。全項目空なら空文字列。
    static func defaultSearchKeyword(from profile: VehicleProfile?) -> String {
        guard let profile else { return "" }
        var parts = [profile.manufacturer, profile.name, profile.modelCode]
            .compactMap { nonEmptyTrimmed($0) }
        if let modelYear = profile.modelYear {
            parts.append(String(modelYear))
        }
        return parts.joined(separator: " ")
    }

    /// 検索キーワードまたは URL 入力とプロフィールから安全に開ける HTTPS URL を構築します。
    ///
    /// 責務: 明示 URL 入力時は HTTPS 安全検証を強制し、キーワード時は安全な HTTPS 検索 URL を組み立てます。
    /// - Parameters:
    ///   - input: ユーザーが入力した検索語または URL 文字列。
    ///   - fallbackProfile: 入力が空の場合に検索語生成へ使うプロフィール。
    /// - Returns: 検証済み URL または失敗理由を表す `BrowserLaunchTarget`。
    static func resolveBrowserLaunchTarget(
        input: String,
        fallbackProfile: VehicleProfile?
    ) -> BrowserLaunchTarget {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if looksLikeExplicitURL(trimmed) {
            guard let parsed = URL(string: trimmed),
                  let safeURL = VehicleSpecificationLookupPresentation.validatedSourceURL(parsed) else {
                return .invalidURL
            }
            return .url(safeURL)
        }

        let keyword = trimmed.isEmpty ? defaultSearchKeyword(from: fallbackProfile) : trimmed
        guard !keyword.isEmpty,
              let searchURL = buildSearchURL(for: keyword) else {
            return .emptyQuery
        }
        return .url(searchURL)
    }

    /// 非空テキスト入力の有無を判定します。
    ///
    /// 責務: 空白・改行のみの送信を抑止するためトリム後の空判定を行います。
    /// - Parameter rawText: 判定対象文字列。
    /// - Returns: 空白以外の文字が 1 文字以上含まれれば `true`。
    static func hasNonEmptyInput(_ rawText: String) -> Bool {
        !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// クリップボード等から受け取った文字列配列を URL 入力欄向けに正規化します。
    ///
    /// 責務: 最初に見つかった非空文字列の前後空白・改行のみを除去して返し、空入力時は `nil` を返して既存入力を保護します。
    /// - Parameter payloads: `PasteButton` 等から受け取った文字列配列。
    /// - Returns: トリム済みの先頭非空文字列。有効な文字列がなければ `nil`。
    static func normalizedPastedURL(from payloads: [String]) -> String? {
        payloads.lazy.compactMap { nonEmptyTrimmed($0) }.first
    }

    /// クリップボード等から受け取った文字列配列を選択テキスト入力欄向けに正規化します。
    ///
    /// 責務: 各要素の前後空白・改行を除去し、空要素を省いて改行で結合します（全要素が空なら `nil`）。
    /// - Parameter payloads: `PasteButton` 等から受け取った文字列配列。
    /// - Returns: 改行結合済みの非空テキスト。有効な文字列がなければ `nil`。
    static func normalizedPastedText(from payloads: [String]) -> String? {
        let lines = payloads.compactMap { nonEmptyTrimmed($0) }
        guard !lines.isEmpty else {
            return nil
        }
        return lines.joined(separator: "\n")
    }

    /// 検索キーワードから安全な HTTPS 検索 URL を組み立てます。
    ///
    /// 責務: `URLComponents` で安全にクエリエンコードし、`validatedSourceURL` を通過した URL のみ返します。
    private static func buildSearchURL(for keyword: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "www.google.com"
        components.path = "/search"
        components.queryItems = [URLQueryItem(name: "q", value: keyword)]
        return VehicleSpecificationLookupPresentation.validatedSourceURL(components.url)
    }

    /// 入力文字列がキーワードではなく明示的な URL 指定かを判定します。
    ///
    /// 責務: `http://` や `javascript:` 等の危険スキーム入力を検索語へ誤変換せず不正 URL として拒否できるようにします。
    private static func looksLikeExplicitURL(_ trimmedInput: String) -> Bool {
        guard !trimmedInput.isEmpty else { return false }
        if trimmedInput.contains("://") {
            return true
        }
        let lowered = trimmedInput.lowercased()
        return explicitSchemePrefixes.contains { lowered.hasPrefix($0) }
    }

    /// 前後空白を除去し、空文字列なら `nil` を返します。
    ///
    /// 責務: 空白のみのプロフィール項目を検索語から除外します。
    private static func nonEmptyTrimmed(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
