import Foundation
import ZD8Domain

/// 旧形式(`schemaVersion` なし)の整備記録JSONを手書きで組み立てる検証用の部品です。
///
/// 旧定義の符号化規則に合わせます。IDは `{"rawValue": "<UUID>"}`、日時は2001-01-01起点の秒数、`Data` はBase64です。
nonisolated public enum MaintenanceLegacyJSONFixtures {
    /// フィクスチャ変換失敗時のエラーです。
    private enum FixtureError: Error {
        /// 変換結果に作業明細が含まれていません。
        case missingConvertedWorkItem
    }

    /// 記録IDのUUID文字列です。
    public static let recordID = "11111111-1111-1111-1111-111111111111"
    /// 車両IDのUUID文字列です。
    public static let vehicleID = "22222222-2222-2222-2222-222222222222"
    /// 明細IDのUUID文字列です。
    public static let itemID = "33333333-3333-3333-3333-333333333333"
    /// 写真IDのUUID文字列です。
    public static let photoID = "44444444-4444-4444-4444-444444444444"
    /// 実施日時の秒数(2001-01-01起点)です。
    public static let performedAt: TimeInterval = 700_000_000
    /// 作成日時の秒数(2001-01-01起点)です。
    public static let createdAt: TimeInterval = 700_000_100
    /// 更新日時の秒数(2001-01-01起点)です。
    public static let updatedAt: TimeInterval = 700_000_200

    /// 旧形式の1明細をJSON文字列にします。
    ///
    /// 責務: 旧 `MaintenanceWorkItem` のキーをすべて持つオブジェクトを返します(`quantity` が `nil` の時はキーを省く)。
    /// - Returns: 旧形式の明細JSON。
    public static func itemJSON(
        id: String = itemID,
        component: String,
        operation: String,
        partName: String = "",
        productName: String = "",
        manufacturer: String = "",
        specification: String = "",
        quantity: Double? = nil,
        unit: String = "",
        notes: String = ""
    ) -> String {
        let quantityPart = quantity.map { "\"quantity\": \($0)," } ?? ""
        return """
            {"id": "\(id)", "component": "\(component)", "operation": "\(operation)",
             "partName": "\(partName)", "productName": "\(productName)", "manufacturer": "\(manufacturer)",
             "specification": "\(specification)", \(quantityPart) "unit": "\(unit)", "notes": "\(notes)"}
            """
    }

    /// 旧形式の1記録をJSON文字列にします。
    ///
    /// 責務: 旧 `MaintenanceRecord` のキーを持つオブジェクトを返します(`odometerKilometers`・`deletedAt` は `nil` なら省く)。
    /// - Returns: 旧形式の記録JSON。
    public static func recordJSON(
        kind: String,
        title: String = "Legacy",
        items: [String] = [],
        photos: [String] = [],
        fastenerGroups: [String] = [],
        odometer: Double? = nil,
        deletedAt: TimeInterval? = nil
    ) -> String {
        let odometerPart = odometer.map { "\"odometerKilometers\": \($0)," } ?? ""
        let deletedPart = deletedAt.map { ", \"deletedAt\": \($0)" } ?? ""
        return """
            {"id": {"rawValue": "\(recordID)"}, "vehicleID": {"rawValue": "\(vehicleID)"},
             "kind": "\(kind)", "title": "\(title)", "performedAt": \(performedAt), \(odometerPart)
             "notes": "record notes", "workItems": [\(items.joined(separator: ","))],
             "photos": [\(photos.joined(separator: ","))], "fastenerGroups": [\(fastenerGroups.joined(separator: ","))],
             "createdAt": \(createdAt), "updatedAt": \(updatedAt)\(deletedPart)}
            """
    }

    /// 旧形式の写真JSONです。画像データは `[0x01, 0x02]`(Base64で `AQI=`)です。
    public static var photoJSON: String {
        "{\"id\": \"\(photoID)\", \"data\": \"AQI=\", \"caption\": \"Before\", \"capturedAt\": 1000}"
    }

    /// 旧形式の写真に対応する期待値です。
    public static var expectedPhoto: MaintenancePhoto {
        MaintenancePhoto(
            id: UUID(uuidString: photoID)!,
            data: Data([0x01, 0x02]),
            caption: "Before",
            capturedAt: Date(timeIntervalSinceReferenceDate: 1000)
        )
    }

    /// 旧形式の締結グループJSONです(個別締結証跡を1本含む)。
    public static var fastenerGroupJSON: String {
        """
        {"id": "55555555-5555-5555-5555-555555555555", "name": "Head", "location": "Bank A", "expectedCount": 10,
         "removedCount": 9, "removalNotes": "one lost", "removalPhotoIDs": ["\(photoID)"],
         "installations": [{"id": "66666666-6666-6666-6666-666666666666", "position": "A1", "torqueNewtonMeters": 30,
         "tool": "Wrench", "tightenedBy": "Me", "tightenedAt": 500, "photoIDs": [], "notes": "ok"}]}
        """
    }

    /// 旧形式の締結グループに対応する期待値です。
    public static var expectedFastenerGroup: MaintenanceFastenerGroup {
        MaintenanceFastenerGroup(
            id: UUID(uuidString: "55555555-5555-5555-5555-555555555555")!,
            name: "Head",
            location: "Bank A",
            expectedCount: 10,
            removedCount: 9,
            removalNotes: "one lost",
            removalPhotoIDs: [UUID(uuidString: photoID)!],
            installations: [
                FastenerInstallationEvidence(
                    id: UUID(uuidString: "66666666-6666-6666-6666-666666666666")!,
                    position: "A1",
                    torqueNewtonMeters: 30,
                    tool: "Wrench",
                    tightenedBy: "Me",
                    tightenedAt: Date(timeIntervalSinceReferenceDate: 500),
                    notes: "ok"
                )
            ]
        )
    }

    /// JSON文字列をUTF-8の `Data` にします。
    public static func data(_ json: String) -> Data {
        Data(json.utf8)
    }

    /// 旧形式JSONを `MaintenanceLegacyRecordV1` として復号し、変換器で新形式へ変換します。
    ///
    /// 責務: 変換器単体の検証で、復号から変換までを1回で行います。
    /// - Parameter json: 旧形式の記録JSON。
    /// - Returns: 変換後の記録。
    public static func convert(_ json: String) throws -> MaintenanceRecord {
        let legacy = try JSONDecoder().decode(MaintenanceLegacyRecordV1.self, from: data(json))
        return MaintenanceLegacyRecordConverter.convert(legacy)
    }

    /// 旧の部品・作業・記録区分だけを指定した1明細の記録を変換し、その明細を返します。
    ///
    /// 責務: 部品の対応と作業の型の規則を検証するため、変換後の先頭明細を取り出します。
    /// - Returns: 変換後の先頭の作業明細。
    public static func convertedItem(kind: String, component: String, operation: String) throws -> MaintenanceWorkItem {
        let json = recordJSON(kind: kind, items: [itemJSON(component: component, operation: operation)])
        let record = try convert(json)
        guard let item = record.workItems.first else {
            throw FixtureError.missingConvertedWorkItem
        }
        return item
    }
}
