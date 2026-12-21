import Foundation
import ZD8Domain

/// CloudKit概要とローカル接続セッションの互換性検証および項目マージを行います。
///
/// 純粋な競合解決ロジックは Domain の `ConnectionSessionMetadataReconciliationPolicy` へ委譲します。
nonisolated enum GRDBConnectionSessionMetadataReconciler {
    /// 2件のセッションが同じ保存済み運転を表現できるかを確認します。
    ///
    /// 責務: Domain ポリシーへ委譲し、セッション識別情報と不変メタデータが互換かを判定します。
    /// - Parameters:
    ///   - existing: 現在端末に保存済みのセッション。
    ///   - transferred: CloudKitから復元したセッション。
    /// - Returns: 必須情報が一致し、任意情報に矛盾がない場合は `true`。
    static func areCompatibleArchivedMetadata(
        _ existing: ConnectionSession,
        _ transferred: ConnectionSession
    ) -> Bool {
        ConnectionSessionMetadataReconciliationPolicy.areCompatibleArchivedMetadata(existing, transferred)
    }

    /// 既存セッションと転送セッションのメタデータを競合解決ルールに従って統合します。
    ///
    /// 責務: Domain ポリシーへ委譲し、車両紐付け・停止確認・取得メタデータを統合したセッションを返します。
    /// - Parameters:
    ///   - existing: 端末固有の保管状態と現在車両を保持する既存セッション。
    ///   - transferred: CloudKit概要から復元したセッション。
    /// - Returns: 統合後の接続セッション。
    static func reconcile(
        existing: ConnectionSession,
        transferred: ConnectionSession
    ) -> ConnectionSession {
        ConnectionSessionMetadataReconciliationPolicy.reconcile(existing: existing, transferred: transferred)
    }

    /// 既存と転送の接続車両・更新日時を決定的に競合解決します。
    ///
    /// 責務: Domain ポリシーへ委譲し、車両情報と車両更新日時の勝者を決定します。
    /// - Parameters:
    ///   - existing: ローカルに保存済みの接続セッション。
    ///   - transferred: CloudKitから取得した接続セッション。
    /// - Returns: 採用する車両情報と車両更新日時の組。
    static func reconcileVehicle(
        existing: ConnectionSession,
        transferred: ConnectionSession
    ) -> (vehicle: ConnectionSessionVehicle?, vehicleUpdatedAt: Date?) {
        ConnectionSessionMetadataReconciliationPolicy.reconcileVehicle(existing: existing, transferred: transferred)
    }

    /// 2件の日時がCloudKit転送Codecのミリ秒精度で一致するかを返します。
    ///
    /// 責務: Domain ポリシーへ委譲し、ローカル日時と転送日時をミリ秒単位で比較します。
    /// - Parameters:
    ///   - lhs: 比較対象の日時。
    ///   - rhs: 比較対象の日時。
    /// - Returns: ミリ秒丸めの浮動小数点誤差を含めて差が1ミリ秒以内の場合は `true`。
    static func datesMatchTransferPrecision(_ lhs: Date, _ rhs: Date) -> Bool {
        ConnectionSessionMetadataReconciliationPolicy.datesMatchTransferPrecision(lhs, rhs)
    }

    /// 2件の任意日時が欠落状態を含めてCloudKit転送精度で一致するかを返します。
    ///
    /// 責務: Domain ポリシーへ委譲し、任意の2日時をミリ秒単位の同一状態判定へ変換します。
    /// - Parameters:
    ///   - lhs: 比較対象の任意日時。
    ///   - rhs: 比較対象の任意日時。
    /// - Returns: 両方欠落するか、両方の日時差がミリ秒精度の許容範囲内の場合は `true`。
    static func optionalDatesMatchTransferPrecision(_ lhs: Date?, _ rhs: Date?) -> Bool {
        ConnectionSessionMetadataReconciliationPolicy.optionalDatesMatchTransferPrecision(lhs, rhs)
    }
}
