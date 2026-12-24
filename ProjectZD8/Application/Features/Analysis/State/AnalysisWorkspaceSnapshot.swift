import Foundation
import ZD8Domain

/// 全 6 系統の物理解析結果・環境・整備・交通規制・対応 PID を束ねた不変スナップショットです。
nonisolated struct AnalysisWorkspaceSnapshot: Equatable, Sendable {
    /// 解析対象となった車両識別子です。
    let vehicleID: VehicleID
    /// フィルタ適用前の車両全セッション件数（墓石除外済み）です。
    let totalVehicleSessionCount: Int
    /// フィルタ条件に一致した対象セッション件数です。
    let filteredSessionCount: Int
    /// フィルタ一致かつローカル Raw 保持により解析へ参画したセッション件数です。
    let analyzedSessionCount: Int
    /// 算出時点で未ダウンロード（`.removed`）のセッション見積りです。
    let pendingDownloadEstimate: BatchRawDownloadEstimate
    /// 適用された共通フィルタ条件です。
    let appliedFilter: AnalysisWorkspaceFilter
    /// 解決されたオイル熱負荷しきい値プロファイルと解決元です。
    let oilThermalResolution: OilThermalPresetResolver.Resolution
    /// 第 1 層「全体解析ハブ（#12）」の統合結果です。
    let hubSummary: AnalysisHubSummaryResult
    /// 第 2 層「エンジン解析（#13）」の結果です。
    let engineCombustion: EngineCombustionAnalysisResult
    /// 第 2 層「熱マネジメント解析（#14）」の結果です。
    let thermalManagement: ThermalManagementAnalysisResult
    /// 第 2 層「駆動・ミッション解析（#15）」の結果です。
    let drivetrain: DrivetrainAnalysisResult
    /// 第 2 層「走行・ドライビング解析（#16）」の結果です。
    let drivingBehavior: DrivingBehaviorAnalysisResult
    /// 第 2 層「電装・ヘルス解析（#17）」の結果です。
    let electricalHealth: ElectricalHealthAnalysisResult
    /// フィルタ済み環境集計（WeatherKit 全 8 項目）です。
    let environmentAggregate: AnalysisEnvironmentAggregate
    /// フィルタ済み交通規制順守サマリーです。
    let roadRegulationSummary: AnalysisRoadRegulationSummary
    /// 対象車両の整備統合サマリー（次回目安・4 ドメイン記録）です。
    let maintenanceSummary: AnalysisMaintenanceSummary
    /// 対象車両の対応 PID 一覧です（Capability 駆動表示用）。
    let vehicleCapabilities: [VehiclePIDCapability]
    /// スナップショットを構築した時刻です。
    let computedAt: Date

    /// 車両が指定 Service/PID/送信ヘッダーを対応かつ収集有効として保持しているか判定します。
    ///
    /// 責務: Capability 駆動表示のために実測または対応確認済み PID の有無を返します。
    func supportsPID(service: UInt8, pid: UInt16, header: UInt16? = nil) -> Bool {
        let request = OBDPIDRequest(service: service, pid: pid, header: header)
        return vehicleCapabilities.contains { $0.id.request == request }
    }
}
