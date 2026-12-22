import Foundation

/// 車両ごとの駆動・トランスミッション解析設定です。
nonisolated public struct TransmissionAnalysisProfile: Equatable, Codable, Sendable {
    /// トランスミッション種別の判定モードです。
    public var mode: TransmissionKindSelection
    /// ファイナルギア比（最終減速比）です。未設定の場合は `nil`。
    public var finalDriveRatio: Double?
    /// 各変速段のギア比一覧（1速から昇順）です。未設定・CVT 時は空配列です。
    public var gearRatios: [Double]
    /// タイヤ外周長（m）です。未設定の場合は `nil`。
    public var tireCircumferenceMeters: Double?
    /// 適用された車種またはミッションプリセット識別子です。
    public var presetCode: String?

    /// 符号化・復号に使うキーです。
    private enum CodingKeys: String, CodingKey {
        case mode
        case finalDriveRatio
        case gearRatios
        case tireCircumferenceMeters
        case presetCode
    }

    /// 駆動・ミッション解析設定を生成します。
    ///
    /// 責務: ミッション判定モード・ギア比・ファイナル比・タイヤ外周長の設定値をまとめます。
    /// - Parameters:
    ///   - mode: トランスミッション種別モード。
    ///   - finalDriveRatio: ファイナルギア比。
    ///   - gearRatios: 変速段ギア比の配列。
    ///   - tireCircumferenceMeters: タイヤ外周長（m）。
    ///   - presetCode: 適用されたプリセット識別子。
    public init(
        mode: TransmissionKindSelection = .auto,
        finalDriveRatio: Double? = nil,
        gearRatios: [Double] = [],
        tireCircumferenceMeters: Double? = nil,
        presetCode: String? = nil
    ) {
        self.mode = mode
        self.finalDriveRatio = finalDriveRatio
        self.gearRatios = gearRatios
        self.tireCircumferenceMeters = tireCircumferenceMeters
        self.presetCode = presetCode
    }

    /// デコーダから設定を復元します。
    ///
    /// 責務: 欠損した任意配列を空配列として安全に補完しつつ復号します。
    /// - Parameter decoder: デコーダ。
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        mode = try container.decodeIfPresent(TransmissionKindSelection.self, forKey: .mode) ?? .auto
        finalDriveRatio = try container.decodeIfPresent(Double.self, forKey: .finalDriveRatio)
        gearRatios = try container.decodeIfPresent([Double].self, forKey: .gearRatios) ?? []
        tireCircumferenceMeters = try container.decodeIfPresent(Double.self, forKey: .tireCircumferenceMeters)
        presetCode = try container.decodeIfPresent(String.self, forKey: .presetCode)
    }

    /// エンコーダへ設定を書き出します。
    ///
    /// 責務: 全設定項目をキー付きコンテナへ符号化します。
    /// - Parameter encoder: エンコーダ。
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(mode, forKey: .mode)
        try container.encodeIfPresent(finalDriveRatio, forKey: .finalDriveRatio)
        try container.encode(gearRatios, forKey: .gearRatios)
        try container.encodeIfPresent(tireCircumferenceMeters, forKey: .tireCircumferenceMeters)
        try container.encodeIfPresent(presetCode, forKey: .presetCode)
    }
}
