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
        deletedAt: Date? = nil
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
    }
}
