import Foundation
import ZD8Domain

/// `AnalysisWorkspaceModel` のメモリ再計算と解析専用設定（オイルしきい値・ギア比）パッチ保存を担当します。
extension AnalysisWorkspaceModel {
    /// フィルタ変更および設定変更アクションを処理します。
    ///
    /// 責務: `send(_:)` の分岐複雑度を抑えつつ、フィルタ変更と設定保存アクションを振り分けます。
    func handleFilterOrPreferencesAction(_ action: AnalysisWorkspaceAction) {
        switch action {
        case let .periodFilterChanged(period):
            updateFilter { $0.period = period }
        case let .weatherFilterChanged(weather):
            updateFilter { $0.weather = weather }
        case let .weatherCorrectionToggled(enabled):
            updateFilter { $0.isWeatherCorrectionEnabled = enabled }
        case let .oilThermalProfileUpdated(oilProfile):
            saveOilThermalProfile(oilProfile)
        case let .transmissionProfileUpdated(transmissionProfile):
            saveTransmissionProfile(transmissionProfile)
        case .preferencesErrorDismissed:
            state.preferencesFailureKey = nil
        default:
            break
        }
    }

    /// 共通フィルタ・補正条件を更新し、キャッシュがあれば DB なしで即座に再集計します。
    ///
    /// 責務: 期間・天候・気象補正切替時に不要な DB 再読込を行わずメモリキャッシュから 6 系統を再計算します。
    private func updateFilter(_ mutate: (inout AnalysisWorkspaceFilter) -> Void) {
        var nextFilter = state.filter
        mutate(&nextFilter)
        guard nextFilter != state.filter else { return }
        state.filter = nextFilter
        guard accountIdentifier != nil,
              state.phase == .loaded,
              let vehicle = state.vehicleProfile else {
            return
        }
        recomputeFromMemoryCache(for: vehicle)
    }

    /// 読み込み済みのメモリキャッシュから DB アクセスなしでスナップショットを再計算します。
    ///
    /// 責務: フィルタ切替・設定保存完了後の即時再解析をバックグラウンドスレッドで実行します。
    func recomputeFromMemoryCache(for vehicle: VehicleProfile) {
        let vehicleID = vehicle.id
        guard let cachedSessions = cachedSessionsByVehicle[vehicleID],
              let maintenance = cachedMaintenanceByVehicle[vehicleID],
              let roadRegulation = cachedRoadRegulationByVehicle[vehicleID],
              let capabilities = cachedCapabilitiesByVehicle[vehicleID] else {
            return
        }
        recomputeTask?.cancel()
        analysisGeneration &+= 1
        let expectedAccountGen = accountGeneration
        let expectedAnalysisGen = analysisGeneration
        let filter = state.filter
        let definitions = cachedDefinitionsByVehicle[vehicleID] ?? [:]
        let preferences = cachedMetricPreferencesByVehicle[vehicleID] ?? [:]
        let taskID = UUID()
        let task = Task { [weak self] in
            defer { self?.activeTasks[taskID] = nil }
            await self?.runRecompute(
                vehicle: vehicle,
                cachedSessions: cachedSessions,
                filter: filter,
                maintenance: maintenance,
                roadRegulation: roadRegulation,
                capabilities: capabilities,
                definitions: definitions,
                preferences: preferences,
                expectedAccountGen: expectedAccountGen,
                expectedAnalysisGen: expectedAnalysisGen
            )
        }
        activeTasks[taskID] = task
        recomputeTask = task
    }

    /// メモリ再計算を実行してスナップショットを更新します。
    ///
    /// 責務: 世代一致を確認した上でスナップショットを反映します。
    private func runRecompute(
        vehicle: VehicleProfile,
        cachedSessions: [ConnectionSessionID: AnalysisCachedSession],
        filter: AnalysisWorkspaceFilter,
        maintenance: AnalysisMaintenanceSummary,
        roadRegulation: AnalysisRoadRegulationSummary,
        capabilities: [VehiclePIDCapability],
        definitions: [OBDPIDRequest: OBDPIDDefinition],
        preferences: [String: OBDPIDRequest],
        expectedAccountGen: UInt,
        expectedAnalysisGen: UInt
    ) async {
        defer {
            if analysisGeneration == expectedAnalysisGen { recomputeTask = nil }
        }
        do {
            let snapshot = try await loadWorkspace.recomputeSnapshot(
                vehicle: vehicle,
                cachedSessions: cachedSessions,
                filter: filter,
                maintenanceSummary: maintenance,
                roadRegulationSummary: roadRegulation,
                capabilities: capabilities,
                resolvedDefinitions: definitions,
                metricPreferences: preferences
            )
            guard isCurrentAnalysis(
                vehicleID: vehicle.id,
                accountGeneration: expectedAccountGen,
                analysisGeneration: expectedAnalysisGen
            ) else { return }
            state.snapshot = snapshot
            state.pendingDownloadEstimate = snapshot.pendingDownloadEstimate
        } catch is CancellationError {
            return
        } catch {
            return
        }
    }

    /// オイル熱負荷しきい値設定の保存を起動します。
    ///
    /// 責務: 保存失敗前に UI キャッシュやスナップショットを先行更新しない専用保存フローを実行します。
    private func saveOilThermalProfile(_ oilProfile: OilThermalThresholdProfile?) {
        guard let vehicle = state.vehicleProfile, let updatePreferences else { return }
        startPreferencesSave(vehicleID: vehicle.id) {
            try await updatePreferences.updateOilThermalProfile(
                oilProfile,
                for: vehicle.id,
                basePreferences: vehicle.analysisPreferences
            )
        }
    }

    /// トランスミッション・ギア比設定の保存を起動します。
    ///
    /// 責務: 保存失敗前に UI キャッシュやスナップショットを先行更新しない専用保存フローを実行します。
    private func saveTransmissionProfile(_ transmissionProfile: TransmissionAnalysisProfile?) {
        guard let vehicle = state.vehicleProfile, let updatePreferences else { return }
        startPreferencesSave(vehicleID: vehicle.id) {
            try await updatePreferences.updateTransmissionProfile(
                transmissionProfile,
                for: vehicle.id,
                basePreferences: vehicle.analysisPreferences
            )
        }
    }

    /// 解析専用設定の保存タスクを世代管理付きで実行します。
    ///
    /// 責務: 成功時のみ `vehicleProfile`・一覧・スナップショットを更新し、失敗時はエラーキーのみ設定します。
    private func startPreferencesSave(
        vehicleID: VehicleID,
        operation: @escaping @MainActor () async throws -> VehicleProfile
    ) {
        guard accountIdentifier != nil, !state.isSavingPreferences else { return }
        state.isSavingPreferences = true
        state.preferencesFailureKey = nil
        let expectedAccountGen = accountGeneration
        let taskID = UUID()
        let task = Task { [weak self] in
            defer { self?.activeTasks[taskID] = nil }
            await self?.runPreferencesSave(
                vehicleID: vehicleID,
                expectedAccountGen: expectedAccountGen,
                operation: operation
            )
        }
        activeTasks[taskID] = task
        preferencesSaveTask = task
    }

    /// 設定保存結果の適用またはローカルエラー表示を行います。
    ///
    /// 責務: 成功時は最新プロフィールでキャッシュ再集計し、失敗時は既存表示を維持したままバナーエラーを設定します。
    private func runPreferencesSave(
        vehicleID: VehicleID,
        expectedAccountGen: UInt,
        operation: @escaping @MainActor () async throws -> VehicleProfile
    ) async {
        defer {
            if accountGeneration == expectedAccountGen {
                state.isSavingPreferences = false
                preferencesSaveTask = nil
            }
        }
        do {
            let updatedVehicle = try await operation()
            guard !Task.isCancelled, accountGeneration == expectedAccountGen else { return }
            if let index = state.availableVehicles.firstIndex(where: { $0.id == updatedVehicle.id }) {
                state.availableVehicles[index] = updatedVehicle
            }
            if state.selectedVehicleID == updatedVehicle.id {
                state.vehicleProfile = updatedVehicle
                if state.phase == .loaded {
                    recomputeFromMemoryCache(for: updatedVehicle)
                }
            }
        } catch is CancellationError {
            return
        } catch {
            guard accountGeneration == expectedAccountGen else { return }
            state.preferencesFailureKey = "analysis.preferences.error.save_failed"
        }
    }
}
