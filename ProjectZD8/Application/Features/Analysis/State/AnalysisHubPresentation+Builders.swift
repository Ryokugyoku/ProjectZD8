import Foundation
import ZD8Domain

/// `AnalysisHubPresentation` の一括ダウンロードバナー・フィルタ・Bento カード・整備ケア構築ヘルパーです。
extension AnalysisHubPresentation {
    /// 一括ダウンロードバナー表示状態と確認アラートを構築します。
    ///
    /// 責務: 進捗・完了・部分失敗・残件数再集計・確認アラート推定容量を UI 状態へ写像します。
    static func buildBatchDownloadBanner(
        from state: AnalysisWorkspaceState,
        snapshot: AnalysisWorkspaceSnapshot?
    ) -> BatchDownloadBanner {
        let total = snapshot?.filteredSessionCount ?? 0
        let analyzed = snapshot?.analyzedSessionCount ?? 0
        let pendingEstimate = state.pendingDownloadEstimate ?? snapshot?.pendingDownloadEstimate ?? .empty
        let pendingCount = pendingEstimate.totalCount
        let pendingBytes = pendingEstimate.totalEstimatedBytes
        let formattedSize = AnalysisMetricFormatter.byteCountText(pendingBytes)
        let coverageRate = total > 0 ? min(max(Double(analyzed) / Double(total), 0.0), 1.0) : 0.0
        let mode = resolveBannerMode(
            phase: state.batchDownloadPhase,
            totalSessions: total,
            pendingCount: pendingCount
        )
        let copy = resolveBannerCopyKeys(mode: mode)
        let isRunning = state.batchDownloadPhase.isRunning
        let isRetryable = isRetryableMode(mode) && pendingCount > 0
        let alert = state.batchDownloadConfirmation.map(makeConfirmationAlert(from:))

        return BatchDownloadBanner(
            mode: mode,
            totalSessionCount: total,
            analyzedSessionCount: analyzed,
            pendingDownloadCount: pendingCount,
            pendingEstimatedBytes: pendingBytes,
            formattedEstimatedSize: formattedSize,
            syncCoverageRate: coverageRate,
            syncCoveragePercentText: AnalysisMetricFormatter.percentText(coverageRate),
            titleKey: copy.titleKey,
            detailKey: copy.detailKey,
            shouldShowDownloadButton: pendingCount > 0 && !isRunning && !isRetryable,
            shouldShowCancelButton: isRunning,
            shouldShowRetryButton: isRetryable,
            failureKey: state.batchDownloadFailureKey,
            confirmationAlert: alert
        )
    }

    /// バナーの表示モードを決定します。
    ///
    /// 責務: 一括ダウンロードの実行段階と残件数から排他的な表示状態を返します。
    private static func resolveBannerMode(
        phase: AnalysisBatchDownloadPhase,
        totalSessions: Int,
        pendingCount: Int
    ) -> BatchDownloadBanner.Mode {
        switch phase {
        case .estimating:
            return .estimating
        case let .downloading(progress):
            return .downloading(
                overallFraction: progress.overallFraction,
                completedCount: progress.completedCount,
                totalCount: progress.totalCount,
                failedCount: progress.failedCount
            )
        case let .completed(restored, skipped):
            return pendingCount > 0 ? .availableToDownload : .completed(restoredCount: restored, skippedCount: skipped)
        case let .completedWithPartialFailure(restored, failed):
            return .partialFailure(restoredCount: restored, failedCount: failed, remainingCount: pendingCount)
        case .failed:
            return .failed
        case .idle:
            if pendingCount > 0 { return .availableToDownload }
            return totalSessions > 0 ? .upToDate : .hidden
        }
    }

    /// 再試行ボタン表示対象モードかどうかを返します。
    ///
    /// 責務: 部分失敗または失敗時のみ再試行導線を有効化します。
    private static func isRetryableMode(_ mode: BatchDownloadBanner.Mode) -> Bool {
        switch mode {
        case .partialFailure, .failed:
            return true
        case .hidden, .upToDate, .availableToDownload, .estimating, .downloading, .completed:
            return false
        }
    }

    /// バナーモードごとの見出し・補足ローカライズキーを返します。
    ///
    /// 責務: ダウンロード段階ごとの案内文言キーを決定論的に選択します。
    private static func resolveBannerCopyKeys(
        mode: BatchDownloadBanner.Mode
    ) -> (titleKey: String, detailKey: String) {
        switch mode {
        case .hidden:
            return ("analysis.hub.batch_download.hidden.title", "analysis.hub.batch_download.hidden.detail")
        case .upToDate:
            return ("analysis.hub.batch_download.up_to_date.title", "analysis.hub.batch_download.up_to_date.detail")
        case .availableToDownload:
            return ("analysis.hub.batch_download.available.title", "analysis.hub.batch_download.available.detail")
        case .estimating:
            return ("analysis.hub.batch_download.estimating.title", "analysis.hub.batch_download.estimating.detail")
        case .downloading:
            return ("analysis.hub.batch_download.downloading.title", "analysis.hub.batch_download.downloading.detail")
        case .completed:
            return ("analysis.hub.batch_download.completed.title", "analysis.hub.batch_download.completed.detail")
        case .partialFailure:
            return ("analysis.hub.batch_download.partial.title", "analysis.hub.batch_download.partial.detail")
        case .failed:
            return ("analysis.hub.batch_download.failed.title", "analysis.hub.batch_download.failed.detail")
        }
    }

    /// 一括ダウンロード確認アラートの表示モデルを構築します。
    ///
    /// 責務: 対象件数・推定容量（バイト換算）を含む確認ダイアログ文言を生成します。
    private static func makeConfirmationAlert(
        from confirmation: AnalysisBatchDownloadConfirmation
    ) -> BatchDownloadConfirmationAlert {
        let sizeText = AnalysisMetricFormatter.byteCountText(confirmation.totalEstimatedBytes)
        let count = confirmation.targetSessionCount
        return BatchDownloadConfirmationAlert(
            vehicleID: confirmation.vehicleID,
            targetSessionCount: count,
            totalEstimatedBytes: confirmation.totalEstimatedBytes,
            formattedEstimatedSize: sizeText,
            titleKey: "analysis.hub.batch_download.confirm.title",
            messageKey: "analysis.hub.batch_download.confirm.message",
            confirmButtonKey: "analysis.hub.batch_download.confirm.action",
            cancelButtonKey: "analysis.hub.batch_download.confirm.cancel",
            messageTextJA: "未ダウンロードの走行ログ \(count) 件（推定合計 \(sizeText)）を一括ダウンロードしますか？",
            messageTextEN: "Download \(count) pending driving log sessions (estimated total \(sizeText))?"
        )
    }

    /// 共通期間・天候・気象補正フィルタ状態を構築します。
    ///
    /// 責務: 選択肢の現在選択状態と WeatherKit 環境集計サマリーを整形します。
    static func buildFilterState(
        from filter: AnalysisWorkspaceFilter,
        snapshot: AnalysisWorkspaceSnapshot?
    ) -> FilterState {
        let periodOptions = AnalysisPeriodFilter.allCases.map {
            PeriodOption(value: $0, titleKey: $0.localizationKey, isSelected: $0 == filter.period)
        }
        let weatherOptions = AnalysisWeatherFilter.allCases.map {
            WeatherOption(value: $0, titleKey: $0.localizationKey, isSelected: $0 == filter.weather)
        }
        let env = snapshot?.environmentAggregate
        return FilterState(
            selectedPeriod: filter.period,
            periodOptions: periodOptions,
            selectedWeather: filter.weather,
            weatherOptions: weatherOptions,
            isWeatherCorrectionEnabled: filter.isWeatherCorrectionEnabled,
            filteredSessionCount: snapshot?.filteredSessionCount ?? 0,
            totalVehicleSessionCount: snapshot?.totalVehicleSessionCount ?? 0,
            weatherMatchedSessionCount: env?.matchedSessionCount ?? 0,
            averageTemperatureText: AnalysisMetricFormatter.optionalUnitText(env?.averageTemperatureCelsius, unit: "°C"),
            maxWindSpeedText: AnalysisMetricFormatter.optionalUnitText(env?.maximumWindSpeedMetersPerSecond, unit: "m/s"),
            dominantConditionSymbolName: env?.dominantSymbolName
        )
    }

    /// 拡張観察データのみ保持する系統向けの専用ステータスローカライズキーです。
    static let extendedObservationOnlyKey = "analysis.hub.status.extended_observation_only"

    /// 全体観察安定指標カードを構築します。
    ///
    /// 責務: 診断・寿命表現を排除した客観的観察表現のヘッダーと `ⓘ` インスペクターを生成します。
    static func buildOverallStability(
        from summary: AnalysisHubSummaryResult?,
        definitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> OverallStabilitySummary {
        guard let summary else {
            return OverallStabilitySummary(
                titleKey: "analysis.hub.overall_stability.title",
                score: nil,
                formattedScore: "--",
                scoreScaleText: "/ 100",
                trend: .insufficientData,
                trendLabelKey: AnalysisHubSummaryResult.StabilityTrend.insufficientData.localizationKey,
                totalDistanceText: "0.0 km",
                activeSystemCount: 0,
                totalSampleCount: 0,
                totalAttentionTopicCount: 0,
                inspector: nil
            )
        }
        let isExtendedOnly = summary.activeSystemCount > 0
            && summary.overallObservationStabilityScore == nil
            && summary.stabilityTrend == .insufficientData
        let trendLabelKey = isExtendedOnly
            ? extendedObservationOnlyKey
            : summary.stabilityTrend.localizationKey
        return OverallStabilitySummary(
            titleKey: "analysis.hub.overall_stability.title",
            score: summary.overallObservationStabilityScore,
            formattedScore: AnalysisMetricFormatter.scoreText(summary.overallObservationStabilityScore),
            scoreScaleText: "/ 100",
            trend: summary.stabilityTrend,
            trendLabelKey: trendLabelKey,
            totalDistanceText: AnalysisMetricFormatter.unitTextOrDash(summary.totalDistanceKilometers, unit: "km"),
            activeSystemCount: summary.activeSystemCount,
            totalSampleCount: summary.totalSampleCount,
            totalAttentionTopicCount: summary.totalAttentionTopicCount,
            inspector: AnalysisCalculationInspectorPresentation.build(
                from: summary.evidence,
                definitions: definitions
            )
        )
    }

    /// 5 系統 Bento サマリーカード配列を構築します。
    ///
    /// 責務: スナップショット不在時も固定順 5 系統の空カード一覧を返し、`hasData && insufficientData` は拡張観察専用ラベルへ振り替えます。
    static func buildSystemCards(from summary: AnalysisHubSummaryResult?) -> [SystemCard] {
        guard let summary else {
            return AnalysisHubSystemKind.allCases
                .sorted { $0.displayOrder < $1.displayOrder }
                .map { kind in
                    SystemCard(
                        kind: kind,
                        titleKey: kind.titleKey,
                        symbolName: symbolName(for: kind),
                        hasData: false,
                        score: nil,
                        formattedScore: "--",
                        trend: .insufficientData,
                        trendLabelKey: AnalysisHubSummaryResult.StabilityTrend.insufficientData.localizationKey,
                        sampleCount: 0,
                        highlightSummaryKey: "analysis.hub.system.insufficient_data",
                        attentionTopicCount: 0,
                        weightPercentText: AnalysisMetricFormatter.percentText(0.0)
                    )
                }
        }
        return summary.systemCards.map { card in
            let isExtendedOnly = card.hasData && card.stabilityTrend == .insufficientData
            let trendLabelKey = isExtendedOnly
                ? extendedObservationOnlyKey
                : card.stabilityTrend.localizationKey
            let highlightKey = resolveCardHighlightSummaryKey(
                rawKey: card.highlightSummaryKey,
                isExtendedOnly: isExtendedOnly
            )
            return SystemCard(
                kind: card.kind,
                titleKey: card.kind.titleKey,
                symbolName: symbolName(for: card.kind),
                hasData: card.hasData,
                score: card.observationStabilityScore,
                formattedScore: AnalysisMetricFormatter.scoreText(card.observationStabilityScore),
                trend: card.stabilityTrend,
                trendLabelKey: trendLabelKey,
                sampleCount: card.sampleCount,
                highlightSummaryKey: highlightKey,
                attentionTopicCount: card.attentionTopicCount,
                weightPercentText: AnalysisMetricFormatter.percentText(card.weightUsed)
            )
        }
    }

    /// 系統カードの注目要約キーを決定します。
    ///
    /// 責務: 拡張観察のみ系統で「観測データ不足」が誤表示されるのを防ぎ、カスタムキー指定時は尊重します。
    private static func resolveCardHighlightSummaryKey(
        rawKey: String?,
        isExtendedOnly: Bool
    ) -> String {
        if isExtendedOnly {
            if let rawKey, !rawKey.isEmpty, rawKey != "analysis.hub.system.insufficient_data" {
                return rawKey
            }
            return extendedObservationOnlyKey
        }
        return rawKey ?? "analysis.hub.system.insufficient_data"
    }

    /// 代表 4 整備ケア目安サマリーを構築します。
    ///
    /// 責務: 設定目安までの単純差表示付きで最大 4 件の代表ケア項目を組み立てます。
    static func buildMaintenanceCare(
        from summary: AnalysisMaintenanceSummary?
    ) -> MaintenanceCareSummary {
        guard let summary else {
            return MaintenanceCareSummary(
                totalCareItemCount: 0,
                attentionCount: 0,
                items: [],
                emptyMessageKey: "analysis.hub.maintenance_care.empty"
            )
        }
        let items = AnalysisMaintenanceCarePresentation.representativeCareItems(from: summary, limit: 4)
        return MaintenanceCareSummary(
            totalCareItemCount: summary.careItemCount,
            attentionCount: summary.attentionCount,
            items: items,
            emptyMessageKey: items.isEmpty ? "analysis.hub.maintenance_care.empty" : nil
        )
    }

    /// 車両未選択や対象セッション 0 件時の空状態メッセージキーを決定します。
    ///
    /// 責務: ローディング・エラー・データあり時を除き適切な案内キーを返します。
    static func resolveEmptyStateKey(
        state: AnalysisWorkspaceState,
        snapshot: AnalysisWorkspaceSnapshot?
    ) -> String? {
        if state.selectedVehicleID == nil || state.phase == .idle {
            return "analysis.hub.empty.no_vehicle"
        }
        guard let snapshot else {
            return nil
        }
        if snapshot.totalVehicleSessionCount == 0 {
            return "analysis.hub.empty.no_sessions"
        }
        if snapshot.filteredSessionCount == 0 {
            return "analysis.hub.empty.filtered_empty"
        }
        return nil
    }
}
