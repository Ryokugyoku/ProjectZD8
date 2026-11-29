import Foundation

/// 整備記録に添付する写真エビデンスです。
nonisolated struct MaintenancePhoto: Identifiable, Equatable, Codable, Sendable {
    /// 写真を同期先でも識別する安定IDです。
    let id: UUID
    /// 写真の画像データです。
    let data: Data
    /// 写真が示す内容の説明です。
    var caption: String
    /// 写真を記録へ追加した日時です。
    let capturedAt: Date

    /// 画像データを説明付きの整備エビデンスへ変換します。
    ///
    /// 責務: 1枚の画像を追跡可能な整備写真として生成します。
    init(id: UUID = UUID(), data: Data, caption: String = "", capturedAt: Date = Date()) {
        self.id = id
        self.data = data
        self.caption = caption
        self.capturedAt = capturedAt
    }
}

/// 1本の締結部品に対する組立時エビデンスです。
nonisolated struct FastenerInstallationEvidence: Identifiable, Equatable, Codable, Sendable {
    /// 締結証跡の安定IDです。
    let id: UUID
    /// 図面、写真、現物と照合できる取付位置です。
    var position: String
    /// 実際に締め付けたトルク値です。
    var torqueNewtonMeters: Double?
    /// 使用した工具またはトルクレンチです。
    var tool: String
    /// 締結を実施した担当者です。
    var tightenedBy: String
    /// 締結を実施した日時です。
    var tightenedAt: Date?
    /// 締結状態を示す写真IDです。
    var photoIDs: [UUID]
    /// 個別締結に関する補足です。
    var notes: String

    /// 位置を起点に個別締結証跡を生成します。
    ///
    /// 責務: 1本の締結位置へトルクと実施情報を関連付けます。
    init(
        id: UUID = UUID(),
        position: String,
        torqueNewtonMeters: Double? = nil,
        tool: String = "",
        tightenedBy: String = "",
        tightenedAt: Date? = nil,
        photoIDs: [UUID] = [],
        notes: String = ""
    ) {
        self.id = id
        self.position = position
        self.torqueNewtonMeters = torqueNewtonMeters
        self.tool = tool
        self.tightenedBy = tightenedBy
        self.tightenedAt = tightenedAt
        self.photoIDs = photoIDs
        self.notes = notes
    }
}

/// 分解時のネジ本数と組立時の個別締結証跡をまとめます。
nonisolated struct MaintenanceFastenerGroup: Identifiable, Equatable, Codable, Sendable {
    /// 締結グループの安定IDです。
    let id: UUID
    /// エンジン部位やカバー名などのグループ名称です。
    var name: String
    /// 車両上の分解位置です。
    var location: String
    /// 分解前に想定した本数です。
    var expectedCount: Int?
    /// 分解時に実際に回収した本数です。
    var removedCount: Int
    /// 分解順序、保管場所、異常などの記録です。
    var removalNotes: String
    /// 分解状態を示す写真IDです。
    var removalPhotoIDs: [UUID]
    /// 組立時に1本ずつ残す締結証跡です。
    var installations: [FastenerInstallationEvidence]

    /// 任意のエンジン構成に対応する可変締結グループを生成します。
    ///
    /// 責務: 1か所の分解本数と個別組立証跡を追跡可能にします。
    init(
        id: UUID = UUID(),
        name: String,
        location: String = "",
        expectedCount: Int? = nil,
        removedCount: Int = 0,
        removalNotes: String = "",
        removalPhotoIDs: [UUID] = [],
        installations: [FastenerInstallationEvidence] = []
    ) {
        self.id = id
        self.name = name
        self.location = location
        self.expectedCount = expectedCount
        self.removedCount = removedCount
        self.removalNotes = removalNotes
        self.removalPhotoIDs = removalPhotoIDs
        self.installations = installations
    }
}

/// 1台の登録車両へ必ず関連付く整備記録です。重さ(`kind`)は明細から導出します。
nonisolated struct MaintenanceRecord: Identifiable, Equatable, Codable, Sendable {
    /// 現在の保存形式の版番号です。
    static let currentSchemaVersion = 2

    /// 整備記録の安定IDです。
    let id: MaintenanceRecordID
    /// 記録対象となる登録車両の安定IDです。
    let vehicleID: VehicleID
    /// 一覧で作業を識別する表題です。
    var title: String
    /// 表題を手で変えたかを示します。
    var isTitleCustomized: Bool
    /// 整備を実施した日時です。
    var performedAt: Date
    /// 整備時点の走行距離です。
    var odometerKilometers: Double?
    /// 実施者です。
    var performer: MaintenancePerformer
    /// 費用の合計です。
    var totalCost: Decimal?
    /// 作業全体の詳しい記録です。
    var notes: String
    /// 記録の進行状態です。
    var status: MaintenanceRecordStatus
    /// 作業明細です。
    var workItems: [MaintenanceWorkItem]
    /// 作業前後や部品状態を残す写真です。
    var photos: [MaintenancePhoto]
    /// オーバーホール時の分解・締結追跡です。
    var fastenerGroups: [MaintenanceFastenerGroup]
    /// 記録を作成した日時です。
    let createdAt: Date
    /// 最後に記録内容を更新した日時です。
    var updatedAt: Date
    /// 全端末へ削除を伝播する墓石日時です。
    var deletedAt: Date?
    /// 外装の傷・損傷の内容です。nil でない記録を「損傷の記録」とします。
    var damage: MaintenanceDamageReport?

    /// 損傷の記録かを示します。
    var isDamageReport: Bool { damage != nil }

    /// 記録の重さです。重い作業の明細か締結記録があれば重整備です。
    var kind: MaintenanceKind {
        workItems.contains { $0.workType.isHeavy } || !fastenerGroups.isEmpty ? .heavy : .light
    }

    /// 車両IDを必須として整備記録を生成します。
    ///
    /// 責務: 1台の登録車両へ整備内容と証跡を関連付けます。
    init(
        id: MaintenanceRecordID = MaintenanceRecordID(),
        vehicleID: VehicleID,
        title: String,
        isTitleCustomized: Bool = false,
        performedAt: Date = Date(),
        odometerKilometers: Double? = nil,
        performer: MaintenancePerformer = .selfService,
        totalCost: Decimal? = nil,
        notes: String = "",
        status: MaintenanceRecordStatus = .completed,
        workItems: [MaintenanceWorkItem] = [],
        photos: [MaintenancePhoto] = [],
        fastenerGroups: [MaintenanceFastenerGroup] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        deletedAt: Date? = nil,
        damage: MaintenanceDamageReport? = nil
    ) {
        self.id = id
        self.vehicleID = vehicleID
        self.title = title
        self.isTitleCustomized = isTitleCustomized
        self.performedAt = performedAt
        self.odometerKilometers = odometerKilometers
        self.performer = performer
        self.totalCost = totalCost
        self.notes = notes
        self.status = status
        self.workItems = workItems
        self.photos = photos
        self.fastenerGroups = fastenerGroups
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.damage = damage
    }
}

/// 版番号つきの保存形式を扱います。版番号のない旧形式は読み込み時に新形式へ変換します。
nonisolated extension MaintenanceRecord {
    /// 保存形式のキーです。`kind` は書きません。
    private enum CodingKeys: String, CodingKey {
        case schemaVersion, id, vehicleID, title, isTitleCustomized, performedAt, odometerKilometers
        case performer, totalCost, notes, status, workItems, photos, fastenerGroups
        case createdAt, updatedAt, deletedAt, damage
    }

    /// 版番号に応じて新形式または旧形式として復号します。
    ///
    /// 責務: 版番号なしは旧形式として変換し、2は通常復号し、それ以外は破損として拒否します。
    /// - Parameter decoder: 復号元。
    /// - Throws: 未対応の版番号またはJSONが不正な場合の復号エラー。
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decodeIfPresent(Int.self, forKey: .schemaVersion) {
        case nil:
            self = MaintenanceLegacyRecordConverter.convert(try MaintenanceLegacyRecordV1(from: decoder))
        case Self.currentSchemaVersion:
            try self.init(currentFormat: container)
        case let version?:
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Unsupported maintenance record schemaVersion \(version)."
            )
        }
    }

    /// 現在の保存形式から復号します。
    ///
    /// 責務: 版番号2のコンテナから全項目を読み出します。
    /// - Parameter container: 復号中のコンテナ。
    /// - Throws: 必須項目が欠けている場合の復号エラー。
    private init(currentFormat container: KeyedDecodingContainer<CodingKeys>) throws {
        self.init(
            id: try container.decode(MaintenanceRecordID.self, forKey: .id),
            vehicleID: try container.decode(VehicleID.self, forKey: .vehicleID),
            title: try container.decode(String.self, forKey: .title),
            isTitleCustomized: try container.decode(Bool.self, forKey: .isTitleCustomized),
            performedAt: try container.decode(Date.self, forKey: .performedAt),
            odometerKilometers: try container.decodeIfPresent(Double.self, forKey: .odometerKilometers),
            performer: try container.decode(MaintenancePerformer.self, forKey: .performer),
            totalCost: try container.decodeIfPresent(Decimal.self, forKey: .totalCost),
            notes: try container.decode(String.self, forKey: .notes),
            status: try container.decode(MaintenanceRecordStatus.self, forKey: .status),
            workItems: try container.decode([MaintenanceWorkItem].self, forKey: .workItems),
            photos: try container.decode([MaintenancePhoto].self, forKey: .photos),
            fastenerGroups: try container.decode([MaintenanceFastenerGroup].self, forKey: .fastenerGroups),
            createdAt: try container.decode(Date.self, forKey: .createdAt),
            updatedAt: try container.decode(Date.self, forKey: .updatedAt),
            deletedAt: try container.decodeIfPresent(Date.self, forKey: .deletedAt),
            damage: try container.decodeIfPresent(MaintenanceDamageReport.self, forKey: .damage)
        )
    }

    /// 版番号2で符号化します。
    ///
    /// 責務: 全項目と版番号を書き出し、導出値の `kind` は書きません。
    /// - Parameter encoder: 符号化先。
    /// - Throws: 符号化に失敗した場合のエラー。
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.currentSchemaVersion, forKey: .schemaVersion)
        try container.encode(id, forKey: .id)
        try container.encode(vehicleID, forKey: .vehicleID)
        try container.encode(title, forKey: .title)
        try container.encode(isTitleCustomized, forKey: .isTitleCustomized)
        try container.encode(performedAt, forKey: .performedAt)
        try container.encodeIfPresent(odometerKilometers, forKey: .odometerKilometers)
        try container.encode(performer, forKey: .performer)
        try container.encodeIfPresent(totalCost, forKey: .totalCost)
        try container.encode(notes, forKey: .notes)
        try container.encode(status, forKey: .status)
        try container.encode(workItems, forKey: .workItems)
        try container.encode(photos, forKey: .photos)
        try container.encode(fastenerGroups, forKey: .fastenerGroups)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
        try container.encodeIfPresent(deletedAt, forKey: .deletedAt)
        try container.encodeIfPresent(damage, forKey: .damage)
    }
}
