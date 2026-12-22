import Foundation
import ZD8Domain

/// 第 1 層ハブ・第 2 層 5 詳細画面を統括する解析ワークスペースへの型付き操作です。
enum AnalysisWorkspaceAction {
    /// サインイン済みアカウント識別子の変化を通知します（サインアウト時は `nil`）。
    case accountIdentifierChanged(String?)
    /// 解析対象として選択する登録車両を変更します。
    case vehicleSelected(VehicleID?)
    /// 車両一覧の変更（追加・編集・削除）を同期通知します。
    case vehiclesChanged([VehicleProfile])
    /// 現在選択中車両の全解析データを再読込します。
    case refreshRequested
    /// 外部機能（履歴・整備・走行環境・交通規制）でのデータ変更を通知します。
    case dataChanged(VehicleID?)
    /// 共通の集計期間フィルタを変更します。
    case periodFilterChanged(AnalysisPeriodFilter)
    /// 共通の WeatherKit 天候フィルタを変更します。
    case weatherFilterChanged(AnalysisWeatherFilter)
    /// LTFT 湿り空気密度による気象補正の有効・無効を切り替えます。
    case weatherCorrectionToggled(Bool)
    /// 未ダウンロードセッションの一括ダウンロード開始前の見積りと確認アラート表示を要求します。
    case batchDownloadRequested
    /// 一括ダウンロード確認アラートをキャンセルして閉じます。
    case batchDownloadConfirmationDismissed
    /// 一括ダウンロード確認アラートを承認し、順次ダウンロードを開始します。
    case batchDownloadConfirmed
    /// 実行中の一括ダウンロードを中断します。
    case batchDownloadCancelled
    /// 一括ダウンロードエラーバナーを閉じます。
    case batchDownloadErrorDismissed
    /// 熱マネジメント設定のオイル熱負荷しきい値を更新保存します（`nil` で自動プリセットへ復帰）。
    case oilThermalProfileUpdated(OilThermalThresholdProfile?)
    /// 駆動・ミッション設定のトランスミッション種別・ギア比を更新保存します（`nil` で自動推定へ復帰）。
    case transmissionProfileUpdated(TransmissionAnalysisProfile?)
    /// 解析設定保存エラーバナーを閉じます。
    case preferencesErrorDismissed
}
