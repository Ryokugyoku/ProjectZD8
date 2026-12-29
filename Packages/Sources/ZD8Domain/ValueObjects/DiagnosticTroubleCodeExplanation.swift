/// 故障コード（DTC）に対する客観的な解説および点検目安情報を表します。
nonisolated public struct DiagnosticTroubleCodeExplanation: Equatable, Hashable, Codable, Sendable {
    /// 対象の 5 文字故障コードです。
    public let code: String
    /// 該当コードの系統区分（P/C/B/U）です。
    public let system: DiagnosticTroubleCodeSystem
    /// メーカー固有または予約領域のコードかどうかです。
    public let isManufacturerSpecific: Bool
    /// 故障コードの概要説明テキストです。
    public let summaryText: String
    /// 確認・点検時の客観的な目安テキストです。
    public let inspectionHintText: String

    /// 故障コードの解説情報を値型として固定します。
    ///
    /// 責務: 標準辞書またはメーカー固有フォールバックから得た客観的解説情報を保持します。
    /// - Parameters:
    ///   - code: 対象の 5 文字故障コード。
    ///   - system: 系統区分。
    ///   - isManufacturerSpecific: メーカー固有・予約領域かどうか。
    ///   - summaryText: 概要説明テキスト。
    ///   - inspectionHintText: 点検目安テキスト。
    public init(
        code: String,
        system: DiagnosticTroubleCodeSystem,
        isManufacturerSpecific: Bool,
        summaryText: String,
        inspectionHintText: String
    ) {
        self.code = code
        self.system = system
        self.isManufacturerSpecific = isManufacturerSpecific
        self.summaryText = summaryText
        self.inspectionHintText = inspectionHintText
    }
}
