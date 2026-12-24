import Foundation
import ZD8Domain

/// 車両別対応 PID の手動再プローブで発生しうる型付き失敗理由です。
nonisolated enum VehiclePIDReprobeError: Error, Equatable, Sendable {
    /// 走行記録（継続取得）が進行中のため再プローブを実行できません。
    case recordingActive
    /// 接続中の OBD アダプターまたは終端へ接続されていません。
    case notConnected
    /// 再プローブに使用できる OBD アダプター設定が利用できません。
    case adapterUnavailable
    /// 通信異常または保存失敗により再プローブを完了できませんでした。
    case failed(String)

    /// PID 設定シート内のインラインバナー表示に使用するローカライズキーです。
    ///
    /// 責務: 型付き再プローブ失敗を `Localizable.xcstrings` 準拠の安定キーへ変換し、Home タブのエラー状態とは分離します。
    var failureKey: String {
        switch self {
        case .recordingActive:
            "garage.pid_settings.reprobe.recording_active"
        case .notConnected:
            "garage.pid_settings.reprobe.not_connected"
        case .adapterUnavailable:
            "garage.pid_settings.reprobe.adapter_unavailable"
        case .failed:
            "garage.pid_settings.reprobe.failed"
        }
    }
}

/// `VehicleManagement` から `DeviceConnection` や `LiveTelemetry` の具象型へ依存せず手動 PID 再プローブを実行するポートです。
protocol VehiclePIDReprobePort: Sendable {
    /// 指定車両に対して対応 PID（標準 PID および車両属性に適合する車種専用 DID）を再探索します。
    ///
    /// 責務: プライマリーアダプター等の接続終端解決と非破壊マージを狭いポート境界の裏側で完結させます。
    /// - Parameter vehicle: 再プローブ対象の車両プロフィール。
    /// - Returns: 再プローブおよび保存後に確定した対応 PID 能力一覧。
    /// - Throws: 記録中・未接続・アダプター不在・通信失敗時は `VehiclePIDReprobeError`、取消時は `CancellationError`。
    func reprobe(for vehicle: VehicleProfile) async throws -> [VehiclePIDCapability]
}
