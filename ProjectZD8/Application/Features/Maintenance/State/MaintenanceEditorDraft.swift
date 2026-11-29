import Foundation

/// 整備編集画面へ表示する未保存入力です。
nonisolated struct MaintenanceEditorDraft: Equatable, Sendable {
    /// 編集元記録IDです。
    let recordID: MaintenanceRecordID?
    /// 必ず関連付ける登録車両IDです。
    var vehicleID: VehicleID
    /// 作業表題です。`isTitleCustomized` が false の間は保存されません。
    var title: String
    /// 表題を手で変えたかを示します。
    var isTitleCustomized: Bool
    /// 作業実施日時です。
    var performedAt: Date
    /// 走行距離入力です。
    var odometerKilometers: Double?
    /// 実施者です。
    var performer: MaintenancePerformer
    /// 費用の合計です。
    var totalCost: Decimal?
    /// 作業全体の詳細記録です。
    var notes: String
    /// 記録の進行状態です。
    var status: MaintenanceRecordStatus
    /// 部品ごとの作業入力です。
    var workItems: [MaintenanceWorkItem]
    /// 作業写真です。
    var photos: [MaintenancePhoto]
    /// 分解・締結証跡です。
    var fastenerGroups: [MaintenanceFastenerGroup]
    /// 損傷の内容です。nil でなければ損傷の記録の入力です。
    var damage: MaintenanceDamageReport?
    /// 編集元の作成日時です。
    let createdAt: Date
    /// 編集開始時の内容です。未保存の変更の判定に使います。
    private(set) var baseline: MaintenanceRecord

    /// 比較用の記録に使う固定のIDです。新規入力はIDを持たないため共通の値で比べます。
    private static let comparisonID = MaintenanceRecordID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000000") ?? UUID())
    /// 比較用の記録に使う固定の更新日時です。
    private static let comparisonDate = Date(timeIntervalSince1970: 0)

    /// 新規整備入力を車両から生成します。
    ///
    /// 責務: 1台分の未保存整備入力を安全な初期値で生成します。
    /// - Parameters:
    ///   - vehicleID: 整備対象の登録車両ID。
    ///   - now: 初期の実施日時と作成日時。
    init(vehicleID: VehicleID, now: Date = Date()) {
        recordID = nil
        self.vehicleID = vehicleID
        title = ""
        isTitleCustomized = false
        performedAt = now
        odometerKilometers = nil
        performer = .selfService
        totalCost = nil
        notes = ""
        status = .completed
        workItems = []
        photos = []
        fastenerGroups = []
        damage = nil
        createdAt = now
        baseline = MaintenanceRecord(vehicleID: vehicleID, title: "")
        resetBaseline()
    }

    /// 保存済み記録から編集入力を生成します。
    ///
    /// 責務: 1件のDomain整備記録を変更可能な画面入力へ写像します。
    /// - Parameter record: 編集する保存済み整備記録。
    init(record: MaintenanceRecord) {
        recordID = record.id
        vehicleID = record.vehicleID
        title = record.title
        isTitleCustomized = record.isTitleCustomized
        performedAt = record.performedAt
        odometerKilometers = record.odometerKilometers
        performer = record.performer
        totalCost = record.totalCost
        notes = record.notes
        status = record.status
        workItems = record.workItems
        photos = record.photos
        fastenerGroups = record.fastenerGroups
        damage = record.damage
        createdAt = record.createdAt
        baseline = record
        resetBaseline()
    }

    /// 記録の重さを明細と締結記録から導きます。
    var hasHeavyWork: Bool {
        workItems.contains { $0.workType.isHeavy } || !fastenerGroups.isEmpty
    }

    /// 損傷の記録の入力かを示します。
    var isDamageReport: Bool { damage != nil }

    /// 画面の表題欄が読み書きする表題です。入力があれば手入力の表題として扱い、空にすると自動の表題へ戻します。
    var editedTitle: String {
        get { title }
        set {
            title = newValue
            isTitleCustomized = !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// 編集開始時から内容が変わったかを示します。
    var hasUnsavedChanges: Bool {
        comparisonRecord() != baseline
    }

    /// 現在の内容を編集開始時の内容として記憶します。
    ///
    /// 責務: 作成直後に入れた初期の明細を「未保存の変更」に数えないようにします。
    mutating func resetBaseline() {
        baseline = comparisonRecord()
    }

    /// 個別締結へ完了日時を記録します。
    ///
    /// 責務: 指定した1本の締結証跡へ渡された完了日時を設定します。
    /// - Parameters:
    ///   - groupID: 締結グループID。
    ///   - evidenceID: 個別締結証跡ID。
    ///   - date: 完了日時。
    mutating func confirmFastener(groupID: UUID, evidenceID: UUID, at date: Date) {
        guard let groupIndex = fastenerGroups.firstIndex(where: { $0.id == groupID }),
              let evidenceIndex = fastenerGroups[groupIndex].installations.firstIndex(where: { $0.id == evidenceID })
        else { return }
        fastenerGroups[groupIndex].installations[evidenceIndex].tightenedAt = date
    }

    /// 最新の作業写真を個別締結証跡へ関連付けます。
    ///
    /// 責務: 最新写真のIDを指定した1本の締結証跡へ重複なく追加します。
    /// - Parameters:
    ///   - groupID: 締結グループID。
    ///   - evidenceID: 個別締結証跡ID。
    mutating func linkLatestPhoto(groupID: UUID, evidenceID: UUID) {
        guard let photoID = photos.last?.id,
              let groupIndex = fastenerGroups.firstIndex(where: { $0.id == groupID }),
              let evidenceIndex = fastenerGroups[groupIndex].installations.firstIndex(where: { $0.id == evidenceID }),
              !fastenerGroups[groupIndex].installations[evidenceIndex].photoIDs.contains(photoID)
        else { return }
        fastenerGroups[groupIndex].installations[evidenceIndex].photoIDs.append(photoID)
    }

    /// 入力をDomain整備記録へ変換します。
    ///
    /// 責務: 未保存入力1件を保存用の記録へ写します。手入力でない表題は空文字にし、締結記録はそのまま残します。
    /// - Parameter updatedAt: 更新日時。
    /// - Returns: 保存する整備記録。
    func makeRecord(updatedAt: Date) -> MaintenanceRecord {
        makeRecord(id: recordID ?? MaintenanceRecordID(), updatedAt: updatedAt)
    }

    /// 比較用に固定のIDと日時で記録へ変換します。
    ///
    /// 責務: 新規入力のIDの違いを無視して内容だけを比べられる形にします。
    private func comparisonRecord() -> MaintenanceRecord {
        makeRecord(id: Self.comparisonID, updatedAt: Self.comparisonDate)
    }

    /// 指定のIDと更新日時で記録へ変換します。
    ///
    /// 責務: 入力の各項目を記録へ写します。
    private func makeRecord(id: MaintenanceRecordID, updatedAt: Date) -> MaintenanceRecord {
        MaintenanceRecord(
            id: id,
            vehicleID: vehicleID,
            title: isTitleCustomized ? title.trimmingCharacters(in: .whitespacesAndNewlines) : "",
            isTitleCustomized: isTitleCustomized,
            performedAt: performedAt,
            odometerKilometers: odometerKilometers,
            performer: performer,
            totalCost: totalCost,
            notes: notes,
            status: status,
            workItems: workItems,
            photos: photos,
            fastenerGroups: fastenerGroups,
            createdAt: createdAt,
            updatedAt: updatedAt,
            damage: damage
        )
    }
}
