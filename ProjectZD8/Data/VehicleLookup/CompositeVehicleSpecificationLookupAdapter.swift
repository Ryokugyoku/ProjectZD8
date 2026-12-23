import Foundation
import ZD8Domain

/// オフライン車種辞書・Wikidata/Wikipedia 検索・明示許可付き NHTSA vPIC 照会を統合する諸元検索アダプターです。
nonisolated struct CompositeVehicleSpecificationLookupAdapter: VehicleSpecificationLookupPort {
    private static let fallbackNHTSASourceURL = URL(string: "https://vpic.nhtsa.dot.gov/api/")!
    private static let maximumFieldLength = 80
    private static let languageCodeRegex = try? NSRegularExpression(pattern: #"^[a-z]{2,3}(?:-[a-z]{2,4})?\z"#)

    private static let manufacturerRules: [(pattern: String, canonical: String)] = [
        (#"(?i)\bsubaru\b|スバル|富士重工業?"#, "Subaru"),
        (#"(?i)\btoyota\b|トヨタ"#, "Toyota"),
        (#"(?i)\bhonda\b|ホンダ|本田技研"#, "Honda"),
        (#"(?i)\bmazda\b|マツダ"#, "Mazda"),
        (#"(?i)\bnissan\b|ニッサン|日産"#, "Nissan"),
        (#"(?i)\bporsche\b|ポルシェ"#, "Porsche"),
        (#"(?i)\bbmw\b"#, "BMW"),
        (#"(?i)\bvolkswagen\b|\bvw\b|フォルクスワーゲン"#, "Volkswagen"),
        (#"(?i)\bmitsubishi\b|三菱"#, "Mitsubishi"),
        (#"(?i)\bsuzuki\b|スズキ"#, "Suzuki"),
        (#"(?i)\blexus\b|レクサス"#, "Lexus"),
        (#"(?i)\bmercedes(?:-benz)?\b|メルセデス"#, "Mercedes-Benz"),
        (#"(?i)\baudi\b|アウディ"#, "Audi"),
    ]

    private let offlineCatalog: OfflineVehicleSpecificationCatalog
    private let wikidataWikipediaClient: WikidataWikipediaVehicleLookupClient
    private let nhtsaClient: NHTSAVPICVehicleLookupClient
    private let piiFilter: VehicleDocumentPIIFilter
    private let currentYearProvider: @Sendable () -> Int

    /// 統合諸元検索アダプターを生成します。
    ///
    /// 責務: オフライン辞書、非 PII ナレッジ検索、明示 VIN 送信時限定の NHTSA クライアントを保持します。
    init(
        offlineCatalog: OfflineVehicleSpecificationCatalog = OfflineVehicleSpecificationCatalog(),
        wikidataWikipediaClient: WikidataWikipediaVehicleLookupClient = WikidataWikipediaVehicleLookupClient(),
        nhtsaClient: NHTSAVPICVehicleLookupClient = NHTSAVPICVehicleLookupClient(),
        piiFilter: VehicleDocumentPIIFilter = VehicleDocumentPIIFilter(),
        currentYearProvider: @escaping @Sendable () -> Int = {
            Calendar(identifier: .gregorian).component(.year, from: Date())
        }
    ) {
        self.offlineCatalog = offlineCatalog
        self.wikidataWikipediaClient = wikidataWikipediaClient
        self.nhtsaClient = nhtsaClient
        self.piiFilter = piiFilter
        self.currentYearProvider = currentYearProvider
    }

    /// 検索条件に応じてオフライン＋非 PII ナレッジ検索または明示 NHTSA VIN 照会を実行します。
    ///
    /// 責務: `allowVINTransmission == false` 時は NHTSA を一切呼ばず、`allowVINTransmission == true` 時のみ VIN を送信します。
    /// - Parameter query: 車両諸元検索条件。
    /// - Returns: 出典・信頼度・確認必須フラグ付きの諸元候補一覧。
    /// - Throws: 通信失敗・検証エラー・キャンセル時の `CancellationError`。
    func lookupSpecifications(matching query: VehicleSpecificationQuery) async throws -> [VehicleSpecificationSuggestion] {
        try Task.checkCancellation()
        if query.allowVINTransmission {
            return try await lookupNHTSAVPIC(vin: query.vin ?? "")
        }
        return try await lookupOfflineAndKnowledge(matching: query)
    }

    /// オフライン辞書検索と非 PII の Wikidata / Wikipedia 検索を組み合わせて候補を返します。
    ///
    /// 責務: ネットワーク検索失敗時、オフライン候補も 0 件ならエラーを上位へ返し空成功に潰しません。
    private func lookupOfflineAndKnowledge(
        matching query: VehicleSpecificationQuery
    ) async throws -> [VehicleSpecificationSuggestion] {
        let offlineResults = try await offlineCatalog.lookupSpecifications(matching: query)
        guard let knowledgeQuery = Self.buildSafeKnowledgeQuery(from: query) else {
            return offlineResults
        }
        try Task.checkCancellation()
        let language = Self.knowledgeLanguageCode(from: query.locale)
        do {
            let response = try await wikidataWikipediaClient.search(
                WikidataWikipediaVehicleLookupRequest(query: knowledgeQuery, languageCode: language)
            )
            let knowledgeSuggestions = response.candidates.compactMap { makeKnowledgeSuggestion(from: $0) }
            return offlineResults + knowledgeSuggestions
        } catch is CancellationError {
            throw CancellationError()
        } catch WikidataWikipediaVehicleLookupError.emptyQuery {
            return offlineResults
        } catch {
            if offlineResults.isEmpty {
                throw error
            }
            return offlineResults
        }
    }

    /// 明示同意済みの 17 桁 VIN を NHTSA vPIC へ照会し、VIN 非含有 URL で候補を組み立てます。
    ///
    /// 責務: 生 VIN を含む `sourceURL` や結果フィールドの露出を遮断し、失敗は Application ポートエラーへ正規化して送出します。
    private func lookupNHTSAVPIC(vin: String) async throws -> [VehicleSpecificationSuggestion] {
        do {
            let result = try await nhtsaClient.lookup(
                NHTSAVPICVehicleLookupRequest(vin: vin, allowVINTransmission: true)
            )
            guard let suggestion = makeNHTSASuggestion(from: result) else {
                return []
            }
            return [suggestion]
        } catch is CancellationError {
            throw CancellationError()
        } catch NHTSAVPICVehicleLookupError.invalidVINFormat {
            throw VehicleSpecificationLookupError.invalidVINFormat
        } catch NHTSAVPICVehicleLookupError.noResultFound {
            throw VehicleSpecificationLookupError.noResultFound
        } catch {
            throw VehicleSpecificationLookupError.externalLookupFailed
        }
    }

    /// VIN を除外した非 PII キーワードのみから Wikidata / Wikipedia 検索文字列を組み立てます。
    ///
    /// 責務: 車種・型式・メーカーのいずれも非空でない場合は `nil` を返し不要・危険な通信を防ぎます。
    private static func buildSafeKnowledgeQuery(from query: VehicleSpecificationQuery) -> String? {
        let primaryTokens = [query.manufacturer, query.name, query.modelCode]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !primaryTokens.isEmpty else {
            return nil
        }
        var parts = primaryTokens
        if let modelYear = query.modelYear {
            parts.append(String(modelYear))
        }
        let sanitized = VehicleLookupQueryPIIFilter.sanitize(parts.joined(separator: " "))
        return sanitized.isEmpty ? nil : sanitized
    }

    /// `Locale` から Wikidata / Wikipedia API 向けの安全な ISO 言語コードを導出します。
    ///
    /// 責務: `^[a-z]{2,3}(?:-[a-z]{2,4})?\z` に合致する言語コードを取り出し、不正時は `"en"` へフォールバックします。
    private static func knowledgeLanguageCode(from locale: Locale) -> String {
        let lang = locale.language.languageCode?.identifier.lowercased() ?? ""
        let script = locale.language.script?.identifier.lowercased()
        let candidate: String
        if lang == "zh", let script, script == "hans" || script == "hant" {
            candidate = "\(lang)-\(script)"
        } else {
            candidate = lang
        }
        let range = NSRange(candidate.startIndex..<candidate.endIndex, in: candidate)
        if let regex = languageCodeRegex, regex.firstMatch(in: candidate, range: range) != nil {
            return candidate
        }
        return "en"
    }

    /// NHTSA vPIC 応答 DTO を VIN 非含有の `VehicleSpecificationSuggestion` へ変換します。
    ///
    /// 責務: `sourceURL` から生 VIN セグメントを除去し、諸元フィールドへ PII フィルタを適用します。
    private func makeNHTSASuggestion(from result: NHTSAVPICVehicleLookupResult) -> VehicleSpecificationSuggestion? {
        let manufacturer = sanitizeField(result.make)
        let name = sanitizeField(result.model)
        let engineModel = sanitizeField(result.engineModel)
        let maxYear = currentYearProvider() + 2
        let modelYear = result.modelYear.flatMap { (1950...maxYear).contains($0) ? $0 : nil }
        let energySources = Self.mapNHTSAEnergySources(
            primary: result.fuelTypePrimary,
            secondary: result.fuelTypeSecondary
        )
        let powertrain = Self.mapNHTSAPowertrain(
            electrificationLevel: result.electrificationLevel,
            energySources: energySources
        )
        let confidence: VehicleSpecificationSuggestion.Confidence =
            (manufacturer != nil && name != nil) ? .high : .medium
        let suggestion = VehicleSpecificationSuggestion(
            manufacturer: manufacturer,
            name: name,
            modelCode: nil,
            engineModel: engineModel,
            powertrain: powertrain,
            energySources: energySources,
            tankCapacityLiters: nil,
            modelYear: modelYear,
            sourceKind: .nhtsaVPIC,
            sourceURL: Self.normalizedNHTSASourceURL(from: result.sourceURL),
            confidence: confidence,
            requiresConfirmation: true,
            isAIGenerated: false
        )
        return suggestion.hasAnySpecificationValue ? suggestion : nil
    }

    /// NHTSA vPIC の出典 URL から生 VIN パスを取り除いた公式ルート URL を返します。
    ///
    /// 責務: `/api/vehicles/DecodeVinValuesExtended/<VIN>` による VIN 再露出を完全に防止します。
    static func normalizedNHTSASourceURL(from rawURL: URL) -> URL {
        guard var components = URLComponents(url: rawURL, resolvingAgainstBaseURL: true),
              components.scheme?.lowercased() == "https",
              let host = components.host,
              !host.isEmpty else {
            return fallbackNHTSASourceURL
        }
        components.user = nil
        components.password = nil
        components.port = nil
        components.path = "/api/"
        components.query = nil
        components.fragment = nil
        return components.url ?? fallbackNHTSASourceURL
    }

    /// NHTSA の主燃料・副燃料文字列から `VehicleEnergySource` 配列を解決します。
    ///
    /// 責務: 英語表記の燃料種別を単語境界で判定し、重複なくドメイン列挙値へ写像します。
    private static func mapNHTSAEnergySources(primary: String?, secondary: String?) -> [VehicleEnergySource] {
        let mappings: [(pattern: String, source: VehicleEnergySource)] = [
            (#"\bpremium\b"#, .gasolinePremium),
            (#"\bregular\b"#, .gasolineRegular),
            (#"\bgasoline\b"#, .gasoline),
            (#"\bpetrol\b"#, .gasoline),
            (#"\bflexible\s+fuel\b"#, .gasoline),
            (#"\bdiesel\b"#, .diesel),
            (#"\belectric\b"#, .electricity),
            (#"\bhydrogen\b"#, .hydrogen),
            (#"\bliquefied\s+petroleum\s+gas\b"#, .lpg),
            (#"\blpg\b"#, .lpg),
            (#"\bcompressed\s+natural\s+gas\b"#, .cng),
            (#"\bcng\b"#, .cng),
        ]
        var resolved: [VehicleEnergySource] = []
        for raw in [primary, secondary].compactMap({ $0?.lowercased() }) {
            for entry in mappings where raw.range(of: entry.pattern, options: .regularExpression) != nil {
                if !resolved.contains(entry.source) {
                    resolved.append(entry.source)
                }
            }
        }
        return resolved
    }

    /// NHTSA の電動化区分と燃料候補から `VehiclePowertrainKind` を決定します。
    ///
    /// 責務: PHEV / HEV / FCEV / BEV / 内燃機関の優先順で動力区分を判定します。
    private static func mapNHTSAPowertrain(
        electrificationLevel: String?,
        energySources: [VehicleEnergySource]
    ) -> VehiclePowertrainKind? {
        let lowered = electrificationLevel?.lowercased() ?? ""
        let rules: [(keywords: [String], kind: VehiclePowertrainKind)] = [
            (["phev", "plug-in"], .plugInHybrid),
            (["hev", "hybrid"], .hybrid),
            (["fcev", "fuel cell"], .fuelCell),
            (["bev", "battery electric"], .batteryElectric),
        ]
        for rule in rules where rule.keywords.contains(where: { lowered.contains($0) }) {
            return rule.kind
        }
        if energySources == [.electricity] {
            return .batteryElectric
        }
        return energySources.isEmpty ? nil : .combustion
    }

    /// Wikidata / Wikipedia 検索候補を安全な `VehicleSpecificationSuggestion` へ変換します。
    ///
    /// 責務: タイトル・概要へ PII 除去と制御文字除去を施し、出典 URL・確認必須フラグを保持した候補を生成します。
    private func makeKnowledgeSuggestion(
        from candidate: WikidataWikipediaVehicleCandidate
    ) -> VehicleSpecificationSuggestion? {
        guard let cleanTitle = sanitizeField(candidate.title) else {
            return nil
        }
        let cleanSummary = sanitizeField(candidate.summary, maxLength: 240)
        let combined = [cleanTitle, cleanSummary].compactMap { $0 }.joined(separator: "\n")
        let manufacturer = detectManufacturer(in: combined)
        let name = extractName(fromTitle: cleanTitle, manufacturer: manufacturer)
        let modelCode = firstCapture(
            in: combined,
            pattern: #"(?-i)\b(?!ISO-|OBD-)([0-9A-Z]{2,3}-(?=[A-Z0-9]*[A-Z])(?=[A-Z0-9]*\d)[A-Z0-9]{2,6})\b"#
        )
        let modelYear = extractModelYear(in: combined)
        let (powertrain, energySources) = detectPowertrainAndEnergy(in: combined)
        let sourceKind: VehicleSpecificationSuggestion.SourceKind =
            candidate.source == .wikidata ? .wikidata : .wikipedia
        let safeURL = Self.validatedHTTPSURL(candidate.sourceURL)
        let hasSupplemental = modelCode != nil || modelYear != nil || powertrain != nil
        let confidence: VehicleSpecificationSuggestion.Confidence =
            (manufacturer != nil && name != nil && hasSupplemental) ? .medium : .low

        let suggestion = VehicleSpecificationSuggestion(
            manufacturer: manufacturer,
            name: name,
            modelCode: modelCode,
            engineModel: nil,
            powertrain: powertrain,
            energySources: energySources,
            tankCapacityLiters: nil,
            modelYear: modelYear,
            sourceKind: sourceKind,
            sourceURL: safeURL,
            confidence: confidence,
            requiresConfirmation: true,
            isAIGenerated: false
        )
        return suggestion.hasAnySpecificationValue ? suggestion : nil
    }

    /// タイトル・概要から既知メーカー名を検出します。
    ///
    /// 責務: 英語・日本語表記の主要メーカーを正規化名称へ対応付けます。
    private func detectManufacturer(in text: String) -> String? {
        for rule in Self.manufacturerRules where firstCapture(in: text, pattern: "(\(rule.pattern))") != nil {
            return rule.canonical
        }
        return nil
    }

    /// 記事タイトルからメーカー接頭辞を除いた車種名を抽出します。
    ///
    /// 責務: `"Toyota GR86"` のようなタイトルでメーカー名が車種名へ重複混入しないよう整理します。
    private func extractName(fromTitle title: String, manufacturer: String?) -> String? {
        guard let manufacturer else {
            return title
        }
        let prefix = manufacturer + " "
        if title.lowercased().hasPrefix(prefix.lowercased()) {
            let remainder = String(title.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !remainder.isEmpty {
                return remainder
            }
        }
        return title
    }

    /// テキストから妥当な 4 桁西暦年式を抽出します。
    ///
    /// 責務: 年式範囲（`1950...currentYear+2`）に収まる先頭の西暦年を取り出します。
    private func extractModelYear(in text: String) -> Int? {
        guard let yearText = firstCapture(in: text, pattern: #"\b((?:19|20)\d{2})\b"#),
              let year = Int(yearText) else {
            return nil
        }
        let maxYear = currentYearProvider() + 2
        return (1950...maxYear).contains(year) ? year : nil
    }

    /// テキスト内のキーワードから動力区分・エネルギー源を抽出します。
    ///
    /// 責務: PHEV / HEV / FCEV / EV / ディーゼル / ガソリンの明示語を安全に判定します。
    private func detectPowertrainAndEnergy(in text: String) -> (VehiclePowertrainKind?, [VehicleEnergySource]) {
        if firstCapture(in: text, pattern: #"(?i)(プラグインハイブリッド|\bPHEV\b|plug-?in\s+hybrid)"#) != nil {
            return (.plugInHybrid, [.gasoline, .electricity])
        }
        if firstCapture(in: text, pattern: #"(?i)(ハイブリッド|\bHEV\b|\bhybrid\b)"#) != nil {
            return (.hybrid, [.gasoline, .electricity])
        }
        if firstCapture(in: text, pattern: #"(?i)(燃料電池|\bFCEV\b|\bfuel\s*cell\b)"#) != nil {
            return (.fuelCell, [.hydrogen])
        }
        if firstCapture(in: text, pattern: #"(?i)(電気自動車|\bBEV\b|battery\s+electric)"#) != nil {
            return (.batteryElectric, [.electricity])
        }
        if firstCapture(in: text, pattern: #"(?i)(ディーゼル|軽油|\bdiesel\b)"#) != nil {
            return (.combustion, [.diesel])
        }
        if firstCapture(in: text, pattern: #"(?i)(ガソリン|\bgasoline\b|\bpetrol\b)"#) != nil {
            return (.combustion, [.gasoline])
        }
        return (nil, [])
    }

    /// 正規表現の第 1 キャプチャグループに一致した文字列を返します。
    ///
    /// 責務: 安全な部分一致抽出を共通化します。
    private func firstCapture(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return nil
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges > 1,
              let captureRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[captureRange])
    }

    /// 外部文字列へ PII 除去・制御文字除去・文字数上限を適用します。
    ///
    /// 責務: マスク記号を含んだり空になった文字列を `nil` として安全に除外します。
    private func sanitizeField(_ raw: String?, maxLength: Int = maximumFieldLength) -> String? {
        guard let raw else {
            return nil
        }
        let filtered = piiFilter.sanitizeField(raw)
        guard !filtered.isEmpty, !filtered.contains("[REDACTED") else {
            return nil
        }
        let capped = filtered.count > maxLength ? String(filtered.prefix(maxLength)) : filtered
        return capped.isEmpty ? nil : capped
    }

    /// 候補の出典 URL が安全な HTTPS URL かを検証します。
    ///
    /// 責務: 非 HTTPS・空ホスト・認証情報埋め込み・443 以外のポートを拒否します。
    private static func validatedHTTPSURL(_ url: URL?) -> URL? {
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
}
