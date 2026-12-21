import Foundation
import ZD8Domain

/// 車両コンディション・性能総括画面の操作を状態遷移モデルへ通知します。
nonisolated enum VehicleConditionSummaryAction: Equatable, Sendable {
    /// 認証済みアカウントへ総括対象スコープを切り替えます。
    case accountIdentifierChanged(String?)
    /// 指定した車両のコンディション・性能総括の読み込みを要求します。
    case vehicleSelected(VehicleID)
    /// 比較および総括に適用する走行環境フィルタを切り替えます。
    case environmentFilterChanged(EnvironmentConditionFilter)
    /// 最新のセッション・整備・環境データに基づく再読み込みを要求します。
    case refreshRequested
    /// 車両・セッション・整備等の変更通知を受けてキャッシュを無効化し、必要時に再読み込みします。
    case dataChanged(VehicleID?)
    /// オンデバイス AI 車両総括サマリーの生成または再試行を要求します。
    case narrativeRequested
    /// 車両コンディション・性能総括画面を閉じて実行中処理とキャッシュを破棄します。
    case dismissed
}
