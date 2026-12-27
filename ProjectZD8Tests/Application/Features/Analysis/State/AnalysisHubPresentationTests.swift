import Foundation
@testable import ProjectZD8
import XCTest
import ZD8Domain

/// `AnalysisHubPresentation`（第 1 層全体解析ハブ）の純粋表示変換を検証します。
final class AnalysisHubPresentationTests: XCTestCase {
    /// 正常系：観察安定指標・5 系統 Bento カード・代表 4 整備ケア・一括 DL バナー・フィルタ・確認アラートを検証します。
    ///
    /// 責務: スナップショットからハブ表示全要素が構築され、代表 4 整備が単純差表現・VIN 非露出であることを確認します。
    func testBuildsFullHubPresentationAndConfirmationAlert() throws {
        let vehicle = AnalysisPresentationTestFixtures.makeVehicle(engineModel: "FA24")
        let snapshot = AnalysisPresentationTestFixtures.makeSnapshot(vehicle: vehicle)
        let confirmation = AnalysisBatchDownloadConfirmation(
            vehicleID: vehicle.id,
            estimate: snapshot.pendingDownloadEstimate
        )
        let state = AnalysisWorkspaceState(
            phase: .loaded,
            selectedVehicleID: vehicle.id,
            vehicleProfile: vehicle,
            availableVehicles: [vehicle],
            filter: AnalysisWorkspaceFilter(period: .last90Days, weather: .dryAndClear, isWeatherCorrectionEnabled: true),
            snapshot: snapshot,
            isRefreshing: true,
            batchDownloadConfirmation: confirmation,
            batchDownloadPhase: .idle,
            pendingDownloadEstimate: snapshot.pendingDownloadEstimate
        )

        let presentation = AnalysisHubPresentation.build(from: state)

        XCTAssertTrue(presentation.hasSnapshot)
        XCTAssertTrue(presentation.isRefreshing)
        XCTAssertNil(presentation.emptyStateKey)
        XCTAssertEqual(presentation.engineModelDisplay, "FA24")
        XCTAssertEqual(presentation.overallStability.titleKey, "analysis.hub.overall_stability.title")
        XCTAssertEqual(presentation.overallStability.trend, .stable)
        XCTAssertNotNil(presentation.overallStability.inspector)
        XCTAssertEqual(
            presentation.systemCards.map(\.kind),
            [.engine, .thermalManagement, .drivetrain, .drivingBehavior, .electrical]
        )
        XCTAssertEqual(presentation.batchDownloadBanner.mode, .availableToDownload)
        XCTAssertTrue(presentation.batchDownloadBanner.shouldShowDownloadButton)
        XCTAssertFalse(presentation.batchDownloadBanner.shouldShowCancelButton)
        XCTAssertEqual(presentation.batchDownloadBanner.pendingDownloadCount, 2)
        XCTAssertEqual(presentation.batchDownloadBanner.confirmationAlert?.targetSessionCount, 2)
        XCTAssertEqual(presentation.filterState.selectedPeriod, .last90Days)
        XCTAssertEqual(presentation.filterState.selectedWeather, .dryAndClear)

        // 代表 4 整備ケア目安と単純差表現（禁止表現なし）
        XCTAssertEqual(presentation.maintenanceCare.items.count, 4)
        XCTAssertEqual(presentation.maintenanceCare.totalCareItemCount, 7)
        XCTAssertTrue(presentation.maintenanceCare.items[0].differenceTextJA.contains("設定目安"))
        XCTAssertFalse(presentation.maintenanceCare.items[0].differenceTextJA.contains("残"))
        XCTAssertFalse(presentation.maintenanceCare.items[0].differenceTextJA.contains("寿命"))

        // カタログキー整合・安全表現検証
        verifyCatalogAndSafety(presentation)
    }

    /// 一括ダウンロードの進行中・完了・部分失敗・致命的失敗各段階のバナー状態を検証します。
    ///
    /// 責務: ダウンロード状態に応じたボタン表示（ダウンロード／キャンセル／再試行）と残件数整合を確認します。
    func testBatchDownloadBannerModesForProgressAndPartialFailure() {
        let vehicle = AnalysisPresentationTestFixtures.makeVehicle(engineModel: " ")
        let snapshot = AnalysisPresentationTestFixtures.makeSnapshot(vehicle: vehicle, pendingEstimate: .empty)

        let downloadingState = AnalysisWorkspaceState(
            phase: .loaded,
            selectedVehicleID: vehicle.id,
            vehicleProfile: vehicle,
            snapshot: snapshot,
            batchDownloadPhase: .downloading(
                BatchRawDownloadProgress(
                    totalCount: 4,
                    completedCount: 1,
                    failedCount: 0,
                    currentSessionID: ConnectionSessionID(),
                    currentSessionFraction: 0.5,
                    overallFraction: 0.375
                )
            )
        )
        let downloading = AnalysisHubPresentation.build(from: downloadingState)
        XCTAssertNil(downloading.engineModelDisplay)
        XCTAssertEqual(downloading.batchDownloadBanner.mode, .downloading(overallFraction: 0.375, completedCount: 1, totalCount: 4, failedCount: 0))
        XCTAssertTrue(downloading.batchDownloadBanner.shouldShowCancelButton)
        XCTAssertFalse(downloading.batchDownloadBanner.shouldShowDownloadButton)
        XCTAssertFalse(downloading.batchDownloadBanner.shouldShowRetryButton)

        let partialState = AnalysisWorkspaceState(
            phase: .loaded,
            selectedVehicleID: vehicle.id,
            vehicleProfile: vehicle,
            snapshot: snapshot,
            batchDownloadPhase: .completedWithPartialFailure(restoredCount: 2, failedCount: 1),
            pendingDownloadEstimate: BatchRawDownloadEstimate(targetSessionIDs: [ConnectionSessionID()], totalEstimatedBytes: 1_024),
            batchDownloadFailureKey: "analysis.batch_download.error.partial"
        )
        let partial = AnalysisHubPresentation.build(from: partialState)
        XCTAssertEqual(partial.batchDownloadBanner.mode, .partialFailure(restoredCount: 2, failedCount: 1, remainingCount: 1))
        XCTAssertFalse(partial.batchDownloadBanner.shouldShowDownloadButton)
        XCTAssertTrue(partial.batchDownloadBanner.shouldShowRetryButton)
        XCTAssertFalse(partial.batchDownloadBanner.shouldShowCancelButton)
        XCTAssertEqual(partial.batchDownloadBanner.failureKey, "analysis.batch_download.error.partial")

        let cases: [(
            phase: AnalysisBatchDownloadPhase,
            estimate: BatchRawDownloadEstimate,
            expectedMode: AnalysisHubPresentation.BatchDownloadBanner.Mode,
            showCancel: Bool,
            showRetry: Bool
        )] = [
            (.estimating, .empty, .estimating, true, false),
            (.completed(restoredCount: 2, skippedCount: 1), .empty, .completed(restoredCount: 2, skippedCount: 1), false, false),
            (.failed, .empty, .failed, false, false),
            (.failed, BatchRawDownloadEstimate(targetSessionIDs: [ConnectionSessionID()], totalEstimatedBytes: 512), .failed, false, true)
        ]
        for testCase in cases {
            let phaseState = AnalysisWorkspaceState(
                phase: .loaded,
                selectedVehicleID: vehicle.id,
                vehicleProfile: vehicle,
                snapshot: snapshot,
                batchDownloadPhase: testCase.phase,
                pendingDownloadEstimate: testCase.estimate
            )
            let p = AnalysisHubPresentation.build(from: phaseState)
            XCTAssertEqual(p.batchDownloadBanner.mode, testCase.expectedMode)
            XCTAssertFalse(p.batchDownloadBanner.shouldShowDownloadButton)
            XCTAssertEqual(p.batchDownloadBanner.shouldShowCancelButton, testCase.showCancel)
            XCTAssertEqual(p.batchDownloadBanner.shouldShowRetryButton, testCase.showRetry)
            XCTAssertNotNil(AnalysisPresentationTextCatalog.text(for: p.batchDownloadBanner.titleKey, language: .ja))
            XCTAssertNotNil(AnalysisPresentationTextCatalog.text(for: p.batchDownloadBanner.detailKey, language: .en))
        }
    }

    /// 車両未選択・スナップショット不在・対象セッション 0 件・フィルタ一致 0 件の空状態境界を検証します。
    ///
    /// 責務: 空データ時でもクラッシュせず 5 系統カード骨組みと適切な空状態キーを返すことを確認します。
    func testEmptyAndFilteredEmptyStates() {
        let idlePresentation = AnalysisHubPresentation.build(from: AnalysisWorkspaceState())
        XCTAssertFalse(idlePresentation.hasSnapshot)
        XCTAssertEqual(idlePresentation.emptyStateKey, "analysis.hub.empty.no_vehicle")
        XCTAssertEqual(idlePresentation.systemCards.count, 5)
        XCTAssertTrue(idlePresentation.systemCards.allSatisfy { !$0.hasData && $0.formattedScore == "--" })
        XCTAssertEqual(idlePresentation.batchDownloadBanner.mode, .hidden)

        let vehicle = AnalysisPresentationTestFixtures.makeVehicle()
        let noSessionSnapshot = AnalysisPresentationTestFixtures.makeSnapshot(
            vehicle: vehicle,
            maintenance: .empty,
            totalSessions: 0,
            filteredSessions: 0,
            analyzedSessions: 0,
            pendingEstimate: .empty
        )
        let noSessionState = AnalysisWorkspaceState(
            phase: .loaded,
            selectedVehicleID: vehicle.id,
            vehicleProfile: vehicle,
            snapshot: noSessionSnapshot,
            pendingDownloadEstimate: .empty
        )
        let noSession = AnalysisHubPresentation.build(from: noSessionState)
        XCTAssertEqual(noSession.emptyStateKey, "analysis.hub.empty.no_sessions")
        XCTAssertEqual(noSession.maintenanceCare.emptyMessageKey, "analysis.hub.maintenance_care.empty")

        let filteredEmptySnapshot = AnalysisPresentationTestFixtures.makeSnapshot(
            vehicle: vehicle,
            totalSessions: 5,
            filteredSessions: 0,
            analyzedSessions: 0,
            pendingEstimate: .empty
        )
        let filteredEmpty = AnalysisHubPresentation.build(
            from: AnalysisWorkspaceState(phase: .loaded, selectedVehicleID: vehicle.id, vehicleProfile: vehicle, snapshot: filteredEmptySnapshot)
        )
        XCTAssertEqual(filteredEmpty.emptyStateKey, "analysis.hub.empty.filtered_empty")
    }

    /// `failureKey`・`.upToDate` バナー・`.completed` 残件あり時の `.availableToDownload` フォールバック・`vehicleOptions` を検証します。
    func testHubFailureKeyUpToDateCompletedWithRemainingAndVehicleOptions() {
        let vehicleA = AnalysisPresentationTestFixtures.makeVehicle(name: "BRZ", engineModel: "FA24")
        let vehicleB = AnalysisPresentationTestFixtures.makeVehicle(name: "GR86", engineModel: "   ")
        let snapshotUpToDate = AnalysisPresentationTestFixtures.makeSnapshot(
            vehicle: vehicleA,
            totalSessions: 3,
            filteredSessions: 3,
            analyzedSessions: 3,
            pendingEstimate: .empty
        )
        let upToDateState = AnalysisWorkspaceState(
            phase: .loaded,
            selectedVehicleID: vehicleA.id,
            vehicleProfile: vehicleA,
            availableVehicles: [vehicleA, vehicleB],
            snapshot: snapshotUpToDate,
            failureKey: "analysis.workspace.error.load_failed",
            batchDownloadPhase: .idle,
            pendingDownloadEstimate: .empty
        )
        let upToDate = AnalysisHubPresentation.build(from: upToDateState)
        XCTAssertEqual(upToDate.failureKey, "analysis.workspace.error.load_failed")
        XCTAssertEqual(upToDate.batchDownloadBanner.mode, .upToDate)
        XCTAssertFalse(upToDate.batchDownloadBanner.shouldShowDownloadButton)
        XCTAssertFalse(upToDate.batchDownloadBanner.shouldShowCancelButton)
        XCTAssertFalse(upToDate.batchDownloadBanner.shouldShowRetryButton)
        XCTAssertEqual(upToDate.vehicleOptions.count, 2)
        XCTAssertEqual(upToDate.vehicleOptions[0].isSelected, true)
        XCTAssertEqual(upToDate.vehicleOptions[0].engineModel, "FA24")
        XCTAssertEqual(upToDate.vehicleOptions[1].isSelected, false)
        XCTAssertNil(upToDate.vehicleOptions[1].engineModel)

        let remainingEstimate = BatchRawDownloadEstimate(targetSessionIDs: [ConnectionSessionID()], totalEstimatedBytes: 1_024)
        let completedWithPendingState = AnalysisWorkspaceState(
            phase: .loaded,
            selectedVehicleID: vehicleA.id,
            vehicleProfile: vehicleA,
            snapshot: AnalysisPresentationTestFixtures.makeSnapshot(vehicle: vehicleA, pendingEstimate: remainingEstimate),
            batchDownloadPhase: .completed(restoredCount: 1, skippedCount: 0),
            pendingDownloadEstimate: remainingEstimate
        )
        let fallbackBanner = AnalysisHubPresentation.build(from: completedWithPendingState).batchDownloadBanner
        XCTAssertEqual(fallbackBanner.mode, .availableToDownload)
        XCTAssertTrue(fallbackBanner.shouldShowDownloadButton)
    }

    /// `hasData == true && stabilityTrend == .insufficientData` が「拡張観察中（客観データあり）」キーへ振り替わることを検証します。
    ///
    /// 責務: 全体カード・5系統カードで拡張観察のみ系統と純粋データ不足系統が混同されず、カスタム要約キーが保持されることを確認します。
    func testExtendedObservationOnlyTrendUsesDedicatedStatusKey() {
        let vehicle = AnalysisPresentationTestFixtures.makeVehicle()
        let snapshot = makeExtendedOnlyHubSnapshot(vehicle: vehicle)
        let state = AnalysisWorkspaceState(
            phase: .loaded,
            selectedVehicleID: vehicle.id,
            vehicleProfile: vehicle,
            snapshot: snapshot
        )

        let presentation = AnalysisHubPresentation.build(from: state)
        let extendedKey = "analysis.hub.status.extended_observation_only"

        XCTAssertEqual(AnalysisHubPresentation.extendedObservationOnlyKey, extendedKey)
        XCTAssertEqual(AnalysisPresentationTextCatalog.text(for: extendedKey, language: .ja), "拡張観察中（客観データあり）")
        XCTAssertEqual(presentation.overallStability.formattedScore, "--")
        XCTAssertEqual(presentation.overallStability.trend, .insufficientData)
        XCTAssertEqual(presentation.overallStability.trendLabelKey, extendedKey)

        let byKind = Dictionary(uniqueKeysWithValues: presentation.systemCards.map { ($0.kind, $0) })
        XCTAssertEqual(byKind[.engine]?.trendLabelKey, extendedKey)
        XCTAssertEqual(byKind[.engine]?.highlightSummaryKey, extendedKey)
        XCTAssertEqual(byKind[.thermalManagement]?.trendLabelKey, extendedKey)
        XCTAssertEqual(byKind[.thermalManagement]?.highlightSummaryKey, extendedKey)
        XCTAssertEqual(byKind[.drivetrain]?.trendLabelKey, extendedKey)
        XCTAssertEqual(byKind[.drivetrain]?.highlightSummaryKey, "analysis.hub.system.drivetrain.highlight.stable")
        XCTAssertEqual(byKind[.electrical]?.trendLabelKey, extendedKey)
        XCTAssertEqual(byKind[.electrical]?.highlightSummaryKey, extendedKey)
        XCTAssertEqual(byKind[.drivingBehavior]?.trendLabelKey, "analysis.hub.stability_trend.insufficientData")
        XCTAssertEqual(byKind[.drivingBehavior]?.highlightSummaryKey, "analysis.hub.system.insufficient_data")

        verifyCatalogAndSafety(presentation)
    }

    private func makeExtendedOnlyHubSnapshot(vehicle: VehicleProfile) -> AnalysisWorkspaceSnapshot {
        let cards: [AnalysisHubSummaryResult.SystemCardSummary] = [
            .init(
                kind: .engine, hasData: true, observationStabilityScore: nil,
                stabilityTrend: .insufficientData, sampleCount: 25, weightUsed: 0,
                highlightSummaryKey: nil, attentionTopicCount: 0
            ),
            .init(
                kind: .thermalManagement, hasData: true, observationStabilityScore: nil,
                stabilityTrend: .insufficientData, sampleCount: 12, weightUsed: 0,
                highlightSummaryKey: "analysis.hub.system.insufficient_data", attentionTopicCount: 0
            ),
            .init(
                kind: .drivetrain, hasData: true, observationStabilityScore: nil,
                stabilityTrend: .insufficientData, sampleCount: 10, weightUsed: 0,
                highlightSummaryKey: "analysis.hub.system.drivetrain.highlight.stable", attentionTopicCount: 0
            ),
            .init(
                kind: .drivingBehavior, hasData: false, observationStabilityScore: nil,
                stabilityTrend: .insufficientData, sampleCount: 0, weightUsed: 0,
                highlightSummaryKey: nil, attentionTopicCount: 0
            ),
            .init(
                kind: .electrical, hasData: true, observationStabilityScore: nil,
                stabilityTrend: .insufficientData, sampleCount: 8, weightUsed: 0,
                highlightSummaryKey: "", attentionTopicCount: 0
            )
        ]
        let summary = AnalysisHubSummaryResult(
            overallObservationStabilityScore: nil,
            stabilityTrend: .insufficientData,
            syncCoverageRate: 1.0,
            totalSessionCount: 2,
            analyzedSessionCount: 2,
            pendingDownloadSessionCount: 0,
            pendingDownloadEstimatedBytes: 0,
            totalDistanceKilometers: 42.0,
            appliedWeatherFilter: .all,
            activeSystemCount: 4,
            totalSampleCount: 55,
            maintenanceCareItemCount: 0,
            maintenanceAttentionCount: 0,
            totalAttentionTopicCount: 0,
            systemCards: cards,
            evidence: CalculationEvidenceDescriptor(
                title: "analysis.hub.overall_stability.title",
                formulaExpression: "extended_only",
                sampleCount: 55
            )
        )
        let base = AnalysisPresentationTestFixtures.makeSnapshot(vehicle: vehicle)
        return AnalysisWorkspaceSnapshot(
            vehicleID: base.vehicleID,
            totalVehicleSessionCount: base.totalVehicleSessionCount,
            filteredSessionCount: base.filteredSessionCount,
            analyzedSessionCount: base.analyzedSessionCount,
            pendingDownloadEstimate: .empty,
            appliedFilter: base.appliedFilter,
            oilThermalResolution: base.oilThermalResolution,
            hubSummary: summary,
            engineCombustion: base.engineCombustion,
            thermalManagement: base.thermalManagement,
            drivetrain: base.drivetrain,
            drivingBehavior: base.drivingBehavior,
            electricalHealth: base.electricalHealth,
            environmentAggregate: base.environmentAggregate,
            roadRegulationSummary: base.roadRegulationSummary,
            maintenanceSummary: base.maintenanceSummary,
            vehicleCapabilities: base.vehicleCapabilities,
            computedAt: base.computedAt
        )
    }

    private func verifyCatalogAndSafety(_ presentation: AnalysisHubPresentation) {
        var keys = [
            presentation.overallStability.titleKey,
            presentation.overallStability.trendLabelKey,
            presentation.batchDownloadBanner.titleKey,
            presentation.batchDownloadBanner.detailKey
        ]
        keys.append(contentsOf: presentation.systemCards.flatMap { [$0.titleKey, $0.trendLabelKey, $0.highlightSummaryKey] })
        keys.append(contentsOf: presentation.filterState.periodOptions.map(\.titleKey))
        keys.append(contentsOf: presentation.filterState.weatherOptions.map(\.titleKey))
        if let alert = presentation.batchDownloadBanner.confirmationAlert {
            keys.append(contentsOf: [alert.titleKey, alert.messageKey, alert.confirmButtonKey, alert.cancelButtonKey])
        }

        var texts: [String] = []
        for key in keys {
            texts.append(XCTAssertNotNilReturn(AnalysisPresentationTextCatalog.text(for: key, language: .ja), key: key))
            texts.append(XCTAssertNotNilReturn(AnalysisPresentationTextCatalog.text(for: key, language: .en), key: key))
        }
        if let alert = presentation.batchDownloadBanner.confirmationAlert {
            texts.append(contentsOf: [alert.messageTextJA, alert.messageTextEN])
        }
        texts.append(contentsOf: presentation.maintenanceCare.items.flatMap { [$0.differenceTextJA, $0.differenceTextEN] })
        if let inspector = presentation.overallStability.inspector {
            texts.append(contentsOf: inspector.collectValidationTexts())
        }
        AnalysisPresentationTestFixtures.assertAllSafe(texts)
    }

    private func XCTAssertNotNilReturn(_ value: String?, key: String) -> String {
        XCTAssertNotNil(value, "カタログ未登録キー: \(key)")
        return value ?? ""
    }
}
