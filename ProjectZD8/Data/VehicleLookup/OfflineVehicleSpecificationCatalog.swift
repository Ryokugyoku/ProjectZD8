import Foundation
import ZD8Domain

/// 内蔵車種辞書および 17 桁 VIN の WMI・年式コード判定をオフラインで行うルックアップ実装です。
nonisolated struct OfflineVehicleSpecificationCatalog: VehicleSpecificationLookupPort {
    /// 内蔵車種辞書の 1 エントリ定義です。
    private struct CatalogEntry: Sendable {
        let manufacturer: String
        let name: String
        let aliases: [String]
        let modelCode: String
        let fullModelCodes: [String]
        let engineModel: String
        let powertrain: VehiclePowertrainKind
        let energySources: [VehicleEnergySource]
        let tankCapacityLiters: Double
        let yearRange: ClosedRange<Int>
    }

    /// 内蔵主要車種のスペック辞書です。
    private static let catalogEntries: [CatalogEntry] = [
        CatalogEntry(
            manufacturer: "Subaru", name: "BRZ", aliases: ["BRZ", "スバル BRZ"],
            modelCode: "ZD8", fullModelCodes: ["3BA-ZD8", "ZD8"], engineModel: "FA24",
            powertrain: .combustion, energySources: [.gasolinePremium], tankCapacityLiters: 50.0, yearRange: 2021...2027
        ),
        CatalogEntry(
            manufacturer: "Subaru", name: "BRZ", aliases: ["BRZ"],
            modelCode: "ZC6", fullModelCodes: ["DBA-ZC6", "4BA-ZC6", "ZC6"], engineModel: "FA20",
            powertrain: .combustion, energySources: [.gasolinePremium], tankCapacityLiters: 50.0, yearRange: 2012...2020
        ),
        CatalogEntry(
            manufacturer: "Toyota", name: "GR86", aliases: ["GR86", "GR 86"],
            modelCode: "ZN8", fullModelCodes: ["3BA-ZN8", "ZN8"], engineModel: "FA24",
            powertrain: .combustion, energySources: [.gasolinePremium], tankCapacityLiters: 50.0, yearRange: 2021...2027
        ),
        CatalogEntry(
            manufacturer: "Toyota", name: "86", aliases: ["86", "GT86", "トヨタ86"],
            modelCode: "ZN6", fullModelCodes: ["DBA-ZN6", "4BA-ZN6", "ZN6"], engineModel: "FA20",
            powertrain: .combustion, energySources: [.gasolinePremium], tankCapacityLiters: 50.0, yearRange: 2012...2020
        ),
        CatalogEntry(
            manufacturer: "Mazda", name: "Roadster", aliases: ["Roadster", "MX-5", "Miata", "ロードスター"],
            modelCode: "ND5RC", fullModelCodes: ["DBA-ND5RC", "5BA-ND5RC", "ND5RC"], engineModel: "P5-VP",
            powertrain: .combustion, energySources: [.gasolinePremium], tankCapacityLiters: 40.0, yearRange: 2015...2027
        ),
        CatalogEntry(
            manufacturer: "Mazda", name: "Roadster RF", aliases: ["Roadster RF", "MX-5 RF", "ロードスターRF"],
            modelCode: "NDERC", fullModelCodes: ["DBA-NDERC", "5BA-NDERC", "NDERC"], engineModel: "PE-VPR",
            powertrain: .combustion, energySources: [.gasolinePremium], tankCapacityLiters: 45.0, yearRange: 2016...2027
        ),
        CatalogEntry(
            manufacturer: "Honda", name: "Civic Type R", aliases: ["Civic Type R", "シビックタイプR"],
            modelCode: "FL5", fullModelCodes: ["6BA-FL5", "FL5"], engineModel: "K20C",
            powertrain: .combustion, energySources: [.gasolinePremium], tankCapacityLiters: 47.0, yearRange: 2022...2027
        ),
        CatalogEntry(
            manufacturer: "Honda", name: "Civic Type R", aliases: ["Civic Type R", "シビックタイプR"],
            modelCode: "FK8", fullModelCodes: ["DBA-FK8", "6BA-FK8", "FK8"], engineModel: "K20C",
            powertrain: .combustion, energySources: [.gasolinePremium], tankCapacityLiters: 46.0, yearRange: 2017...2021
        ),
        CatalogEntry(
            manufacturer: "Honda", name: "S2000", aliases: ["S2000"],
            modelCode: "AP1", fullModelCodes: ["GH-AP1", "LA-AP1", "ABA-AP1", "AP1"], engineModel: "F20C",
            powertrain: .combustion, energySources: [.gasolinePremium], tankCapacityLiters: 50.0, yearRange: 1999...2005
        ),
        CatalogEntry(
            manufacturer: "Honda", name: "S2000", aliases: ["S2000"],
            modelCode: "AP2", fullModelCodes: ["ABA-AP2", "AP2"], engineModel: "F22C",
            powertrain: .combustion, energySources: [.gasolinePremium], tankCapacityLiters: 50.0, yearRange: 2005...2009
        ),
        CatalogEntry(
            manufacturer: "Nissan", name: "Fairlady Z", aliases: ["Fairlady Z", "Z", "370Z", "フェアレディZ"],
            modelCode: "RZ34", fullModelCodes: ["3BA-RZ34", "RZ34"], engineModel: "VR30DDTT",
            powertrain: .combustion, energySources: [.gasolinePremium], tankCapacityLiters: 62.0, yearRange: 2022...2027
        ),
        CatalogEntry(
            manufacturer: "Nissan", name: "GT-R", aliases: ["GT-R", "GTR"],
            modelCode: "R35", fullModelCodes: ["CBA-R35", "DBA-R35", "4BA-R35", "R35"], engineModel: "VR38DETT",
            powertrain: .combustion, energySources: [.gasolinePremium], tankCapacityLiters: 74.0, yearRange: 2007...2025
        ),
        CatalogEntry(
            manufacturer: "Porsche", name: "911", aliases: ["911", "Carrera", "GT3"],
            modelCode: "992", fullModelCodes: ["992"], engineModel: "MA2",
            powertrain: .combustion, energySources: [.gasolinePremium], tankCapacityLiters: 64.0, yearRange: 2019...2027
        ),
        CatalogEntry(
            manufacturer: "Porsche", name: "718 Cayman", aliases: ["718 Cayman", "Cayman", "ケイマン"],
            modelCode: "982", fullModelCodes: ["982", "982C"], engineModel: "MA2",
            powertrain: .combustion, energySources: [.gasolinePremium], tankCapacityLiters: 54.0, yearRange: 2016...2026
        ),
        CatalogEntry(
            manufacturer: "BMW", name: "M2", aliases: ["M2"],
            modelCode: "G87", fullModelCodes: ["3BA-12DM30", "G87"], engineModel: "S58B30A",
            powertrain: .combustion, energySources: [.gasolinePremium], tankCapacityLiters: 52.0, yearRange: 2023...2027
        ),
        CatalogEntry(
            manufacturer: "BMW", name: "M3", aliases: ["M3"],
            modelCode: "G80", fullModelCodes: ["3BA-32AY30", "G80"], engineModel: "S58B30A",
            powertrain: .combustion, energySources: [.gasolinePremium], tankCapacityLiters: 59.0, yearRange: 2021...2027
        ),
        CatalogEntry(
            manufacturer: "Volkswagen", name: "Golf GTI", aliases: ["Golf GTI", "GTI", "ゴルフGTI"],
            modelCode: "CD", fullModelCodes: ["3BA-CDDNP", "CD", "MK8"], engineModel: "DNPA",
            powertrain: .combustion, energySources: [.gasolinePremium], tankCapacityLiters: 50.0, yearRange: 2021...2027
        ),
        CatalogEntry(
            manufacturer: "Volkswagen", name: "Golf GTI", aliases: ["Golf GTI", "GTI", "ゴルフGTI"],
            modelCode: "AU", fullModelCodes: ["ABA-AUCHH", "AU", "MK7"], engineModel: "CHH",
            powertrain: .combustion, energySources: [.gasolinePremium], tankCapacityLiters: 50.0, yearRange: 2013...2020
        ),
    ]

    /// WMI（VIN 先頭 3 文字）からメーカー名への対応表です。
    private static let wmiManufacturers: [String: String] = [
        "JF1": "Subaru", "JF2": "Subaru", "4S3": "Subaru", "4S4": "Subaru",
        "JT2": "Toyota", "JT3": "Toyota", "JTD": "Toyota", "JTE": "Toyota", "JTN": "Toyota",
        "4T1": "Toyota", "5TD": "Toyota", "5YF": "Toyota", "SB1": "Toyota",
        "JM1": "Mazda", "JMZ": "Mazda", "3MZ": "Mazda", "1YV": "Mazda",
        "JHM": "Honda", "1HG": "Honda", "2HG": "Honda", "5J6": "Honda", "SHH": "Honda", "SHS": "Honda",
        "JN1": "Nissan", "JN8": "Nissan", "1N4": "Nissan", "3N1": "Nissan", "5N1": "Nissan",
        "WP0": "Porsche", "WP1": "Porsche",
        "WBA": "BMW", "WBS": "BMW", "WBY": "BMW", "4US": "BMW", "5UX": "BMW", "3MW": "BMW",
        "WVW": "Volkswagen", "WVG": "Volkswagen", "3VW": "Volkswagen", "1VW": "Volkswagen",
        "JA3": "Mitsubishi", "JA4": "Mitsubishi",
        "JS2": "Suzuki", "JS3": "Suzuki",
        "JTH": "Lexus", "2T2": "Lexus", "58A": "Lexus",
        "WDD": "Mercedes-Benz", "W1K": "Mercedes-Benz", "4JG": "Mercedes-Benz",
        "WAU": "Audi", "TRU": "Audi",
    ]

    /// ISO 3779 10 桁目年式コードの文字配列（1980/2010 年起点で 30 年周期）です。
    private static let vinYearCodeOffsets: [Character: Int] = [
        "A": 0, "B": 1, "C": 2, "D": 3, "E": 4, "F": 5, "G": 6, "H": 7,
        "J": 8, "K": 9, "L": 10, "M": 11, "N": 12, "P": 13, "R": 14, "S": 15,
        "T": 16, "V": 17, "W": 18, "X": 19, "Y": 20, "1": 21, "2": 22, "3": 23,
        "4": 24, "5": 25, "6": 26, "7": 27, "8": 28, "9": 29,
    ]

    /// メーカー名の正規化キーから別名・日本語表記・正式社名への対応表です。
    private static let manufacturerAliases: [String: [String]] = [
        "SUBARU": ["SUBARU", "スバル", "富士重工", "富士重工業", "SUBARUCORPORATION"],
        "TOYOTA": ["TOYOTA", "トヨタ", "トヨタ自動車", "TOYOTAMOTOR"],
        "MAZDA": ["MAZDA", "マツダ", "MAZDAMOTOR", "マツダ株式会社"],
        "HONDA": ["HONDA", "ホンダ", "本田技研", "本田技研工業", "HONDAMOTOR"],
        "NISSAN": ["NISSAN", "日産", "ニッサン", "日産自動車", "NISSANMOTOR"],
        "PORSCHE": ["PORSCHE", "ポルシェ"],
        "BMW": ["BMW", "BAYERISCHEMOTORENWERKE"],
        "VOLKSWAGEN": ["VOLKSWAGEN", "VW", "フォルクスワーゲン"],
    ]

    /// 年式境界補正に使用する現在西暦プロバイダです。
    private let currentYearProvider: @Sendable () -> Int

    /// オフライン車種辞書を生成します。
    ///
    /// 責務: ネットワーク通信を一切行わないオフライン車種照合・VIN 判定インスタンスを初期化します。
    init(
        currentYearProvider: @escaping @Sendable () -> Int = {
            Calendar(identifier: .gregorian).component(.year, from: Date())
        }
    ) {
        self.currentYearProvider = currentYearProvider
    }

    /// 検索条件に合致する既知の車両諸元候補を返します。
    ///
    /// 責務: 型式・車種名・メーカー一致と 17 桁 VIN の WMI/年式判定を行い、VIN 単独時は別車種を捏造せず `.vinDecoded` のみを返します。
    func lookupSpecifications(matching query: VehicleSpecificationQuery) async throws -> [VehicleSpecificationSuggestion] {
        try Task.checkCancellation()
        let decodedVIN = decodeVINIfValid(query.vin)
        let hasSpecificVehicleCriteria = !normalizeToken(query.modelCode).isEmpty
            || !normalizeToken(query.name).isEmpty
        if !hasSpecificVehicleCriteria, let decodedVIN {
            return [decodedVIN.suggestion]
        }
        let resolvedModelYear = query.modelYear ?? decodedVIN?.modelYear
        var results = searchCatalog(
            query: query,
            vinManufacturer: decodedVIN?.manufacturer,
            resolvedModelYear: resolvedModelYear
        )
        if let vinSuggestion = decodedVIN?.suggestion,
           shouldIncludeVINSuggestion(vinSuggestion, alongside: results) {
            results.append(vinSuggestion)
        }
        return results
    }

    /// 正規化した型式・車名・メーカー・年式で内蔵辞書を検索します。
    ///
    /// 責務: 明確な一致がある候補を信頼度順に並べ替えて返します。
    private func searchCatalog(
        query: VehicleSpecificationQuery,
        vinManufacturer: String?,
        resolvedModelYear: Int?
    ) -> [VehicleSpecificationSuggestion] {
        let modelQuery = normalizeToken(query.modelCode)
        let nameQuery = normalizeToken(query.name)
        let manufacturerQuery = normalizeToken(query.manufacturer ?? vinManufacturer)
        guard !modelQuery.isEmpty || !nameQuery.isEmpty || !manufacturerQuery.isEmpty else {
            return []
        }

        let scored: [(score: Int, suggestion: VehicleSpecificationSuggestion)] = Self.catalogEntries.compactMap { entry in
            guard let score = matchScore(
                entry: entry,
                modelQuery: modelQuery,
                nameQuery: nameQuery,
                manufacturerQuery: manufacturerQuery,
                modelYear: resolvedModelYear
            ) else {
                return nil
            }
            let confidence: VehicleSpecificationSuggestion.Confidence
            if score >= 100 {
                confidence = .high
            } else if score >= 50 {
                confidence = .medium
            } else {
                confidence = .low
            }
            let resolvedYear = resolvedModelYear.flatMap { entry.yearRange.contains($0) ? $0 : nil }
            let suggestion = VehicleSpecificationSuggestion(
                manufacturer: entry.manufacturer,
                name: entry.name,
                modelCode: entry.modelCode,
                engineModel: entry.engineModel,
                powertrain: entry.powertrain,
                energySources: entry.energySources,
                tankCapacityLiters: entry.tankCapacityLiters,
                modelYear: resolvedYear,
                sourceKind: .offlineCatalog,
                sourceURL: nil,
                confidence: confidence,
                requiresConfirmation: true,
                isAIGenerated: false
            )
            return (score, suggestion)
        }
        return scored.sorted { $0.score > $1.score }.map(\.suggestion)
    }

    /// 1 件の辞書エントリと検索クエリの一致スコアを算出します。
    ///
    /// 責務: メーカー・年式・型式・車種名の条件を評価し、不一致時は `nil` を返します。
    private func matchScore(
        entry: CatalogEntry,
        modelQuery: String,
        nameQuery: String,
        manufacturerQuery: String,
        modelYear: Int?
    ) -> Int? {
        guard matchesManufacturerAndYear(entry: entry, manufacturerQuery: manufacturerQuery, modelYear: modelYear) else {
            return nil
        }
        guard let modelScore = scoreModelCode(entry: entry, modelQuery: modelQuery),
              let nameScore = scoreName(entry: entry, nameQuery: nameQuery)
        else {
            return nil
        }
        let manufacturerScore = manufacturerQuery.isEmpty ? 0 : 20
        let total = modelScore + nameScore + manufacturerScore
        return total > 0 ? total : nil
    }

    /// メーカー名とモデル年式の前提条件に一致するかを判定します。
    ///
    /// 責務: 日本語別名・正式社名を含む双方向照合と年式範囲指定が辞書エントリと矛盾しないことを確認します。
    private func matchesManufacturerAndYear(
        entry: CatalogEntry,
        manufacturerQuery: String,
        modelYear: Int?
    ) -> Bool {
        if let modelYear, !entry.yearRange.contains(modelYear) {
            return false
        }
        guard !manufacturerQuery.isEmpty else {
            return true
        }
        let key = normalizeToken(entry.manufacturer)
        let aliases = (Self.manufacturerAliases[key] ?? [key]).map { normalizeToken($0) }
        if aliases.contains(manufacturerQuery) {
            return true
        }
        guard manufacturerQuery.count >= 2 else {
            return false
        }
        return aliases.contains { $0.contains(manufacturerQuery) || manufacturerQuery.contains($0) }
    }

    /// 型式コード条件との一致スコアを返します（指定があり不一致なら `nil`）。
    ///
    /// 責務: 型式クエリと代表型式・フル型式の完全一致、またはハイフン境界での接尾辞一致を判定します。
    private func scoreModelCode(entry: CatalogEntry, modelQuery: String) -> Int? {
        guard !modelQuery.isEmpty else {
            return 0
        }
        let candidates = ([entry.modelCode] + entry.fullModelCodes).map { normalizeToken($0) }
        let matched = candidates.contains {
            $0 == modelQuery || $0.hasSuffix("-\(modelQuery)") || modelQuery.hasSuffix("-\($0)")
        }
        return matched ? 100 : nil
    }

    /// 車種名条件との一致スコアを返します（指定があり不一致なら `nil`）。
    ///
    /// 責務: 1〜2 文字エイリアスの誤爆を防ぐため完全一致は全文字長で許可し、部分一致は 3 文字以上に限定します。
    private func scoreName(entry: CatalogEntry, nameQuery: String) -> Int? {
        guard !nameQuery.isEmpty else {
            return 0
        }
        let names = ([entry.name] + entry.aliases).map { normalizeToken($0) }
        if names.contains(nameQuery) {
            return 80
        }
        guard nameQuery.count >= 3 else {
            return nil
        }
        let partialMatch = names.contains {
            $0.count >= 3 && ($0.contains(nameQuery) || nameQuery.contains($0))
        }
        return partialMatch ? 50 : nil
    }

    /// 17 桁 VIN の形式を検証し、WMI メーカーと 10 桁目年式を抽出します。
    ///
    /// 責務: `I/O/Q` を除外した 17 桁 VIN のみを受理し、外部通信なしで基本識別情報を復元します。
    func decodeVINIfValid(
        _ rawVIN: String?
    ) -> (manufacturer: String?, modelYear: Int?, suggestion: VehicleSpecificationSuggestion)? {
        guard let vin = normalizeValidVIN(rawVIN) else {
            return nil
        }
        let wmi = String(vin.prefix(3))
        let manufacturer = Self.wmiManufacturers[wmi]
        let modelYear = decodeVINModelYear(vin: vin)
        guard manufacturer != nil || modelYear != nil else {
            return nil
        }
        let suggestion = VehicleSpecificationSuggestion(
            manufacturer: manufacturer,
            modelYear: modelYear,
            sourceKind: .vinDecoded,
            sourceURL: nil,
            confidence: (manufacturer != nil && modelYear != nil) ? .medium : .low,
            requiresConfirmation: true,
            isAIGenerated: false
        )
        return (manufacturer, modelYear, suggestion)
    }

    /// 17 桁 VIN の形式（`[A-HJ-NPR-Z0-9]{17}`）を検証し正規化文字列を返します。
    ///
    /// 責務: `I`, `O`, `Q` または 17 桁以外の不正 VIN を `nil` として弾きます。
    private func normalizeValidVIN(_ rawVIN: String?) -> String? {
        guard let rawVIN else {
            return nil
        }
        let normalized = rawVIN
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        guard normalized.count == 17 else {
            return nil
        }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHJKLMNPRSTUVWXYZ0123456789")
        guard normalized.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            return nil
        }
        return normalized
    }

    /// ISO 3779 に基づき VIN の 10 桁目（および 7 桁目周期指標）からモデル年式を推定します。
    ///
    /// Note: 7 桁目英字による 2010 年以降サイクル判定は北米 FMVSS / 49 CFR § 565.15 規格準拠のため、
    /// 欧州・日本仕様の非北米 VIN（2010 年以降でも 7 桁目が数字の車両）では 1980〜2009 年周期として推定される場合があります。
    /// 推定値はユーザー確認プレビュー画面での上書き補正を前提とします。
    ///
    /// 責務: 30 年周期の年式文字を西暦 4 桁へ変換し、未来年超過を補正します。
    private func decodeVINModelYear(vin: String) -> Int? {
        let chars = Array(vin)
        guard chars.count == 17, let offset = Self.vinYearCodeOffsets[chars[9]] else {
            return nil
        }
        let isPost2010Cycle = chars[6].isLetter
        var year = (isPost2010Cycle ? 2010 : 1980) + offset
        let maxAllowedYear = currentYearProvider() + 2
        if year > maxAllowedYear {
            year -= 30
        }
        return (1980...maxAllowedYear).contains(year) ? year : nil
    }

    /// カタログ結果に含まれていない追加情報がある場合に VIN デコード候補を含めるべきかを返します。
    ///
    /// 責務: 既に同等のメーカー・年式を含むカタログ候補がある場合の冗長提示を抑えます。
    private func shouldIncludeVINSuggestion(
        _ vinSuggestion: VehicleSpecificationSuggestion,
        alongside catalogResults: [VehicleSpecificationSuggestion]
    ) -> Bool {
        if catalogResults.isEmpty {
            return true
        }
        return !catalogResults.contains { existing in
            existing.manufacturer == vinSuggestion.manufacturer
                && (vinSuggestion.modelYear == nil || existing.modelYear == vinSuggestion.modelYear)
        }
    }

    /// 検索トークンを比較用に正規化します。
    ///
    /// 責務: 大文字小文字・前後空白・スペース差異を除去して照合精度を高めます。
    private func normalizeToken(_ raw: String?) -> String {
        guard let raw else {
            return ""
        }
        return raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "")
            .uppercased()
    }
}
