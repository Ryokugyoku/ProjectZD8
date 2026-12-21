import Foundation
import ZD8Domain

/// `VehicleConditionSummaryModel` のオンデバイス AI 車両総括生成・PII 遮断入力構築・世代検証を担当します。
extension VehicleConditionSummaryModel {
    /// 実行中の AI 車両総括生成タスクを停止し、世代番号を進めて過去の生成結果を無効化します。
    ///
    /// 責務: アカウント切替・車両変更・環境フィルタ変更・終了時に残存する AI 生成タスクを確実にキャンセルします。
    func resetNarrativeWork() {
        narrativeTask?.cancel()
        narrativeTask = nil
        narrativeGeneration &+= 1
    }

    /// 読込完了時に AI ポートが注入済みかつ分析対象セッションが存在する場合のみ自動生成を開始します。
    ///
    /// 責務: 未注入構成やデータ 0 件状態での不要な推論を防ぎ、有効環境のみで自動生成を起動します。
    func startNarrativeGenerationIfNeeded() {
        guard narrativePort != nil,
              let profile = state.profile,
              profile.analyzedSessionCount > 0 else {
            return
        }
        beginNarrativeGeneration(profile: profile)
    }

    /// 画面操作からの AI 車両総括生成または再試行要求を処理します。
    ///
    /// 責務: `.loaded` かつ総括プロファイル確定済みで生成中でない場合のみ、AI 総括生成タスクを開始します。
    func requestNarrative() {
        guard narrativePort != nil,
              accountIdentifier != nil,
              state.phase == .loaded,
              let profile = state.profile else {
            return
        }
        guard state.narrativePhase != .generating else { return }
        beginNarrativeGeneration(profile: profile)
    }

    /// `VehiclePerformanceProfile` のみから PII を完全に遮断した `VehicleConditionNarrativeInput` を構築します。
    ///
    /// 責務: `VehicleProfile` の自由記述・VIN・`MaintenanceRecord.title`/`notes`/`performer`・生座標を一切含めず安全な DTO を返します。
    /// - Parameter profile: 構築済みの車両総括プロファイル。
    /// - Returns: Layer 2 AI 要約ポートへ渡す安全な入力 DTO。
    nonisolated static func makeNarrativeInput(from profile: VehiclePerformanceProfile) -> VehicleConditionNarrativeInput {
        let vehicleLabel = SessionAnalysisNarrativeInput.makeVehicleClassificationLabel(
            powertrain: profile.powertrain,
            energySources: profile.energySources
        )
        let coverageSummary = NarrativeCoverageSummary(coverage: profile.overallCoverage)
        let systemTrends = profile.systemProfiles.map { systemProfile in
            let representative = systemProfile.primaryMetrics.first ?? systemProfile.secondaryMetrics.first
            return NarrativeSystemTrend(
                system: systemProfile.system,
                representativeMetricLabel: representative?.nameKey,
                representativeUnit: representative?.unit,
                representativeMedian: representative?.accumulatedMedian,
                representativeP95: representative?.accumulatedP95,
                representativeMaximum: representative?.maximumValue,
                deviationDirection: systemProfile.trendComparison.dominantDirection,
                persistence: systemProfile.trendComparison.persistence,
                maxAbsoluteDeviation: systemProfile.trendComparison.maxAbsoluteDeviation,
                comparisonStatus: systemProfile.trendComparison.status
            )
        }
        let environmentHeadline = profile.environmentAggregate.availableSnapshotSessionCount > 0
            ? NarrativeEnvironmentHeadline(aggregate: profile.environmentAggregate)
            : nil
        let maintenanceEvents = profile.recentMaintenanceEvents.map(NarrativeMaintenanceSummary.init(summary:))
        return VehicleConditionNarrativeInput(
            vehicleClassificationLabel: vehicleLabel,
            environmentFilter: profile.appliedFilter,
            evaluatedSessionCount: profile.analyzedSessionCount,
            locallyMissingSessionCount: profile.excludedRemovedRawSessionCount,
            coverageSummary: coverageSummary,
            systemTrends: systemTrends,
            environmentHeadline: environmentHeadline,
            recentMaintenanceEvents: maintenanceEvents,
            overallChangeScore: profile.trendComparison.overallChangeScore,
            overallPersistence: profile.trendComparison.persistence,
            dataConfidence: profile.trendComparison.dataConfidence
        )
    }

    /// 新しい世代番号で AI 車両総括生成タスクを開始します。
    ///
    /// 責務: 既存タスクのキャンセル・世代番号の固定・`.generating` 状態への遷移を一括実行します。
    private func beginNarrativeGeneration(profile: VehiclePerformanceProfile) {
        guard let narrativePort, let vehicleID = state.selectedVehicleID else { return }
        narrativeTask?.cancel()
        narrativeGeneration &+= 1
        let expectedNarrativeGeneration = narrativeGeneration
        let expectedAccountGeneration = accountGeneration
        let expectedLoadGeneration = loadGeneration
        let expectedFilter = profile.appliedFilter
        applyNarrativePhase(.generating)

        narrativeTask = Task { [weak self] in
            await self?.runNarrativeGeneration(
                narrativePort: narrativePort,
                vehicleID: vehicleID,
                profile: profile,
                expectedFilter: expectedFilter,
                expectedAccountGeneration: expectedAccountGeneration,
                expectedLoadGeneration: expectedLoadGeneration,
                expectedNarrativeGeneration: expectedNarrativeGeneration
            )
        }
    }

    /// PII 遮断入力を組み立てて AI ポートを呼び出し、世代一致時のみ結果を反映します。
    ///
    /// 責務: 各 `await` 境界でキャンセルと全世代番号を検証し、古い結果の反映を防ぎます。
    private func runNarrativeGeneration(
        narrativePort: any SessionAnalysisNarrativePort,
        vehicleID: VehicleID,
        profile: VehiclePerformanceProfile,
        expectedFilter: EnvironmentConditionFilter,
        expectedAccountGeneration: UInt,
        expectedLoadGeneration: UInt,
        expectedNarrativeGeneration: UInt
    ) async {
        defer {
            if narrativeGeneration == expectedNarrativeGeneration {
                narrativeTask = nil
            }
        }
        await Task.yield()
        guard isCurrentNarrativeContext(
            vehicleID: vehicleID,
            filter: expectedFilter,
            accountGeneration: expectedAccountGeneration,
            loadGeneration: expectedLoadGeneration,
            narrativeGeneration: expectedNarrativeGeneration
        ) else {
            return
        }

        let input = Self.makeNarrativeInput(from: profile)
        let result = await narrativePort.generateVehicleNarrative(from: input)
        guard isCurrentNarrativeContext(
            vehicleID: vehicleID,
            filter: expectedFilter,
            accountGeneration: expectedAccountGeneration,
            loadGeneration: expectedLoadGeneration,
            narrativeGeneration: expectedNarrativeGeneration
        ) else {
            return
        }

        switch result {
        case let .available(narrative):
            applyNarrativePhase(.available(narrative))
        case let .unavailable(reason):
            applyNarrativePhase(.unavailable(reason))
        }
    }

    /// AI サマリー生成結果を反映してよい現在の車両・フィルタ・世代であるかを検証します。
    ///
    /// 責務: キャンセル状態・アカウント世代・読込世代・生成世代・車両 ID・環境フィルタの全一致を保証します。
    private func isCurrentNarrativeContext(
        vehicleID: VehicleID,
        filter: EnvironmentConditionFilter,
        accountGeneration expectedAccountGeneration: UInt,
        loadGeneration expectedLoadGeneration: UInt,
        narrativeGeneration expectedNarrativeGeneration: UInt
    ) -> Bool {
        !Task.isCancelled
            && accountGeneration == expectedAccountGeneration
            && loadGeneration == expectedLoadGeneration
            && narrativeGeneration == expectedNarrativeGeneration
            && state.phase == .loaded
            && state.selectedVehicleID == vehicleID
            && state.environmentFilter == filter
    }
}
