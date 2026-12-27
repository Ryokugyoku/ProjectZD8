import Foundation
import ZD8Domain

/// `SessionLogAnalysisModel` の車両属性・手動採用元設定の解決および適用定義インスペクター生成を担当します。
extension SessionLogAnalysisModel {
    /// 単一セッションのデコードと重複排除に使用する解決済み車両属性と手動採用元設定です。
    nonisolated struct SessionDecodingContext: Sendable {
        /// 定義解決に使用する車両属性コンテキストです。
        let vehicleContext: AnalysisWorkspaceDefinitionResolver.VehicleContext
        /// `canonicalMetricKey` をキーとする手動採用元設定です。
        let metricPreferences: [String: OBDPIDRequest]
    }

    /// 対象セッションの車両情報から定義解決コンテキストと手動採用元設定を取得します。
    ///
    /// 責務: 車両属性（型式・年式・VIN・変速機）とローカル採用元設定を読み込み、未登録時はセッション側型式で補完します。
    func resolveSessionDecodingContext(for session: ConnectionSession?) async -> SessionDecodingContext {
        let vehicleID = session?.vehicle?.id
        let vehicle = await resolveVehicleProfile(vehicleID: vehicleID, accountIdentifier: accountIdentifier)
        let vehicleContext = AnalysisWorkspaceDefinitionResolver.VehicleContext(
            vehicle: vehicle,
            fallbackModelCode: session?.distanceSourceModelCode
        )
        var metricPreferences: [String: OBDPIDRequest] = [:]
        if let vehicleID,
           let metricPreferenceRepository,
           let prefs = try? metricPreferenceRepository.preferences(for: vehicleID) {
            metricPreferences = AnalysisWorkspaceDefinitionResolver.preferenceDictionary(from: prefs)
        }
        return SessionDecodingContext(
            vehicleContext: vehicleContext,
            metricPreferences: metricPreferences
        )
    }

    /// アカウント内の非削除車両一覧から指定車両 ID のプロフィールを安全に取得します。
    ///
    /// 責務: 車両リポジトリ不在・取得失敗時にもデコード処理が止まらないよう `nil` へフォールバックします。
    private func resolveVehicleProfile(
        vehicleID: VehicleID?,
        accountIdentifier: String?
    ) async -> VehicleProfile? {
        guard let vehicleRepository, let vehicleID, let accountIdentifier else { return nil }
        guard let vehicles = try? await vehicleRepository.loadVehicles(for: accountIdentifier) else {
            return nil
        }
        return vehicles.first { $0.id == vehicleID && $0.deletedAt == nil }
    }

    /// 時系列データから可視化スナップショット・5 系統観察・定義リビジョンインスペクターをバックグラウンド構築します。
    ///
    /// 責務: キャンセル伝播付きでメインスレッド外集計を実行し、採用元設定と `.experimental` 除外を一貫適用します。
    func buildVisualizationAndObservation(
        from timeline: [SessionLogAnalysisState.TimelineSample],
        definitions: [OBDPIDRequest: OBDPIDDefinition],
        metricPreferences: [String: OBDPIDRequest],
        session: ConnectionSession?,
        environmentSnapshot: DrivingEnvironmentSnapshot?
    ) async -> (
        visualization: SessionLogVisualizationSnapshot,
        observation: SessionTelemetryObservation,
        inspector: AnalysisCalculationInspectorPresentation?
    )? {
        let analysisTask = Task.detached(priority: .userInitiated) { () -> (
            SessionLogVisualizationSnapshot,
            SessionTelemetryObservation,
            AnalysisCalculationInspectorPresentation?
        )? in
            guard !Task.isCancelled else { return nil }
            let snapshot = SessionLogVisualizationBuilder.build(
                from: timeline,
                metricPreferences: metricPreferences
            )
            guard !Task.isCancelled else { return nil }
            let observation = SessionLogObservationBuilder.buildObservation(
                from: timeline,
                definitions: definitions,
                metricPreferences: metricPreferences,
                session: session,
                estimatedDistanceKilometers: snapshot.performanceSummary.estimatedDistanceKilometers,
                environmentSnapshot: environmentSnapshot
            )
            let inspector = SessionLogAnalysisModel.makeAppliedInspectorPresentation(
                from: timeline,
                definitions: definitions,
                metricPreferences: metricPreferences
            )
            return Task.isCancelled ? nil : (snapshot, observation, inspector)
        }
        return await withTaskCancellationHandler {
            await analysisTask.value
        } onCancel: {
            analysisTask.cancel()
        }
    }

    /// デコード済みタイムラインから単一セッションの算出根拠 `ⓘ` 向け定義リビジョン・採用 PID インスペクターを構築します。
    ///
    /// 責務: `.experimental` および `.localCustom` を除外し、重複排除された実採用 PID のリビジョン・採用ソースを提示用モデルへ変換します。
    nonisolated static func makeAppliedInspectorPresentation(
        from timeline: [SessionLogAnalysisState.TimelineSample],
        definitions: [OBDPIDRequest: OBDPIDDefinition],
        metricPreferences: [String: OBDPIDRequest]
    ) -> AnalysisCalculationInspectorPresentation? {
        let verifiedSamples = timeline.filter {
            let status = $0.verificationStatus ?? definitions[$0.request]?.verificationStatus ?? .verified
            let origin = $0.originKind ?? definitions[$0.request]?.originKind
            return status == .verified && origin != .localCustom
        }
        guard !verifiedSamples.isEmpty else { return nil }
        let adoptedRequests = AnalysisWorkspaceDefinitionResolver.resolveSessionAdoptedRequests(
            for: Set(verifiedSamples.map(\.request)),
            definitions: definitions,
            preferences: metricPreferences
        )
        var sampleByRequest: [OBDPIDRequest: SessionLogAnalysisState.TimelineSample] = [:]
        var adoptedSampleCount = 0
        for sample in verifiedSamples where adoptedRequests.contains(sample.request) {
            if sample.value != nil {
                adoptedSampleCount += 1
            }
            if sampleByRequest[sample.request] == nil {
                sampleByRequest[sample.request] = sample
            }
        }
        let sortedRequests = sampleByRequest.keys.sorted {
            ($0.service, $0.pid, $0.header.map(Int.init) ?? -1)
                < ($1.service, $1.pid, $1.header.map(Int.init) ?? -1)
        }
        guard !sortedRequests.isEmpty else { return nil }
        let pidRefs = sortedRequests.compactMap { request -> CalculationEvidenceDescriptor.PIDReference? in
            let sample = sampleByRequest[request]
            let def = definitions[request]
            let label = sample?.nameKey ?? def?.nameKey ?? fallbackPIDNameKey(for: request)
            return CalculationEvidenceDescriptor.PIDReference(
                request: request,
                label: label,
                definitionRevision: sample?.appliedDefinitionRevision ?? def?.revision,
                masterSource: sample?.masterSource ?? def?.masterSource
            )
        }
        let descriptor = CalculationEvidenceDescriptor(
            title: "analysis.inspector.session_definitions.title",
            usedPIDs: pidRefs,
            formulaExpression: "",
            sampleCount: adoptedSampleCount
        )
        return AnalysisCalculationInspectorPresentation.build(from: descriptor, definitions: definitions)
    }

    /// 定義名不在時のフォールバック PID 名称キーを返します。
    ///
    /// 責務: `Service/PID` 16 進形式から一意の名称キーを組み立てます。
    private nonisolated static func fallbackPIDNameKey(for request: OBDPIDRequest) -> String {
        let pidHex = request.pid > 0xFF
            ? String(format: "%04X", request.pid)
            : String(format: "%02X", request.pid)
        return String(format: "obd.pid.%02X.%@.name", request.service, pidHex)
    }
}
