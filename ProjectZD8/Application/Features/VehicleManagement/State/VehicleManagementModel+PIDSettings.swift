import Foundation
import ZD8Domain

/// `VehicleManagementModel` の PID 収集設定・同義指標切替・手動再プローブ排他制御を担当します。
extension VehicleManagementModel {
    /// PID 設定画面に関する操作を振り分け、必要に応じて手動再プローブの開始・キャンセルを行います。
    ///
    /// 責務: 状態反映は `VehiclePIDSettingsFlow` へ委譲し、非同期再プローブとシート閉鎖時のキャンセル調停をここで制御します。
    /// - Parameter action: Platform または App から通知された操作。
    func handlePIDSettingsAction(_ action: VehicleManagementAction) {
        switch action {
        case let .experimentalCollectionUpdated(vehicleID, isEnabled, completion):
            handleExperimentalCollectionUpdated(
                vehicleID: vehicleID,
                isEnabled: isEnabled,
                completion: completion
            )
        case let .reprobeVehiclePIDs(vehicleID, isConnectionActive):
            startPIDReprobe(vehicleID: vehicleID, isConnectionActive: isConnectionActive)
        case .cancelVehiclePIDReprobe:
            cancelPIDReprobe(clearMessages: false)
        case .pidSettingsClosed:
            cancelPIDReprobe(clearMessages: true)
            pidSettings.apply(.pidSettingsClosed, to: &state)
        case .pidSettingsRequested:
            cancelPIDReprobe(clearMessages: true)
            pidSettings.apply(action, to: &state)
        default:
            pidSettings.apply(action, to: &state)
        }
    }

    /// PID 設定画面からの実験的 PID 収集設定パッチ保存を起動します。
    ///
    /// 責務: 編集ドラフトや接続中セッションを再起動せず、`collectsExperimentalPIDs` のみを共通パッチ経路で直列保存します。
    /// - Parameters:
    ///   - vehicleID: 更新対象の車両識別子。
    ///   - isEnabled: 実験的 PID 収集を有効にする場合は `true`。
    ///   - completion: 保存結果（成功プロフィールまたは失敗エラー）を受け取る任意コールバック。
    private func handleExperimentalCollectionUpdated(
        vehicleID: VehicleID,
        isEnabled: Bool,
        completion: (@MainActor (Result<VehicleProfile, any Error>) -> Void)?
    ) {
        enqueueVehicleProfilePatch(vehicleID: vehicleID, completion: completion) { target in
            target.collectsExperimentalPIDs = isEnabled
        }
    }

    /// 進行中の手動 PID 再プローブへキャンセル要求を出し、世代番号と UI 状態を即時更新します。
    ///
    /// 責務: 通信停止およびセッション終了のドレイン完了までアダプター占有解放を遅延させるため、ここでは同期解放を行いません。
    /// - Parameter clearMessages: シート閉鎖や再読込時にエラー・完了通知キーを消去する場合は `true`。
    func cancelPIDReprobe(clearMessages: Bool) {
        reprobeTask?.cancel()
        reprobeGeneration &+= 1
        state.isReprobingPIDs = false
        if clearMessages {
            state.pidReprobeErrorKey = nil
            state.pidReprobeNoticeKey = nil
        }
    }

    /// 指定車両に対して非記録中限定の手動 PID 再プローブを開始します。
    ///
    /// 責務: 記録中ガード・他識別との排他・先行タスクドレイン・世代管理のもとで再プローブタスクを起動します。
    /// - Parameters:
    ///   - vehicleID: 再プローブ対象の車両識別子。
    ///   - isConnectionActive: 現在継続取得セッションまたは接続が進行中かどうか。
    private func startPIDReprobe(vehicleID: VehicleID, isConnectionActive: Bool) {
        guard canStartPIDReprobe(vehicleID: vehicleID, isConnectionActive: isConnectionActive) else { return }
        guard let expectedAccount = accountIdentifier,
              let vehicle = state.vehicles.first(where: { $0.id == vehicleID }),
              let pidReprobePort else {
            return
        }

        let previousTask = reprobeTask
        previousTask?.cancel()
        let hadActiveDiscovery = isPIDDiscoveryActive() || isPIDDiscoveryOccupancyOwner
        reprobeGeneration &+= 1
        activeReprobeTaskToken &+= 1
        let expectedReprobeGeneration = reprobeGeneration
        let expectedTaskToken = activeReprobeTaskToken
        let expectedAccountGeneration = accountGeneration
        if isConnectionIdentificationActive {
            adapterOccupancyOwner = .pidReprobe(expectedReprobeGeneration)
        }
        state.isReprobingPIDs = true
        state.pidReprobeErrorKey = nil
        state.pidReprobeNoticeKey = nil

        reprobeTask = Task { [weak self] in
            _ = await previousTask?.value
            await self?.drainPIDDiscoveryIfNeeded(hadActiveDiscovery: hadActiveDiscovery)
            await self?.executePIDReprobe(
                vehicle: vehicle,
                port: pidReprobePort,
                expectedAccount: expectedAccount,
                expectedAccountGeneration: expectedAccountGeneration,
                expectedReprobeGeneration: expectedReprobeGeneration,
                expectedTaskToken: expectedTaskToken
            )
        }
    }

    /// 手動 PID 再プローブを開始できる前提条件を検査し、不可時はインラインエラーを設定します。
    ///
    /// 責務: 記録中・二重実行・識別中・ポート不在の各ガードを単一関数へ集約します。
    private func canStartPIDReprobe(vehicleID: VehicleID, isConnectionActive: Bool) -> Bool {
        if isConnectionActive {
            state.pidReprobeErrorKey = VehiclePIDReprobeError.recordingActive.failureKey
            state.pidReprobeNoticeKey = nil
            return false
        }
        guard !state.isReprobingPIDs else { return false }
        if isIdentificationConflictActive {
            state.pidReprobeErrorKey = VehiclePIDReprobeError.notConnected.failureKey
            state.pidReprobeNoticeKey = nil
            return false
        }
        guard pidReprobePort != nil else {
            state.pidReprobeErrorKey = VehiclePIDReprobeError.adapterUnavailable.failureKey
            state.pidReprobeNoticeKey = nil
            return false
        }
        return accountIdentifier != nil && state.vehicles.contains(where: { $0.id == vehicleID })
    }

    /// 車両識別処理または識別占有が進行中であり、手動再プローブと競合するかどうかです。
    private var isIdentificationConflictActive: Bool {
        if identificationTask != nil || state.phase == .identifying || state.phase == .confirmingIdentification {
            return true
        }
        switch adapterOccupancyOwner {
        case .identification:
            return true
        case .pidDiscovery:
            // ライブ PID 探索は再プローブ開始時に停止・ドレインして占有を引き継ぐため、開始ブロック対象にしません。
            return false
        case .pidReprobe, nil:
            return isConnectionIdentificationActive && reprobeTask == nil
        }
    }

    /// 占有通知・世代検証・エラー変換を伴い、手動再プローブを非同期実行します。
    ///
    /// 責務: `defer` で通信停止・`endSession()` 完了後の占有解放（引き継ぎ無し時のみ1回）を保証し、最新結果のみを状態反映します。
    private func executePIDReprobe(
        vehicle: VehicleProfile,
        port: any VehiclePIDReprobePort,
        expectedAccount: String,
        expectedAccountGeneration: UInt,
        expectedReprobeGeneration: UInt64,
        expectedTaskToken: UInt64
    ) async {
        defer {
            finishPIDReprobe(
                expectedAccount: expectedAccount,
                expectedAccountGeneration: expectedAccountGeneration,
                expectedReprobeGeneration: expectedReprobeGeneration,
                expectedTaskToken: expectedTaskToken
            )
        }
        guard isCurrentPIDReprobeSession(
            expectedAccount: expectedAccount,
            expectedAccountGeneration: expectedAccountGeneration,
            expectedReprobeGeneration: expectedReprobeGeneration,
            vehicleID: vehicle.id
        ) else {
            return
        }

        beginAdapterOccupancy(for: .pidReprobe(expectedReprobeGeneration))

        do {
            let capabilities = try await port.reprobe(for: vehicle)
            applyReprobeSuccess(
                capabilities,
                vehicleID: vehicle.id,
                expectedAccount: expectedAccount,
                expectedAccountGeneration: expectedAccountGeneration,
                expectedReprobeGeneration: expectedReprobeGeneration
            )
        } catch {
            applyReprobeFailure(
                error,
                vehicleID: vehicle.id,
                expectedAccount: expectedAccount,
                expectedAccountGeneration: expectedAccountGeneration,
                expectedReprobeGeneration: expectedReprobeGeneration
            )
        }
    }

    /// 再プローブ終了時にタスク参照・進行状態・アダプター占有を整合させて解放します。
    ///
    /// 責務: 他のアクティブタスクへ占有が引き継がれていない場合のみ `setConnectionIdentificationActive(false)` を 1 回だけ解放します。
    private func finishPIDReprobe(
        expectedAccount: String,
        expectedAccountGeneration: UInt,
        expectedReprobeGeneration: UInt64,
        expectedTaskToken: UInt64
    ) {
        if activeReprobeTaskToken == expectedTaskToken {
            reprobeTask = nil
        }
        guard accountGeneration == expectedAccountGeneration,
              accountIdentifier == expectedAccount else {
            return
        }
        if reprobeGeneration == expectedReprobeGeneration {
            state.isReprobingPIDs = false
        }
        releaseAdapterOccupancyIfUnused(owner: .pidReprobe(expectedReprobeGeneration))
    }

    /// 再プローブ成功結果を現在世代かつ設定シートが開いている場合のみ状態へ反映します。
    ///
    /// 責務: 古い世代の結果を破棄し、最新一覧と完了通知キーを設定シート内のみへ反映します。
    private func applyReprobeSuccess(
        _ capabilities: [VehiclePIDCapability],
        vehicleID: VehicleID,
        expectedAccount: String,
        expectedAccountGeneration: UInt,
        expectedReprobeGeneration: UInt64
    ) {
        guard isCurrentPIDReprobeSession(
            expectedAccount: expectedAccount,
            expectedAccountGeneration: expectedAccountGeneration,
            expectedReprobeGeneration: expectedReprobeGeneration,
            vehicleID: vehicleID
        ) else {
            return
        }
        pidSettings.applyReprobedCapabilities(capabilities, vehicleID: vehicleID, into: &state)
        if let codes = pidSettings.specialModelCodes(for: state.vehicles) {
            state.specialPIDModelCodeByVehicleID = codes
        }
        state.pidReprobeErrorKey = nil
        state.pidReprobeNoticeKey = "garage.pid_settings.reprobe.completed"
    }

    /// 再プローブ失敗をシート内インラインエラーへ変換します（キャンセル時は無通知終了）。
    ///
    /// 責務: `CancellationError` を無害終了しつつ、型付き失敗を `pidReprobeErrorKey` のみへ記録します。
    private func applyReprobeFailure(
        _ error: any Error,
        vehicleID: VehicleID,
        expectedAccount: String,
        expectedAccountGeneration: UInt,
        expectedReprobeGeneration: UInt64
    ) {
        if error is CancellationError { return }
        guard isCurrentPIDReprobeSession(
            expectedAccount: expectedAccount,
            expectedAccountGeneration: expectedAccountGeneration,
            expectedReprobeGeneration: expectedReprobeGeneration,
            vehicleID: vehicleID
        ) else {
            return
        }
        let failureKey = (error as? VehiclePIDReprobeError)?.failureKey
            ?? VehiclePIDReprobeError.failed(error.localizedDescription).failureKey
        state.pidReprobeErrorKey = failureKey
        state.pidReprobeNoticeKey = nil
    }

    /// アカウント世代・再プローブ世代・対象設定シートが開始時点のまま有効であるかを判定します。
    ///
    /// 責務: アカウント切替・ログアウト・キャンセル・別シート遷移後の古い再プローブ結果適用を防ぎます。
    private func isCurrentPIDReprobeSession(
        expectedAccount: String,
        expectedAccountGeneration: UInt,
        expectedReprobeGeneration: UInt64,
        vehicleID: VehicleID
    ) -> Bool {
        isCurrentAccount(expectedAccount, generation: expectedAccountGeneration)
            && reprobeGeneration == expectedReprobeGeneration
            && state.pidSettingsVehicleID == vehicleID
    }
}
