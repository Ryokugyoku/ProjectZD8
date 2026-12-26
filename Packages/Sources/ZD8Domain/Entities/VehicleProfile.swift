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
    /// ユーザー入力または確認済みの車両型式コードです（例: `ZC6`, `ZD8`, `ZN8`）。
    public var modelCode: String?
    /// 法定検査・車検の満了年月日（UTC 00:00 正規化保持）です。
    public var inspectionDueDate: Date?
    /// 実験的（`.experimental`）PID を収集・設定表示対象に含めるかどうかです。
    public var collectsExperimentalPIDs: Bool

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
        case modelCode
        case inspectionDueDate
        case collectsExperimentalPIDs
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
        analysisPreferences: VehicleAnalysisPreferences? = nil,
        modelCode: String? = nil,
        inspectionDueDate: Date? = nil,
        collectsExperimentalPIDs: Bool = false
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
        self.modelCode = modelCode
        self.inspectionDueDate = inspectionDueDate
        self.collectsExperimentalPIDs = collectsExperimentalPIDs
    }

    /// デコーダから車両プロフィールを復元します。
    ///
    /// 責務: 既存必須フィールドの厳格復号を維持しつつ、後方互換用任意キー欠落 JSON を `nil` として復号します。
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
        modelCode = try container.decodeIfPresent(String.self, forKey: .modelCode)
        inspectionDueDate = try container.decodeIfPresent(Date.self, forKey: .inspectionDueDate)
        collectsExperimentalPIDs = try container.decodeIfPresent(
            Bool.self,
            forKey: .collectsExperimentalPIDs
        ) ?? false
    }

    /// エンコーダへ車両プロフィールを書き出します。
    ///
    /// 責務: 全車両プロフィール項目および設定済みの任意属性を符号化します。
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
        try container.encodeIfPresent(modelCode, forKey: .modelCode)
        try container.encodeIfPresent(inspectionDueDate, forKey: .inspectionDueDate)
        try container.encode(collectsExperimentalPIDs, forKey: .collectsExperimentalPIDs)
    }

    /// 既存の登録車両へ観測した VIN または OBD 識別子を安全に紐づけた新しいプロフィールを返します。
    ///
    /// 責務: 削除済み車両や既存識別子と矛盾する上書きを拒否し、`id` と全プロフィール項目を保持したまま
    /// 空だった識別子だけを正規化して補完します。
    /// - Parameters:
    ///   - vin: 観測した VIN。未観測時は `nil`。
    ///   - obdIdentifier: 観測した非 VIN の OBD 識別子。未観測時は `nil`。
    ///   - updatedAt: 紐づけ適用時の更新日時。
    /// - Returns: 識別子と更新日時を更新した新しい `VehicleProfile`。
    /// - Throws: `VehicleProfileIdentifierLinkingError`。
    public func linkingIdentifiers(
        vin: String?,
        obdIdentifier: String?,
        updatedAt: Date = Date()
    ) throws -> VehicleProfile {
        guard deletedAt == nil else {
            throw VehicleProfileIdentifierLinkingError.deletedVehicle
        }
        let policy = VehicleConnectionMatchingPolicy()
        let incomingVIN = policy.normalizedIdentifier(vin)
        let incomingOBD = policy.normalizedIdentifier(obdIdentifier)
        guard incomingVIN != nil || incomingOBD != nil else {
            throw VehicleProfileIdentifierLinkingError.missingIdentifiers
        }
        let resolvedVIN = try Self.resolvedLinkedVIN(
            existing: self.vin,
            incoming: incomingVIN,
            policy: policy
        )
        let resolvedOBD = try Self.resolvedLinkedOBDIdentifier(
            existing: self.obdIdentifier,
            incoming: incomingOBD,
            policy: policy
        )
        return VehicleProfile(
            id: id,
            vin: resolvedVIN,
            obdIdentifier: resolvedOBD,
            name: name,
            manufacturer: manufacturer,
            engineModel: engineModel,
            powertrain: powertrain,
            energySources: energySources,
            tankCapacityLiters: tankCapacityLiters,
            modelYear: modelYear,
            note: note,
            photoData: photoData,
            isDefault: isDefault,
            updatedAt: max(updatedAt, self.updatedAt),
            deletedAt: deletedAt,
            analysisPreferences: analysisPreferences,
            modelCode: modelCode,
            inspectionDueDate: inspectionDueDate,
            collectsExperimentalPIDs: collectsExperimentalPIDs
        )
    }

    /// 既存 VIN と観測 VIN を照合し、矛盾がなければ保存用 VIN を返します。
    ///
    /// 責務: 既存 VIN が非空かつ観測 VIN と異なる場合に拒否し、空→非空または一致時は正規化済み値を採用します。
    private static func resolvedLinkedVIN(
        existing: String,
        incoming: String?,
        policy: VehicleConnectionMatchingPolicy
    ) throws -> String {
        let normalizedExisting = policy.normalizedIdentifier(existing)
        guard let incoming else {
            return normalizedExisting ?? ""
        }
        if let normalizedExisting, normalizedExisting != incoming {
            throw VehicleProfileIdentifierLinkingError.conflictingVIN
        }
        return incoming
    }

    /// 既存 OBD 識別子と観測 OBD 識別子を照合し、矛盾がなければ保存用 OBD 識別子を返します。
    ///
    /// 責務: 既存 OBD 識別子が非空かつ観測値と異なる場合に拒否し、空→非空または一致時は正規化済み値を採用します。
    private static func resolvedLinkedOBDIdentifier(
        existing: String?,
        incoming: String?,
        policy: VehicleConnectionMatchingPolicy
    ) throws -> String? {
        let normalizedExisting = policy.normalizedIdentifier(existing)
        guard let incoming else {
            return normalizedExisting
        }
        if let normalizedExisting, normalizedExisting != incoming {
            throw VehicleProfileIdentifierLinkingError.conflictingOBDIdentifier
        }
        return incoming
    }
}
