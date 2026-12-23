import Foundation
import UniformTypeIdentifiers
import ZD8Domain

/// iOS / macOS 共通で車両諸元補完シートと差分プレビューの入力整形・表示文言解決を担う純粋ロジックです。
enum VehicleSpecificationLookupPresentation {
    /// 車両諸元自動補完シート内で切り替える入力方法タブです。
    enum LookupTab: String, CaseIterable, Identifiable, Sendable {
        /// 内蔵オフライン車種辞書・外部ナレッジ検索および明示 NHTSA VIN 照会です。
        case catalog
        /// 端末内書類画像・PDF の OCR 抽出です。
        case documentOCR
        /// ブラウザ／Safari 補助による URL・選択テキスト抽出です。
        case browserAssist

        /// 一意識別子を返します。
        var id: String { rawValue }

        /// タブ見出しのローカライズキーを返します。
        var labelKey: String {
            switch self {
            case .catalog: return "garage.spec_lookup.tab.catalog"
            case .documentOCR: return "garage.spec_lookup.tab.ocr"
            case .browserAssist: return "garage.spec_lookup.tab.browser_assist"
            }
        }
    }

    /// オフライン車種辞書検索の入力フォーム状態です。
    struct CatalogSearchForm: Equatable, Sendable {
        /// メーカー名入力です。
        var manufacturer: String
        /// 車種名入力です。
        var name: String
        /// 車両型式コード入力です。
        var modelCode: String
        /// モデル年式入力（西暦 4 桁テキスト）です。
        var modelYearText: String
        /// VIN 入力（任意・オフライン判定専用）です。
        var vin: String

        /// 現在の編集中プロフィールから初期入力値を引き継いでフォームを生成します。
        ///
        /// 責務: 既に入力済みのメーカー・車種・型式・年式・VIN を再入力なしで検索条件へ引き継ぎます。
        /// - Parameter profile: 比較・参照元となる編集中プロフィール。
        init(from profile: VehicleProfile?) {
            self.manufacturer = profile?.manufacturer ?? ""
            self.name = profile?.name ?? ""
            self.modelCode = profile?.modelCode ?? ""
            if let year = profile?.modelYear {
                self.modelYearText = String(year)
            } else {
                self.modelYearText = ""
            }
            self.vin = profile?.vin ?? ""
        }

        /// 検索を実行するのに十分な入力が 1 項目以上あるかを返します。
        var canSearch: Bool {
            ![manufacturer, name, modelCode, modelYearText, vin]
                .allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }

        /// 現在のフォーム入力から外部送信を行わない検索クエリを生成します。
        ///
        /// 責務: 空白と全角数字を正規化し、常に `allowVINTransmission: false` かつ指定ロケール付きの検索条件を返します。
        /// - Parameter locale: 現在の表示ロケール。
        /// - Returns: オフライン辞書照会用の `VehicleSpecificationQuery`。
        func makeQuery(locale: Locale) -> VehicleSpecificationQuery {
            let trimmedYear = modelYearText.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalizedYear = trimmedYear.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? trimmedYear
            let parsedYear = Int(normalizedYear)
            return VehicleSpecificationQuery(
                vin: normalizedOptionalText(vin),
                modelCode: normalizedOptionalText(modelCode),
                manufacturer: normalizedOptionalText(manufacturer),
                name: normalizedOptionalText(name),
                modelYear: parsedYear,
                locale: locale,
                allowVINTransmission: false
            )
        }

        /// 前後空白を除去し、空文字なら `nil` を返します。
        ///
        /// 責務: 空白のみの入力値を検索条件から除外するため `nil` へ正規化します。
        private func normalizedOptionalText(_ value: String) -> String? {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
    }

    /// 候補の出典種別に対応するローカライズキーを返します。
    ///
    /// 責務: 差分プレビュー生成を伴わずに候補一覧・プレビュー双方へ統一した出典ラベルキーを提供します。
    /// - Parameter sourceKind: 補完候補の出典種別。
    /// - Returns: 出典ラベルのローカライズキー。
    static func sourceLabelKey(for sourceKind: VehicleSpecificationSuggestion.SourceKind) -> String {
        switch sourceKind {
        case .offlineCatalog: return "garage.spec_lookup.source.offline_catalog"
        case .vinDecoded: return "garage.spec_lookup.source.vin_decoded"
        case .documentOCRLLM: return "garage.spec_lookup.source.document_ocr_llm"
        case .documentOCRRules: return "garage.spec_lookup.source.document_ocr_rules"
        case .webTextLLM: return "garage.spec_lookup.source.web_text_llm"
        case .webTextRules: return "garage.spec_lookup.source.web_text_rules"
        case .nhtsaVPIC: return "garage.spec_lookup.source.nhtsa_vpic"
        case .wikidata: return "garage.spec_lookup.source.wikidata"
        case .wikipedia: return "garage.spec_lookup.source.wikipedia"
        }
    }

    /// UI 上でリンク表示を許可できる安全な HTTPS 出典 URL だけを返します。
    ///
    /// 責務: 非 HTTPS スキーム、空ホスト、URL 内認証情報、443 以外の非標準ポートを持つ外部リンクを拒否します。
    /// - Parameter url: 候補に含まれる参照元 URL。
    /// - Returns: 安全制約を満たす `https` URL。非該当なら `nil`。
    static func validatedSourceURL(_ url: URL?) -> URL? {
        guard let url,
              url.scheme?.lowercased() == "https",
              let host = url.host,
              !host.isEmpty,
              url.user == nil,
              url.password == nil,
              url.port == nil || url.port == 443 else {
            return nil
        }
        return url
    }

    /// 候補の信頼度区分に対応するローカライズキーを返します。
    ///
    /// 責務: `.high` / `.medium` / `.low` の信頼度を一貫した表示ラベルキーへ変換します。
    /// - Parameter confidence: 候補の信頼度区分。
    /// - Returns: 信頼度ラベルのローカライズキー。
    static func confidenceLabelKey(for confidence: VehicleSpecificationSuggestion.Confidence) -> String {
        switch confidence {
        case .high: return "garage.spec_lookup.confidence.high"
        case .medium: return "garage.spec_lookup.confidence.medium"
        case .low: return "garage.spec_lookup.confidence.low"
        }
    }

    /// 補完処理フェーズに対応する進行中メッセージのローカライズキーを返します。
    ///
    /// 責務: 待機中を除き、検索・OCR・構造化抽出それぞれの状態表示キーを返します。
    /// - Parameter phase: 現在の補完フェーズ。
    /// - Returns: ローカライズキー。待機中なら `nil`。
    static func phaseStatusKey(for phase: VehicleSpecificationLookupState.Phase) -> String? {
        switch phase {
        case .idle: return nil
        case .searchingCatalog: return "garage.spec_lookup.status.searching_catalog"
        case .searchingNHTSAVIN: return "garage.spec_lookup.status.searching_nhtsa"
        case .fetchingWebPage: return "garage.spec_lookup.status.fetching_web"
        case .runningOCR: return "garage.spec_lookup.status.running_ocr"
        case .extractingSpecification: return "garage.spec_lookup.status.extracting"
        }
    }

    /// 候補カードの主見出し用文字列を `verbatim` 表示向けに組み立てます。
    ///
    /// 責務: メーカー・車種名・型式コードを組み合わせ、すべて空の場合のみ汎用フォールバック文字列を返します。
    /// - Parameters:
    ///   - suggestion: 表示対象の諸元候補。
    ///   - locale: フォールバック文言解決に用いるロケール。
    /// - Returns: `Text(verbatim:)` にそのまま渡せる見出し文字列。
    static func suggestionHeadline(
        for suggestion: VehicleSpecificationSuggestion,
        locale: Locale
    ) -> String {
        let baseParts = [suggestion.manufacturer, suggestion.name]
            .compactMap { nonEmptyTrimmed($0) }
        var headline = baseParts.joined(separator: " ")
        if let modelCode = nonEmptyTrimmed(suggestion.modelCode) {
            headline = headline.isEmpty ? modelCode : "\(headline) (\(modelCode))"
        }
        if !headline.isEmpty {
            return headline
        }
        return GaragePresentationContent.resolvedBundle(for: locale).localizedString(
            forKey: "garage.spec_lookup.candidate.untitled",
            value: nil,
            table: nil
        )
    }

    /// 候補カードの補足仕様概要を `verbatim` 表示向けに組み立てます。
    ///
    /// 責務: エンジン型式・年式・動力区分・タンク容量の非空値だけを中点区切りで連結します。
    /// - Parameters:
    ///   - suggestion: 表示対象の諸元候補。
    ///   - locale: 動力区分等の単位・ラベル解決に用いるロケール。
    /// - Returns: 補足仕様文字列。有効項目がない場合は `nil`。
    static func suggestionSummary(
        for suggestion: VehicleSpecificationSuggestion,
        locale: Locale
    ) -> String? {
        var parts: [String] = []
        if let engineModel = nonEmptyTrimmed(suggestion.engineModel) {
            parts.append(engineModel)
        }
        if let modelYear = suggestion.modelYear {
            parts.append(String(modelYear))
        }
        if let powertrain = suggestion.powertrain {
            parts.append(localizedString(forKey: GaragePresentationContent.powertrainLabelKey(for: powertrain), locale: locale))
        }
        if let liters = suggestion.tankCapacityLiters {
            parts.append(formattedTankCapacity(liters, locale: locale))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " • ")
    }

    /// 差分プレビューの型付き項目値を `Text(verbatim:)` 向けの表示文字列へ整形します。
    ///
    /// 責務: 任意文字列をローカライズ解釈せずそのまま返し、列挙値や数値だけを指定ロケール書式で整形します。
    /// - Parameters:
    ///   - value: 比較対象の型付き項目値。
    ///   - locale: 列挙値ラベル解決に用いるロケール。
    /// - Returns: `Text(verbatim:)` 表示用の文字列。
    static func formattedFieldValue(
        _ value: VehicleSpecificationDiffPreview.FieldValue,
        locale: Locale
    ) -> String {
        switch value {
        case let .text(string):
            return string
        case let .powertrain(kind):
            return localizedString(forKey: GaragePresentationContent.powertrainLabelKey(for: kind), locale: locale)
        case let .energySources(sources):
            let labels = sources.map {
                localizedString(forKey: GaragePresentationContent.energyLabelKey(for: $0), locale: locale)
            }
            return labels.isEmpty ? "—" : labels.joined(separator: " / ")
        case let .tankCapacityLiters(liters):
            return formattedTankCapacity(liters, locale: locale)
        case let .modelYear(year):
            return String(year)
        }
    }

    /// 差分プレビューで現在選択されている採用件数を返します。
    ///
    /// 責務: 適用ボタンの活性判定と件数バッジ表示に用いる採用件数を集計します。
    /// - Parameter preview: 確認中の差分プレビュー。
    /// - Returns: 採用選択中の項目件数。
    static func adoptedCount(in preview: VehicleSpecificationDiffPreview) -> Int {
        preview.items.filter(\.isAdopted).count
    }

    /// 選択されたファイル URL が OCR 対応の PDF または画像であるかを判定します。
    ///
    /// 責務: `UTType` と拡張子から `.pdf` / `.image` を識別し、非対応種別には `nil` を返します。
    /// - Parameter url: ユーザーが選択またはドロップしたファイル URL。
    /// - Returns: 対応する `VehicleDocumentKind`。非対応なら `nil`。
    static func documentKind(for url: URL) -> VehicleDocumentKind? {
        if let contentType = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType {
            if contentType.conforms(to: .pdf) { return .pdf }
            if contentType.conforms(to: .image) { return .image }
        }
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" { return .pdf }
        if let utType = UTType(filenameExtension: ext), utType.conforms(to: .image) {
            return .image
        }
        return nil
    }

    /// タンク容量（L）を指定ロケールの小数点表記で等幅数値向けに整形します。
    ///
    /// 責務: 整数に近い値は小数点なし、端数がある値は指定ロケールで小数第 1 位表記へ揃えます。
    private static func formattedTankCapacity(_ liters: Double, locale: Locale) -> String {
        let rounded = (liters * 10).rounded() / 10
        if abs(rounded.rounded() - rounded) < 0.01 {
            return "\(Int(rounded.rounded())) L"
        }
        return String(format: "%.1f L", locale: locale, rounded)
    }

    /// 指定キーを `GaragePresentationContent.resolvedBundle(for:)` 経由で解決します。
    ///
    /// 責務: ロケール設定に追従したバンドルから文言を取得します。
    private static func localizedString(forKey key: String, locale: Locale) -> String {
        GaragePresentationContent.resolvedBundle(for: locale).localizedString(
            forKey: key,
            value: nil,
            table: nil
        )
    }

    /// 前後空白を除去して非空文字列のみ返します。
    ///
    /// 責務: 空文字や空白のみの候補項目を見出し・概要から除外します。
    private static func nonEmptyTrimmed(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
