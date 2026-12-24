import Foundation
import ZD8Domain

/// `VehicleManagement` から `DeviceConnection` や `LiveTelemetry` の具象型へ依存せず手動 PID 再プローブを実行する Composition アダプターです。
struct VehiclePIDReprobeAdapter: VehiclePIDReprobePort {
    /// 車両別の対応 PID 再探索を実行するユースケースです。
    private let loadVehicleCapabilities: LoadVehiclePIDCapabilitiesUseCase
    /// プライマリーアダプター設定・接続中終端・デモ終端のいずれかを解決する狭いクロージャです。
    private let resolveEndpoint: @Sendable () async -> OBDConnectionEndpoint?
    /// 現在継続取得または接続が進行中かどうかを判定するガードクロージャです。
    private let isConnectionActive: @Sendable () async -> Bool
    /// 再プローブ終了時に通信セッション資源を解放するクロージャです。
    private let endSession: @Sendable () async -> Void

    /// 再プローブに必要なユースケース・終端解決・ガード・セッション終了境界を固定します。
    ///
    /// 責務: 狭いポート境界の裏側で接続終端解決・記録中ガード・再プローブ実行・資源解放を束ねます。
    /// - Parameters:
    ///   - loadVehicleCapabilities: 標準 PID 補完と車種専用 DID 再探索を担うユースケース。
    ///   - resolveEndpoint: 再プローブに使用する OBD 接続終端を解決するクロージャ。
    ///   - isConnectionActive: 記録中・接続中に再プローブを抑止するための判定クロージャ。
    ///   - endSession: 完了・失敗・取消の後に通信セッションを閉じる後処理クロージャ。
    init(
        loadVehicleCapabilities: LoadVehiclePIDCapabilitiesUseCase,
        resolveEndpoint: @escaping @Sendable () async -> OBDConnectionEndpoint?,
        isConnectionActive: @escaping @Sendable () async -> Bool = { false },
        endSession: @escaping @Sendable () async -> Void = {}
    ) {
        self.loadVehicleCapabilities = loadVehicleCapabilities
        self.resolveEndpoint = resolveEndpoint
        self.isConnectionActive = isConnectionActive
        self.endSession = endSession
    }

    /// 指定車両に対して対応 PID（標準 PID および車両属性に適合する車種専用 DID）を再探索します。
    ///
    /// 責務: 接続中ガードと終端解決を行った上で再探索を実行し、完了・失敗・取消を問わず通信セッションを終了します。
    /// - Parameter vehicle: 再プローブ対象の車両プロフィール。
    /// - Returns: 再プローブおよび非破壊マージ保存後に確定した対応 PID 能力一覧。
    /// - Throws: 記録中・未接続・アダプター不在・通信失敗時は `VehiclePIDReprobeError`、取消時は `CancellationError`。
    func reprobe(for vehicle: VehicleProfile) async throws -> [VehiclePIDCapability] {
        if await isConnectionActive() {
            throw VehiclePIDReprobeError.recordingActive
        }
        guard let endpoint = await resolveEndpoint() else {
            throw VehiclePIDReprobeError.notConnected
        }
        let modelCode = VehicleConnectionMatchingPolicy().vehicleModelCode(vehicle: vehicle)
        let vinPrefix = vehicle.vin.isEmpty ? nil : vehicle.vin
        do {
            let capabilities = try await loadVehicleCapabilities.reprobe(
                vehicleID: vehicle.id,
                vehicleModelCode: modelCode,
                modelYear: vehicle.modelYear,
                vinPrefix: vinPrefix,
                endpoint: endpoint
            )
            await endSession()
            return capabilities
        } catch {
            await endSession()
            throw Self.mappedError(error)
        }
    }

    /// 内部通信・永続化エラーを `VehiclePIDReprobeError` または `CancellationError` へ正規化します。
    ///
    /// 責務: キャンセルを無加工で伝播しつつ、未接続・利用不可・通信失敗をシート表示用の型付きエラーへ変換します。
    /// - Parameter error: 下位ユースケースまたは通信境界から送出されたエラー。
    /// - Returns: そのまま伝播する `CancellationError` または変換済み `VehiclePIDReprobeError`。
    private static func mappedError(_ error: any Error) -> any Error {
        if error is CancellationError || error is VehiclePIDReprobeError {
            return error
        }
        switch error {
        case OBDPIDTelemetryError.connectionLost,
             VehicleIdentificationError.connectionFailed,
             VehicleIdentificationError.responseTimedOut:
            return VehiclePIDReprobeError.notConnected
        case OBDPIDTelemetryError.unavailable,
             VehicleIdentificationError.unavailable,
             VehicleIdentificationError.transportUnsupported:
            return VehiclePIDReprobeError.adapterUnavailable
        default:
            return VehiclePIDReprobeError.failed(error.localizedDescription)
        }
    }
}
