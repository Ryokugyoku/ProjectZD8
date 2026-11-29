import Foundation

/// 整備編集画面へ表示する未保存入力です。
struct MaintenanceEditorDraft: Equatable {
    /// 編集元記録IDです。
    let recordID: MaintenanceRecordID?
    /// 必ず関連付ける登録車両IDです。
    var vehicleID: VehicleID
    /// 開始時の軽整備または重整備の区分です。重整備なら締結記録を追加できます。
    var kind: MaintenanceKind
    /// 作業表題です。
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
    /// 編集元の作成日時です。
    let createdAt: Date

    /// 新規整備入力を車両と区分から生成します。
    ///
    /// 責務: 1台分の未保存整備入力を安全な初期値で生成します。
    /// - Parameters:
    ///   - vehicleID: 整備対象の登録車両ID。
    ///   - kind: 軽整備または重整備。
    ///   - now: 初期の実施日時と作成日時。
    init(vehicleID: VehicleID, kind: MaintenanceKind, now: Date = Date()) {
        recordID = nil
        self.vehicleID = vehicleID
        self.kind = kind
        title = ""
        isTitleCustomized = true
        performedAt = now
        odometerKilometers = nil
        performer = .selfService
        totalCost = nil
        notes = ""
        status = .completed
        workItems = []
        photos = []
        fastenerGroups = []
        createdAt = now
    }

    /// 保存済み記録から編集入力を生成します。
    ///
    /// 責務: 1件のDomain整備記録を変更可能な画面入力へ写像します。
    /// - Parameter record: 編集する保存済み整備記録。
    init(record: MaintenanceRecord) {
        recordID = record.id
        vehicleID = record.vehicleID
        kind = record.kind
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
        createdAt = record.createdAt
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
    /// 責務: 未保存入力1件を保存用の記録へ写し、重整備でなければ締結記録を落とします。
    /// - Parameters:
    ///   - title: 前後の空白を除いた表題。
    ///   - updatedAt: 更新日時。
    /// - Returns: 保存する整備記録。
    func makeRecord(title: String, updatedAt: Date) -> MaintenanceRecord {
        MaintenanceRecord(
            id: recordID ?? MaintenanceRecordID(),
            vehicleID: vehicleID,
            title: title,
            isTitleCustomized: isTitleCustomized,
            performedAt: performedAt,
            odometerKilometers: odometerKilometers,
            performer: performer,
            totalCost: totalCost,
            notes: notes,
            status: status,
            workItems: workItems,
            photos: photos,
            fastenerGroups: kind == .heavy ? fastenerGroups : [],
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}

/// 整備画面が描画する同期済み一覧と編集状態です。
struct MaintenanceState: Equatable {
    /// 整備機能の現在段階です。
    enum Phase: Equatable {
        /// 操作待ちです。
        case idle
        /// ローカルとCloudKitを同期しています。
        case syncing
        /// 新規または既存記録を編集中です。
        case editing
        /// 編集内容を保存しています。
        case saving
        /// 読込、保存、同期のいずれかに失敗しました。
        case failed
    }

    /// 現在のワークフロー段階です。
    var phase: Phase = .idle
    /// 整備対象として選べる登録車両です。
    var vehicles: [VehicleProfile] = []
    /// 一覧表示中の登録車両IDです。
    var selectedVehicleID: VehicleID?
    /// 削除墓石を除く整備記録です。
    var records: [MaintenanceRecord] = []
    /// 軽整備または重整備で絞り込む選択です。
    var kindFilter: MaintenanceKind?
    /// 表示中の未保存編集入力です。
    var draft: MaintenanceEditorDraft?
    /// 直近の失敗を説明するローカライズキーです。
    var failureKey: String?
    /// CloudKitとの同期を最後に完了した日時です。
    var lastSynchronizedAt: Date?

    /// 選択車両と区分に一致する表示用記録です。
    var visibleRecords: [MaintenanceRecord] {
        records.filter { record in
            (selectedVehicleID == nil || record.vehicleID == selectedVehicleID)
                && (kindFilter == nil || record.kind == kindFilter)
        }
    }
}
