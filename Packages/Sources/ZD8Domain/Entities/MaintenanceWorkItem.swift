import Foundation

/// 1件の整備で行った作業1行です。作業の型と部品、その部品の入力項目を持ちます。
nonisolated public struct MaintenanceWorkItem: Identifiable, Equatable, Codable, Sendable {
    /// 作業項目の安定IDです。
    public let id: UUID
    /// 作業の型です。
    public var workType: MaintenanceWorkType
    /// カタログの部品IDです。nil は自由記録を表します。
    public var partID: MaintenanceCatalogPartID?
    /// 自由記録の部品名です。
    public var customPartName: String
    /// 項目IDごとの入力値です。
    public var fieldValues: [MaintenanceFieldID: MaintenanceFieldValue]
    /// 次回の目安です。
    public var nextDue: MaintenanceInterval?
    /// この明細の費用です。
    public var cost: Decimal?
    /// 項目固有の作業メモです。
    public var notes: String
    /// 明細に紐づけた写真IDです。
    public var photoIDs: [UUID]

    /// 作業の型を起点に明細を生成します。
    ///
    /// 責務: 1行の作業へ部品、入力値、費用、写真を関連付けます。
    public init(
        id: UUID = UUID(),
        workType: MaintenanceWorkType,
        partID: MaintenanceCatalogPartID? = nil,
        customPartName: String = "",
        fieldValues: [MaintenanceFieldID: MaintenanceFieldValue] = [:],
        nextDue: MaintenanceInterval? = nil,
        cost: Decimal? = nil,
        notes: String = "",
        photoIDs: [UUID] = []
    ) {
        self.id = id
        self.workType = workType
        self.partID = partID
        self.customPartName = customPartName
        self.fieldValues = fieldValues
        self.nextDue = nextDue
        self.cost = cost
        self.notes = notes
        self.photoIDs = photoIDs
    }

    /// 文字列項目を読み書きします。空文字を書くと項目を取り除きます。
    ///
    /// 責務: 1つの項目IDの文字列値を画面の入力欄へ橋渡しします。
    public subscript(text id: MaintenanceFieldID) -> String {
        get {
            if case let .text(value) = fieldValues[id] { return value }
            return ""
        }
        set { fieldValues[id] = newValue.isEmpty ? nil : .text(newValue) }
    }

    /// 数値項目を読み書きします。nil を書くと項目を取り除きます。
    ///
    /// 責務: 1つの項目IDの数値を画面の入力欄へ橋渡しします。
    public subscript(number id: MaintenanceFieldID) -> Double? {
        get {
            if case let .number(value) = fieldValues[id] { return value }
            return nil
        }
        set { fieldValues[id] = newValue.map { .number($0) } }
    }
}
