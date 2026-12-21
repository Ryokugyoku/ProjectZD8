import Foundation
@testable import ProjectZD8
import ZD8Domain

/// 写真の同期のテストで使う、ユースケースと各Fakeの組です。
@MainActor
struct MaintenancePhotoSyncFixture {
    /// テストで使うアカウント識別子です。
    static let account = "account"

    /// 端末内の保存先Fakeです。
    let local: MaintenanceMarkerLocalFake
    /// 遠隔のカタログのFakeです。
    let catalog: MaintenanceMarkerRemoteFake
    /// 写真の遠隔保存先のFakeです。
    let photos: MaintenancePhotoRemoteStoreFake
    /// 検証対象のユースケースです。
    let useCase: SynchronizeMaintenanceRecordsUseCase

    /// 端末内・カタログ・遠隔の写真を初期状態として組み立てます。
    ///
    /// 責務: 3つのFakeを注入したユースケースを作ります。
    /// - Parameters:
    ///   - local: 端末内の初期の記録。
    ///   - catalog: 遠隔のカタログの初期の記録。
    ///   - remotePhotos: 遠隔にある写真の画像。
    init(local: [MaintenanceRecord] = [], catalog: [MaintenanceRecord] = [], remotePhotos: [UUID: Data] = [:]) {
        let localFake = MaintenanceMarkerLocalFake(records: local)
        let catalogFake = MaintenanceMarkerRemoteFake(records: catalog)
        let photoFake = MaintenancePhotoRemoteStoreFake(remotePhotos: remotePhotos)
        self.local = localFake
        self.catalog = catalogFake
        self.photos = photoFake
        self.useCase = SynchronizeMaintenanceRecordsUseCase(
            localRepository: localFake,
            remoteStore: catalogFake,
            photoStore: photoFake
        )
    }

    /// 同期を1回実行します。
    ///
    /// 責務: 固定のアカウントで `execute` を呼びます。
    /// - Returns: 画面に出す記録。
    @discardableResult
    func run() async throws -> [MaintenanceRecord] {
        try await useCase.execute(accountIdentifier: Self.account)
    }

    /// 端末内に保存された記録を ID で引きます。
    ///
    /// 責務: 同期後の端末内の記録を取り出します。
    /// - Parameter id: 記録 ID。
    /// - Returns: 記録。無ければ `nil`。
    func storedLocal(_ id: MaintenanceRecordID) -> MaintenanceRecord? {
        local.storedRecords.first { $0.id == id }
    }

    /// カタログに保存された記録を ID で引きます。
    ///
    /// 責務: 同期後のカタログの記録を取り出します。
    /// - Parameter id: 記録 ID。
    /// - Returns: 記録。無ければ `nil`。
    func storedCatalog(_ id: MaintenanceRecordID) -> MaintenanceRecord? {
        catalog.storedRecords.first { $0.id == id }
    }

    /// 整備記録を作ります。
    ///
    /// 責務: 写真と更新日時、削除日時を指定した記録を作ります。
    static func record(
        id: MaintenanceRecordID = MaintenanceRecordID(),
        photos: [MaintenancePhoto] = [],
        updatedAt: TimeInterval = 100,
        deletedAt: TimeInterval? = nil
    ) -> MaintenanceRecord {
        MaintenanceRecord(
            id: id,
            vehicleID: VehicleID(),
            title: "Record",
            photos: photos,
            createdAt: Date(timeIntervalSince1970: 1),
            updatedAt: Date(timeIntervalSince1970: updatedAt),
            deletedAt: deletedAt.map { Date(timeIntervalSince1970: $0) }
        )
    }

    /// 画像つきの写真を作ります。
    ///
    /// 責務: ID と画像の文字列から写真を作ります。
    static func photo(_ id: UUID, bytes: String) -> MaintenancePhoto {
        MaintenancePhoto(id: id, data: Data(bytes.utf8), caption: "cap-\(bytes)", capturedAt: Date(timeIntervalSince1970: 5))
    }

    /// 画像が空の写真(カタログでの姿)を作ります。
    ///
    /// 責務: ID だけの写真を作ります。
    static func emptyPhoto(_ id: UUID) -> MaintenancePhoto {
        MaintenancePhoto(id: id, data: Data(), caption: "cap-empty", capturedAt: Date(timeIntervalSince1970: 5))
    }
}
