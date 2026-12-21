import Foundation

/// 分解時のネジ本数と組立時の個別締結証跡をまとめます。
nonisolated public struct MaintenanceFastenerGroup: Identifiable, Equatable, Codable, Sendable {
    /// 締結グループの安定IDです。
    public let id: UUID
    /// エンジン部位やカバー名などのグループ名称です。
    public var name: String
    /// 車両上の分解位置です。
    public var location: String
    /// 部位のネジの本数です。分解前に想定した本数として使います。
    public var expectedCount: Int?
    /// 分解時に実際に回収した本数です。
    public var removedCount: Int
    /// 分解順序、保管場所、異常などの記録です。
    public var removalNotes: String
    /// 分解状態を示す写真IDです。
    public var removalPhotoIDs: [UUID]
    /// 組立時に1本ずつ残す締結証跡です。
    public var installations: [FastenerInstallationEvidence]
    /// 規定の段階締めです。例: 30N·m の次に 90°。空なら指定なしです。
    public var specifiedSteps: [MaintenanceTighteningStep]
    /// 締め付け順です。自由入力です。
    public var tighteningOrder: String

    /// 任意のエンジン構成に対応する可変締結グループを生成します。
    ///
    /// 責務: 1か所の分解本数と個別組立証跡を追跡可能にします。
    public init(
        id: UUID = UUID(),
        name: String,
        location: String = "",
        expectedCount: Int? = nil,
        removedCount: Int = 0,
        removalNotes: String = "",
        removalPhotoIDs: [UUID] = [],
        installations: [FastenerInstallationEvidence] = [],
        specifiedSteps: [MaintenanceTighteningStep] = [],
        tighteningOrder: String = ""
    ) {
        self.id = id
        self.name = name
        self.location = location
        self.expectedCount = expectedCount
        self.removedCount = removedCount
        self.removalNotes = removalNotes
        self.removalPhotoIDs = removalPhotoIDs
        self.installations = installations
        self.specifiedSteps = specifiedSteps
        self.tighteningOrder = tighteningOrder
    }
}

/// 段階締めと締め付け順を持たない保存形式も読めるようにします。
nonisolated extension MaintenanceFastenerGroup {
    /// 保存形式のキーです。
    private enum CodingKeys: String, CodingKey {
        case id, name, location, expectedCount, removedCount, removalNotes, removalPhotoIDs
        case installations, specifiedSteps, tighteningOrder
    }

    /// 復号します。
    ///
    /// 責務: 段階締めと締め付け順のキーがなければ既定値(空)で読みます。
    /// - Parameter decoder: 復号元。
    /// - Throws: 必須項目が欠けている場合の復号エラー。
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            name: try container.decode(String.self, forKey: .name),
            location: try container.decode(String.self, forKey: .location),
            expectedCount: try container.decodeIfPresent(Int.self, forKey: .expectedCount),
            removedCount: try container.decode(Int.self, forKey: .removedCount),
            removalNotes: try container.decode(String.self, forKey: .removalNotes),
            removalPhotoIDs: try container.decode([UUID].self, forKey: .removalPhotoIDs),
            installations: try container.decode([FastenerInstallationEvidence].self, forKey: .installations),
            specifiedSteps: try container.decodeIfPresent([MaintenanceTighteningStep].self, forKey: .specifiedSteps) ?? [],
            tighteningOrder: try container.decodeIfPresent(String.self, forKey: .tighteningOrder) ?? ""
        )
    }

    /// 符号化します。
    ///
    /// 責務: 全項目を書き出します。段階締めと締め付け順は空の時は書きません。
    /// - Parameter encoder: 符号化先。
    /// - Throws: 符号化に失敗した場合のエラー。
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(location, forKey: .location)
        try container.encodeIfPresent(expectedCount, forKey: .expectedCount)
        try container.encode(removedCount, forKey: .removedCount)
        try container.encode(removalNotes, forKey: .removalNotes)
        try container.encode(removalPhotoIDs, forKey: .removalPhotoIDs)
        try container.encode(installations, forKey: .installations)
        if !specifiedSteps.isEmpty { try container.encode(specifiedSteps, forKey: .specifiedSteps) }
        if !tighteningOrder.isEmpty { try container.encode(tighteningOrder, forKey: .tighteningOrder) }
    }
}
