import Foundation

/// オフライン標準 OBD-II 故障コード（DTC）日本語辞書を読み込み、客観的な解説を提供するポリシー型です。
nonisolated public struct StandardDTCDictionary: Sendable {
    /// 標準汎用故障コード辞書の 1 件分の定義エントリです。
    nonisolated public struct Entry: Codable, Equatable, Hashable, Sendable {
        /// SAE J2012 準拠の 5 文字故障コードです。
        public let code: String
        /// 該当コードの系統区分（P / C / B / U）です。
        public let system: DiagnosticTroubleCodeSystem
        /// 故障コードの日本語概要テキストです。
        public let summary: String
        /// 確認・点検時の客観的な目安テキストです。
        public let inspectionHint: String

        /// 辞書エントリを生成します。
        ///
        /// 責務: 標準 DTC のコード・系統・日本語概要・点検目安を保持するエントリを初期化します。
        /// - Parameters:
        ///   - code: 5 文字の故障コード。
        ///   - system: 系統区分。
        ///   - summary: 日本語概要。
        ///   - inspectionHint: 客観的な点検目安。
        public init(
            code: String,
            system: DiagnosticTroubleCodeSystem,
            summary: String,
            inspectionHint: String
        ) {
            self.code = code
            self.system = system
            self.summary = summary
            self.inspectionHint = inspectionHint
        }
    }

    /// 辞書 JSON ファイルのルート表現です。
    private struct Payload: Decodable {
        let version: Int
        let entries: [Entry]
    }

    /// 標準バンドルリソースからロード済みの共有辞書インスタンスです。
    public static let shared = StandardDTCDictionary()

    /// 辞書リソースの読み込みとデコードに成功したかを示します。
    public let isDictionaryLoaded: Bool

    /// 標準コードをキーにした辞書エントリの索引です。
    private let entriesByCode: [String: Entry]

    /// 読み込まれている全標準 DTC エントリをコード昇順で返します。
    public var allEntries: [Entry] {
        entriesByCode.values.sorted { $0.code < $1.code }
    }

    /// 辞書に収録されている有効エントリ数です。
    public var entryCount: Int {
        entriesByCode.count
    }

    /// 標準バンドルリソース（`Bundle.module`）から標準 DTC 辞書を安全に読み込みます。
    ///
    /// 責務: モジュールバンドルの既定辞書を読み込み、失敗時は空辞書へ安全フォールバックします。
    public init() {
        self.init(bundle: .module)
    }

    /// 指定バンドルの JSON リソースから標準 DTC 辞書を安全に読み込みます。
    ///
    /// 責務: リソース未検出やデコード失敗時も `fatalError` を起こさず空辞書へ安全フォールバックします。
    /// - Parameters:
    ///   - bundle: 辞書 JSON を含むバンドル。
    ///   - resourceName: リソース名（拡張子なし）。
    ///   - resourceExtension: リソース拡張子。
    public init(
        bundle: Bundle,
        resourceName: String = "StandardDTCDictionary",
        resourceExtension: String = "json"
    ) {
        guard let url = bundle.url(forResource: resourceName, withExtension: resourceExtension),
              let data = try? Data(contentsOf: url) else {
            self.init(entries: [], isDictionaryLoaded: false)
            return
        }
        self.init(jsonData: data)
    }

    /// JSON データから標準 DTC 辞書をデコードして初期化します。
    ///
    /// 責務: JSON バイナリを解析し、失敗時は空辞書かつ未ロード状態として安全に初期化します。
    /// - Parameter jsonData: 辞書 JSON の生データ。
    public init(jsonData: Data) {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: jsonData) else {
            self.init(entries: [], isDictionaryLoaded: false)
            return
        }
        self.init(entries: payload.entries, isDictionaryLoaded: true)
    }

    /// 指定されたエントリ配列から標準 DTC 辞書を構築します。
    ///
    /// 責務: SAE J2012 標準汎用領域に属するエントリのみを大文字正規化して索引化します。
    /// - Parameters:
    ///   - entries: 登録する辞書エントリ一覧。
    ///   - isDictionaryLoaded: 辞書ロード済みフラグ。
    public init(entries: [Entry], isDictionaryLoaded: Bool = true) {
        self.entriesByCode = Self.indexStandardEntries(entries)
        self.isDictionaryLoaded = isDictionaryLoaded
    }

    /// 故障コード文字列に対応する標準辞書エントリを取得します。
    ///
    /// 責務: SAE J2012 標準汎用領域のコードのみを対象として辞書エントリを検索します。
    /// - Parameter code: 検索対象の故障コード文字列。
    /// - Returns: 一致する標準辞書エントリ。メーカー固有コードや未収録時は `nil`。
    public func entry(for code: String) -> Entry? {
        let normalized = Self.normalize(code)
        guard DiagnosticTroubleCodeDecoderPolicy.isStandardSAEJ2012(code: normalized) else {
            return nil
        }
        return entriesByCode[normalized]
    }

    /// 故障コード文字列に対する日本語解説と点検目安を返します。
    ///
    /// 責務: 標準汎用コードは辞書解説（未収録時は系統別案内）、メーカー固有・予約領域は推測せず専門確認推奨案内を返します。
    /// - Parameter code: 対象の故障コード文字列。
    /// - Returns: 客観的な解説および点検目安情報。
    public func explanation(for code: String) -> DiagnosticTroubleCodeExplanation {
        let normalized = Self.normalize(code)
        let system = DiagnosticTroubleCodeDecoderPolicy.system(of: normalized) ?? .powertrain
        guard DiagnosticTroubleCodeDecoderPolicy.isStandardSAEJ2012(code: normalized) else {
            return Self.manufacturerSpecificExplanation(code: normalized, system: system)
        }
        if let entry = entriesByCode[normalized] {
            return DiagnosticTroubleCodeExplanation(
                code: normalized,
                system: entry.system,
                isManufacturerSpecific: false,
                summaryText: entry.summary,
                inspectionHintText: entry.inspectionHint
            )
        }
        return Self.unlistedStandardExplanation(code: normalized, system: system)
    }

    /// デコード済み故障コード値型に対する日本語解説と点検目安を返します。
    ///
    /// 責務: `isStandardSAEJ2012` 判定を尊重し、標準コードの辞書参照またはメーカー固有案内を返します。
    /// - Parameter troubleCode: デコード済みの故障コード値型。
    /// - Returns: 客観的な解説および点検目安情報。
    public func explanation(for troubleCode: DiagnosticTroubleCode) -> DiagnosticTroubleCodeExplanation {
        let normalized = Self.normalize(troubleCode.code)
        guard troubleCode.isStandardSAEJ2012,
              DiagnosticTroubleCodeDecoderPolicy.isStandardSAEJ2012(code: normalized) else {
            return Self.manufacturerSpecificExplanation(code: normalized, system: troubleCode.system)
        }
        return explanation(for: normalized)
    }

    /// 系統区分に対応する日本語表示名を返します。
    ///
    /// 責務: `P` / `C` / `B` / `U` の系統区分を日本語の系統名称へ変換します。
    /// - Parameter system: 系統区分。
    /// - Returns: 系統の日本語名称。
    public static func systemDisplayName(for system: DiagnosticTroubleCodeSystem) -> String {
        switch system {
        case .powertrain:
            return "パワートレイン系（P）"
        case .chassis:
            return "シャシー系（C）"
        case .body:
            return "ボディ系（B）"
        case .network:
            return "ネットワーク通信系（U）"
        }
    }

    /// エントリ配列から標準汎用コードのみを抽出しコード別に索引化します。
    ///
    /// 責務: 非標準領域の誤登録を除外し、コード文字列を大文字化した辞書マップを構築します。
    private static func indexStandardEntries(_ entries: [Entry]) -> [String: Entry] {
        var map: [String: Entry] = [:]
        map.reserveCapacity(entries.count)
        for entry in entries {
            let normalized = normalize(entry.code)
            guard DiagnosticTroubleCodeDecoderPolicy.isStandardSAEJ2012(code: normalized),
                  let parsedSystem = DiagnosticTroubleCodeDecoderPolicy.system(of: normalized),
                  parsedSystem == entry.system else {
                continue
            }
            map[normalized] = Entry(
                code: normalized,
                system: entry.system,
                summary: entry.summary,
                inspectionHint: entry.inspectionHint
            )
        }
        return map
    }

    /// メーカー固有・予約領域コード向けのフォールバック解説を生成します。
    ///
    /// 責務: 推測解説を行わず、系統区分と専門拠点での確認推奨案内を組み立てます。
    private static func manufacturerSpecificExplanation(
        code: String,
        system: DiagnosticTroubleCodeSystem
    ) -> DiagnosticTroubleCodeExplanation {
        let systemName = systemDisplayName(for: system)
        return DiagnosticTroubleCodeExplanation(
            code: code,
            system: system,
            isManufacturerSpecific: true,
            summaryText: "メーカー固有コード（ディーラー・整備工場での確認推奨）",
            inspectionHintText: "\(systemName)のメーカー固有・予約領域コードのため、車両メーカーの資料に基づくディーラー・整備工場での確認が推奨されます。"
        )
    }

    /// オフライン辞書に未収録の標準汎用コード向けフォールバック解説を生成します。
    ///
    /// 責務: 標準コードの系統区分を明示しつつ、未収録である事実と客観的な確認目安を返します。
    private static func unlistedStandardExplanation(
        code: String,
        system: DiagnosticTroubleCodeSystem
    ) -> DiagnosticTroubleCodeExplanation {
        let systemName = systemDisplayName(for: system)
        return DiagnosticTroubleCodeExplanation(
            code: code,
            system: system,
            isManufacturerSpecific: false,
            summaryText: "\(systemName)の標準汎用 OBD-II コード（辞書未収録）",
            inspectionHintText: "本アプリのオフライン標準辞書に個別解説が未収録の標準汎用コードです。車両の資料や関連ログとあわせた確認が推奨されます。"
        )
    }

    /// 故障コード文字列の前後空白を除去し大文字へ正規化します。
    ///
    /// 責務: 検索および出力表記の揺れを吸収します。
    private static func normalize(_ code: String) -> String {
        code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }
}
