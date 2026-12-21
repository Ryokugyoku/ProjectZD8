import Foundation
import ZD8Domain

/// CloudKit 等の遠隔整備カタログ取得結果と楽観ロック用変更タグです。
nonisolated struct MaintenanceRemoteCatalogSnapshot: Equatable, Sendable {
    /// 遠隔保存されている整備記録一覧（墓石を含む）です。
    let records: [MaintenanceRecord]
    /// 取得時点の遠隔レコード変更タグです。未作成時は `nil` です。
    let changeTag: String?

    /// 遠隔整備カタログ取得結果を生成します。
    ///
    /// 責務: 取得した整備記録一覧と楽観ロック用変更タグを1つの値へまとめます。
    /// - Parameters:
    ///   - records: 遠隔保存されている整備記録一覧。
    ///   - changeTag: 取得時点の変更タグ。未作成時は `nil`。
    init(records: [MaintenanceRecord], changeTag: String? = nil) {
        self.records = records
        self.changeTag = changeTag
    }
}

/// 遠隔整備ストアの同期競合や操作失敗を表します。
nonisolated enum MaintenanceRemoteStoreError: Error, Equatable, Sendable {
    /// 取得時点と異なる変更タグがサーバー上に存在し、楽観ロックで保存が拒否されました。
    case conflict
}

/// CloudKit などの端末間共有先へ整備カタログを読み書きする能力です。
@MainActor
protocol MaintenanceRemoteStore {
    /// 指定アカウントの同期対象整備カタログ（墓石含む）を取得します。
    ///
    /// 責務: 1件のアカウントスコープから遠隔整備集合と変更タグを返します。
    /// - Parameter accountIdentifier: Apple アカウントのアプリ固有識別子。
    /// - Returns: 遠隔整備カタログと楽観ロック用変更タグ。
    /// - Throws: 遠隔読込または復号に失敗した場合のエラー。
    func fetchCatalog(for accountIdentifier: String) async throws -> MaintenanceRemoteCatalogSnapshot

    /// 指定アカウントの同期対象整備カタログを楽観ロック付きで保存します。
    ///
    /// 責務: 取得時の変更タグが一致する場合のみ遠隔整備カタログを更新し、他端末更新と競合した場合は `MaintenanceRemoteStoreError.conflict` を送出します。
    /// - Parameters:
    ///   - records: 削除墓石を含み画像バイトを除いた整備記録集合。
    ///   - expectedChangeTag: 取得時の変更タグ。新規作成時は `nil`。
    ///   - accountIdentifier: Apple アカウントのアプリ固有識別子。
    /// - Throws: 競合・アカウント削除済み・遠隔保存失敗のエラー。
    func saveCatalog(
        _ records: [MaintenanceRecord],
        expectedChangeTag: String?,
        for accountIdentifier: String
    ) async throws
}
