import Foundation

/// 登録済み車両の識別情報とユーザー編集可能なプロフィールです。
nonisolated public struct VehicleProfile: Identifiable, Equatable, Codable, Sendable {
    /// アプリ内で車両を識別する安定IDです。
    public let id: VehicleID
    /// OBD観測で確認されたVINです。
    public let vin: String
    /// VINと確認できないOBD由来の識別子です。
    public let obdIdentifier: String?
    /// ユーザーが編集できる車両名称です。
    public var name: String
    /// 確認済みまたはユーザー入力のメーカー名です。
    public var manufacturer: String
    /// 確認済みまたはユーザー入力のエンジン型式です。
    public var engineModel: String
    /// 車両の動力構成です。
    public var powertrain: VehiclePowertrainKind
    /// 車両が使用する1件以上のエネルギー源です。
    public var energySources: [VehicleEnergySource]
    /// 液体または気体燃料タンクの容量です。
    public var tankCapacityLiters: Double?
    /// ユーザーが確認したモデル年です。
    public var modelYear: Int?
    /// ユーザーの任意メモです。
    public var note: String
    /// カードへ表示する同期対象画像データです。
    public var photoData: Data?
    /// この車両が既定の接続対象かどうかです。
    public var isDefault: Bool
    /// 最後にプロフィールを更新した日時です。
    public var updatedAt: Date
    /// 端末間削除同期のための削除日時です。未削除なら `nil` です。
    public var deletedAt: Date?
    /// 車両ごとの解析専用設定（オイル熱負荷しきい値・トランスミッション設定）です。
    public var analysisPreferences: VehicleAnalysisPreferences?

    /// 符号化・復号に使うキーです。
    private enum CodingKeys: String, CodingKey {
        case id
        case vin
        case obdIdentifier
        case name
        case manufacturer
        case engineModel
        case powertrain
        case energySources
        case tankCapacityLiters
        case modelYear
        case note
        case photoData
        case isDefault
        case updatedAt
        case deletedAt
        case analysisPreferences
    }

    /// VINとOBD由来識別子を混同せず表示用の代表値を返します。
    public var displayIdentifier: String {
        vin.isEmpty ? (obdIdentifier ?? "") : vin
    }

    /// 登録に必要な車両プロフィールを生成します。
    ///
    /// 責務: 1台分の識別値とユーザー編集値を登録可能なプロフィールへまとめます。
    public init(
        id: VehicleID = VehicleID(),
        vin: String,
        obdIdentifier: String? = nil,
        name: String,
        manufacturer: String = "",
        engineModel: String = "",
        powertrain: VehiclePowertrainKind = .combustion,
        energySources: [VehicleEnergySource] = [.gasolineRegular],
        tankCapacityLiters: Double? = nil,
        modelYear: Int? = nil,
        note: String = "",
        photoData: Data? = nil,
        isDefault: Bool = false,
        updatedAt: Date = Date(),
        deletedAt: Date? = nil,
        analysisPreferences: VehicleAnalysisPreferences? = nil
    ) {
        self.id = id
        self.vin = vin
        self.obdIdentifier = obdIdentifier
        self.name = name
        self.manufacturer = manufacturer
        self.engineModel = engineModel
        self.powertrain = powertrain
        self.energySources = energySources
        self.tankCapacityLiters = tankCapacityLiters
        self.modelYear = modelYear
        self.note = note
        self.photoData = photoData
        self.isDefault = isDefault
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.analysisPreferences = analysisPreferences
    }

    /// デコーダから車両プロフィールを復元します。
    ///
    /// 責務: 既存必須フィールドの厳格復号を維持しつつ、`analysisPreferences` 欠落 JSON を `nil` として後方互換復号します。
    /// - Parameter decoder: デコーダ。
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(VehicleID.self, forKey: .id)
        vin = try container.decode(String.self, forKey: .vin)
        obdIdentifier = try container.decodeIfPresent(String.self, forKey: .obdIdentifier)
        name = try container.decode(String.self, forKey: .name)
        manufacturer = try container.decode(String.self, forKey: .manufacturer)
        engineModel = try container.decode(String.self, forKey: .engineModel)
        powertrain = try container.decode(VehiclePowertrainKind.self, forKey: .powertrain)
        energySources = try container.decode([VehicleEnergySource].self, forKey: .energySources)
        tankCapacityLiters = try container.decodeIfPresent(Double.self, forKey: .tankCapacityLiters)
        modelYear = try container.decodeIfPresent(Int.self, forKey: .modelYear)
        note = try container.decode(String.self, forKey: .note)
        photoData = try container.decodeIfPresent(Data.self, forKey: .photoData)
        isDefault = try container.decode(Bool.self, forKey: .isDefault)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        deletedAt = try container.decodeIfPresent(Date.self, forKey: .deletedAt)
        analysisPreferences = try container.decodeIfPresent(
            VehicleAnalysisPreferences.self,
            forKey: .analysisPreferences
        )
    }

    /// エンコーダへ車両プロフィールを書き出します。
    ///
    /// 責務: 全車両プロフィール項目および設定済みの `analysisPreferences` を符号化します。
    /// - Parameter encoder: エンコーダ。
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(vin, forKey: .vin)
        try container.encodeIfPresent(obdIdentifier, forKey: .obdIdentifier)
        try container.encode(name, forKey: .name)
        try container.encode(manufacturer, forKey: .manufacturer)
        try container.encode(engineModel, forKey: .engineModel)
        try container.encode(powertrain, forKey: .powertrain)
        try container.encode(energySources, forKey: .energySources)
        try container.encodeIfPresent(tankCapacityLiters, forKey: .tankCapacityLiters)
        try container.encodeIfPresent(modelYear, forKey: .modelYear)
        try container.encode(note, forKey: .note)
        try container.encodeIfPresent(photoData, forKey: .photoData)
        try container.encode(isDefault, forKey: .isDefault)
        try container.encode(updatedAt, forKey: .updatedAt)
        try container.encodeIfPresent(deletedAt, forKey: .deletedAt)
        try container.encodeIfPresent(analysisPreferences, forKey: .analysisPreferences)
    }
}
