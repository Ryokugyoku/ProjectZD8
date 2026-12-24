import Foundation
import ZD8Domain

/// 車両識別の結果を、接続セッションの開始・車両の関連付けとPID継続取得の開始へつなぐ配線です。
///
/// iOSとmacOSで同じ配線を共有し、各OSの組み立てにコピーしません。
@MainActor
enum VehicleConnectionStartWiring {
    /// 記録開始要求に従い、接続セッションとPID継続取得を一貫した手順で開始します。
    ///
    /// 責務: `StartVehicleRecordingSessionUseCase` でセッション作成・車両確定・観測VIN記録を実行し、
    /// `requirement` を満たす場合に型式コード付きの取得要求を `LiveTelemetryModel` へ送ります。
    /// - Parameters:
    ///   - request: 確定済みの記録開始要求。
    ///   - requirement: セッション作成失敗時に取得を開始するかどうかの方針。
    ///   - lifecycle: 接続セッションのライフサイクル。
    ///   - liveTelemetry: PID継続取得のモデル。
    /// - Returns: 取得を開始したなら `true`、`.required` 要件でセッション開始に失敗したなら `false`。
    @discardableResult
    static func start(
        _ request: VehicleRecordingStartRequest,
        requirement: VehicleRecordingSessionRequirement = .optional,
        lifecycle: ConnectionSessionLifecycleModel,
        liveTelemetry: LiveTelemetryModel
    ) -> Bool {
        let hasSession = StartVehicleRecordingSessionUseCase(lifecycle: lifecycle).execute(request)
        guard hasSession || requirement == .optional else { return false }
        let vehicle: LiveTelemetryVehicleContext = request.vehicle.map {
            .registered($0.id, vehicleModelCode: request.vehicleModelCode, modelYear: $0.modelYear)
        } ?? .unregistered
        liveTelemetry.send(
            .startRequested(request.endpoint, vehicle, adapterProbeEvidence: request.adapterProbeEvidence)
        )
        return true
    }

    /// 登録済み車両で接続を始めます。
    ///
    /// 責務: 共通照合ポリシーで型式コードを判定し、セッション開始・車両確定・取得開始を順に実行します。
    /// - Parameters:
    ///   - vehicle: 識別で照合できた登録済み車両。
    ///   - endpoint: 接続するOBD終端。
    ///   - identification: 識別したVINまたはOBD識別子。
    ///   - requirement: セッション作成失敗時に取得を開始するかどうかの方針。既定は `.optional`。
    ///   - lifecycle: 接続セッションのライフサイクル。
    ///   - liveTelemetry: PID継続取得のモデル。
    /// - Returns: 取得を開始したなら `true`。
    @discardableResult
    static func startRegistered(
        _ vehicle: VehicleProfile,
        endpoint: OBDConnectionEndpoint,
        identification: VehicleIdentificationSnapshot,
        requirement: VehicleRecordingSessionRequirement = .optional,
        lifecycle: ConnectionSessionLifecycleModel,
        liveTelemetry: LiveTelemetryModel
    ) -> Bool {
        let request = VehicleRecordingStartRequest.manualConnection(
            vehicle: vehicle,
            endpoint: endpoint,
            identification: identification
        )
        return start(request, requirement: requirement, lifecycle: lifecycle, liveTelemetry: liveTelemetry)
    }

    /// 未登録車両で接続を始めます。
    ///
    /// 責務: セッション開始・未登録確定・観測VIN記録と、標準PIDだけの取得開始を順に実行します。
    /// - Parameters:
    ///   - endpoint: 接続するOBD終端。
    ///   - identification: 接続時に読み取ったOBD識別観測。省略時は観測VINなしとして扱います。
    ///   - requirement: セッション作成失敗時に取得を開始するかどうかの方針。既定は `.optional`。
    ///   - lifecycle: 接続セッションのライフサイクル。
    ///   - liveTelemetry: PID継続取得のモデル。
    /// - Returns: 取得を開始したなら `true`。
    @discardableResult
    static func startUnregistered(
        endpoint: OBDConnectionEndpoint,
        identification: VehicleIdentificationSnapshot? = nil,
        requirement: VehicleRecordingSessionRequirement = .optional,
        lifecycle: ConnectionSessionLifecycleModel,
        liveTelemetry: LiveTelemetryModel
    ) -> Bool {
        let snapshot = identification ?? VehicleIdentificationSnapshot(vin: nil, fields: [], observedAt: Date())
        let request = VehicleRecordingStartRequest.manualUnregisteredConnection(
            endpoint: endpoint,
            identification: snapshot
        )
        return start(request, requirement: requirement, lifecycle: lifecycle, liveTelemetry: liveTelemetry)
    }

    /// 未登録接続の途中で新規登録された車両を、現在セッションとテレメトリへ反映します。
    ///
    /// 責務: セッション正本へ車両を紐付け、テレメトリが未登録状態で接続中なら `.vehicleUpdated` で同期します。
    /// - Parameters:
    ///   - vehicle: 接続中に登録された車両。
    ///   - lifecycle: 接続セッションのライフサイクル。
    ///   - liveTelemetry: PID継続取得のモデル。
    static func applyUnregisteredConnectionVehicleRegistration(
        _ vehicle: VehicleProfile,
        lifecycle: ConnectionSessionLifecycleModel,
        liveTelemetry: LiveTelemetryModel
    ) {
        lifecycle.send(.unregisteredVehicleRegistered(vehicle))
        if liveTelemetry.state.vehicle == .unregistered {
            liveTelemetry.send(.vehicleUpdated(registeredTelemetryContext(for: vehicle)))
        }
    }

    /// 新規登録された車両を観測VIN一致の現在セッション・テレメトリ・保存済みセッションへ反映します。
    ///
    /// 責務: 現在セッションの観測VINに一致すれば現在セッションとテレメトリへ車両を紐付け、保存済みセッションも一括紐付けします。
    /// - Parameters:
    ///   - vehicle: 新規登録された車両。
    ///   - accountIdentifier: サインイン中のアカウント識別子。
    ///   - lifecycle: 接続セッションのライフサイクル。
    ///   - liveTelemetry: PID継続取得のモデル。
    ///   - assignSessions: 保存済み観測VINセッションの紐付けユースケース。
    /// - Throws: 保存済みセッションの紐付け失敗。
    static func applyObservedVINVehicleRegistration(
        _ vehicle: VehicleProfile,
        accountIdentifier: String,
        lifecycle: ConnectionSessionLifecycleModel,
        liveTelemetry: LiveTelemetryModel,
        assignSessions: AssignVehicleToObservedVINConnectionSessionsUseCase
    ) throws {
        lifecycle.send(.observedVINVehicleRegistered(vehicle))
        if lifecycle.activeSession?.vehicle?.id == vehicle.id {
            liveTelemetry.send(.vehicleUpdated(registeredTelemetryContext(for: vehicle)))
        }
        _ = try assignSessions.execute(vehicle: vehicle, accountIdentifier: accountIdentifier)
    }

    /// 登録済み車両の編集保存結果を現在接続中セッション・テレメトリへ反映します。
    ///
    /// 責務: 現在接続中の車両名が更新された場合はセッション車両表示を更新し、テレメトリ対象車両なら `.vehicleUpdated` で同期します。
    /// - Parameters:
    ///   - vehicle: 更新保存された車両プロフィール。
    ///   - lifecycle: 接続セッションのライフサイクル。
    ///   - liveTelemetry: PID継続取得のモデル。
    static func applyRegisteredVehicleUpdate(
        _ vehicle: VehicleProfile,
        lifecycle: ConnectionSessionLifecycleModel,
        liveTelemetry: LiveTelemetryModel
    ) {
        if lifecycle.activeSession?.vehicle?.id == vehicle.id {
            lifecycle.send(.vehicleResolved(vehicle))
        }
        if case let .registered(vehicleID, _, _) = liveTelemetry.state.vehicle, vehicleID == vehicle.id {
            liveTelemetry.send(.vehicleUpdated(registeredTelemetryContext(for: vehicle)))
        }
    }

    /// テレメトリの車両更新再起動前に、旧セッションを確定終了して新車両付きの新セッションへ切り替えます。
    ///
    /// 責務: `acquisition_manifest_update_guard` の不変制約を満たすため、旧セッションを `.superseded` で閉じた後に
    /// 新 `sessionID` と車両紐付け済みの新セッションを開始します。
    /// - Parameters:
    ///   - vehicleContext: 更新後のテレメトリ車両コンテキスト。
    ///   - endedAt: 旧取得ループの終了時刻。
    ///   - lifecycle: 接続セッションのライフサイクル。
    ///   - vehicleManagement: 最新車両プロフィールを取得する車両管理モデル参照。
    static func handleSessionRestartForVehicleUpdate(
        _ vehicleContext: LiveTelemetryVehicleContext,
        endedAt: Date?,
        lifecycle: ConnectionSessionLifecycleModel,
        vehicleManagement: () -> VehicleManagementModel?
    ) {
        guard case let .registered(vehicleID, _, _) = vehicleContext,
              lifecycle.activeSession != nil,
              let profile = vehicleManagement()?.state.vehicles.first(where: { $0.id == vehicleID }) else {
            return
        }
        if lifecycle.activeSession?.vehicle == nil {
            lifecycle.send(.unregisteredVehicleRegistered(profile))
        }
        lifecycle.send(.endRequested(.superseded, endedAt: endedAt))
        lifecycle.send(.startRequested)
        lifecycle.send(.vehicleResolved(profile))
    }

    /// 登録済み車両からテレメトリ表示・取得用の車両コンテキストを生成します。
    ///
    /// 責務: 共通照合ポリシーで型式コードを解決し、`LiveTelemetryVehicleContext.registered` を返します。
    /// - Parameter vehicle: 登録済み車両プロフィール。
    /// - Returns: 車両IDと型式コードを持つテレメトリ車両コンテキスト。
    static func registeredTelemetryContext(for vehicle: VehicleProfile) -> LiveTelemetryVehicleContext {
        .registered(
            vehicle.id,
            vehicleModelCode: VehicleConnectionMatchingPolicy().vehicleModelCode(vehicle: vehicle),
            modelYear: vehicle.modelYear
        )
    }
}
