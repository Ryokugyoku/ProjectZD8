import Foundation

/// 第 1 層「全体解析ハブ（#12）」の統合指標・同期カバレッジ・系統カード・算出根拠を算出する純粋ポリシーです。
nonisolated public struct AnalysisHubSummaryPolicy: Sendable {
    /// 安定傾向（`.stable`）と判定する観察安定指標の下限（0...100）です。
    public let stableScoreThreshold: Double

    /// ハブ統合ポリシーを初期化します。
    ///
    /// 責務: 全体観察安定指標の安定傾向しきい値を決定論的パラメータとして固定します。
    /// - Parameter stableScoreThreshold: `.stable` 判定の下限スコア（既定は `75.0`）。
    public init(stableScoreThreshold: Double = 75.0) {
        self.stableScoreThreshold = min(max(stableScoreThreshold, 0.0), 100.0)
    }

    /// 5 系統の独立サマリー入力とセッション同期状況から全体解析ハブ指標を算出します。
    ///
    /// 責務: データが存在する系統のみを加重平均して全体観察安定指標を求め、全系統データ不在時は `nil` とします。
    /// - Parameter inputs: 系統非依存のハブ入力値。
    /// - Returns: ハブ画面表示用の統合サマリーと算出根拠。
    public func summarize(_ inputs: AnalysisHubDomainInputs) -> AnalysisHubSummaryResult {
        let inputByKind = indexInputsByKind(inputs.systemInputs)
        let cards = AnalysisHubSystemKind.allCases
            .sorted { $0.displayOrder < $1.displayOrder }
            .map { buildCardSummary(for: $0, input: inputByKind[$0]) }

        let overallScore = computeWeightedScore(from: cards)
        let overallTrend = resolveTrend(score: overallScore, hasData: overallScore != nil)
        let syncCoverage = computeSyncCoverageRate(
            totalSessionCount: inputs.totalSessionCount,
            analyzedSessionCount: inputs.analyzedSessionCount
        )
        let activeCount = cards.filter(\.hasData).count
        let totalSamples = cards.reduce(0) { $0 + $1.sampleCount }
        let totalAttentionTopics = cards.reduce(0) { $0 + $1.attentionTopicCount }
        let distance = (inputs.totalDistanceKilometers.isFinite && inputs.totalDistanceKilometers >= 0)
            ? inputs.totalDistanceKilometers
            : 0.0

        let hasExtendedOnlyInput = inputByKind.values.contains { isExtendedOnlyActive($0) }
        let evidence = buildEvidence(
            inputs: inputs,
            cards: cards,
            activeSystemCount: activeCount,
            totalSampleCount: totalSamples,
            hasExtendedOnlyInput: hasExtendedOnlyInput
        )

        return AnalysisHubSummaryResult(
            overallObservationStabilityScore: overallScore,
            stabilityTrend: overallTrend,
            syncCoverageRate: syncCoverage,
            totalSessionCount: inputs.totalSessionCount,
            analyzedSessionCount: inputs.analyzedSessionCount,
            pendingDownloadSessionCount: inputs.pendingDownloadSessionCount,
            pendingDownloadEstimatedBytes: inputs.pendingDownloadEstimatedBytes,
            totalDistanceKilometers: distance,
            appliedWeatherFilter: inputs.appliedWeatherFilter,
            activeSystemCount: activeCount,
            totalSampleCount: totalSamples,
            maintenanceCareItemCount: inputs.maintenanceCareItemCount,
            maintenanceAttentionCount: inputs.maintenanceAttentionCount,
            totalAttentionTopicCount: totalAttentionTopics,
            systemCards: cards,
            evidence: evidence
        )
    }

    /// 系統入力配列を系統種別ごとの辞書へ正規化します。
    ///
    /// 責務: 重複系統入力がある場合も標準有効データ・拡張のみ有効データの順に優先して決定論的に 1 件へ集約します。
    private func indexInputsByKind(
        _ inputs: [AnalysisHubDomainInputs.SystemInput]
    ) -> [AnalysisHubSystemKind: AnalysisHubDomainInputs.SystemInput] {
        var indexed: [AnalysisHubSystemKind: AnalysisHubDomainInputs.SystemInput] = [:]
        for input in inputs {
            if let existing = indexed[input.kind] {
                if inputPriority(input) > inputPriority(existing) {
                    indexed[input.kind] = input
                }
            } else {
                indexed[input.kind] = input
            }
        }
        return indexed
    }

    /// 系統入力の重複集約における優先順位を返します（標準有効 `2` ＞ 拡張のみ有効 `1` ＞ 不在 `0`）。
    ///
    /// 責務: 同一系統の重複入力から最も情報量の高い有効入力を決定論的に選択します。
    private func inputPriority(_ input: AnalysisHubDomainInputs.SystemInput) -> Int {
        if input.hasData && !input.hasExtendedDataOnly {
            return 2
        }
        if isExtendedOnlyActive(input) {
            return 1
        }
        return 0
    }

    /// 標準 PID 不在かつ拡張 `verified` データのみを有効に保持する系統入力かを判定します。
    ///
    /// 責務: `extendedSampleCount > 0`、または `hasExtendedDataOnly` 指定かつ有効サンプル数が 1 件以上ある場合に拡張のみ有効とみなします。
    private func isExtendedOnlyActive(_ input: AnalysisHubDomainInputs.SystemInput) -> Bool {
        if input.extendedSampleCount > 0 && !input.hasData {
            return true
        }
        guard input.hasExtendedDataOnly else { return false }
        return input.extendedSampleCount > 0 || input.sampleCount > 0
    }

    /// 系統カードが「標準スコア未算出かつ拡張観察データあり」の状態かを判定します。
    ///
    /// 責務: `AnalysisHubSummaryResult.SystemCardSummary` の既存契約（`hasData == true && stabilityTrend == .insufficientData`）に基づき専用ラベル表示対象かを返します。
    /// - Parameter card: 判定対象の系統サマリーカード。
    /// - Returns: 観察データが存在し標準安定スコアが未算出であれば `true`。
    public static func isExtendedObservationOnly(_ card: AnalysisHubSummaryResult.SystemCardSummary) -> Bool {
        card.hasData && card.observationStabilityScore == nil && card.stabilityTrend == .insufficientData
    }

    /// 単一系統のカードサマリーを構築します。
    ///
    /// 責務: 標準 PID あり系統のスコア・重み計算を不変に保ちつつ、拡張データのみ系統はスコア `nil`・重み `0`・`hasData: true` として安全に構築します。
    private func buildCardSummary(
        for kind: AnalysisHubSystemKind,
        input: AnalysisHubDomainInputs.SystemInput?
    ) -> AnalysisHubSummaryResult.SystemCardSummary {
        guard let input else {
            return emptyCardSummary(for: kind, input: nil)
        }
        if isExtendedOnlyActive(input) {
            let extendedCount = input.extendedSampleCount > 0 ? input.extendedSampleCount : input.sampleCount
            return AnalysisHubSummaryResult.SystemCardSummary(
                kind: kind,
                hasData: true,
                observationStabilityScore: nil,
                stabilityTrend: resolveTrend(score: nil, hasData: true),
                sampleCount: extendedCount,
                weightUsed: 0.0,
                highlightSummaryKey: input.highlightSummaryKey,
                attentionTopicCount: input.attentionTopicCount
            )
        }
        guard input.hasData && !input.hasExtendedDataOnly else {
            return emptyCardSummary(for: kind, input: input)
        }
        let validScore = sanitizedScore(input.observationStabilityScore)
        let resolvedWeight = resolvedWeight(for: kind, explicitWeight: input.weight, hasScore: validScore != nil)
        let trend = resolveTrend(score: validScore, hasData: true)
        return AnalysisHubSummaryResult.SystemCardSummary(
            kind: kind,
            hasData: true,
            observationStabilityScore: validScore,
            stabilityTrend: trend,
            sampleCount: input.sampleCount + input.extendedSampleCount,
            weightUsed: resolvedWeight,
            highlightSummaryKey: input.highlightSummaryKey,
            attentionTopicCount: input.attentionTopicCount
        )
    }

    /// データ不在系統の空サマリーカードを生成します。
    ///
    /// 責務: 有効データを持たない系統に対してスコア `nil`・重み `0`・`.insufficientData` のカード値を返します。
    private func emptyCardSummary(
        for kind: AnalysisHubSystemKind,
        input: AnalysisHubDomainInputs.SystemInput?
    ) -> AnalysisHubSummaryResult.SystemCardSummary {
        AnalysisHubSummaryResult.SystemCardSummary(
            kind: kind,
            hasData: false,
            observationStabilityScore: nil,
            stabilityTrend: .insufficientData,
            sampleCount: input?.sampleCount ?? 0,
            weightUsed: 0.0,
            highlightSummaryKey: input?.highlightSummaryKey,
            attentionTopicCount: input?.attentionTopicCount ?? 0
        )
    }

    /// 有効データとスコアを持つ系統のみで加重平均スコアを算出します。
    ///
    /// 責務: 重み合計が 0 を超える場合のみ加重平均を返し、全系統データ不在時は `nil` を返します。
    private func computeWeightedScore(from cards: [AnalysisHubSummaryResult.SystemCardSummary]) -> Double? {
        var weightedSum = 0.0
        var totalWeight = 0.0
        for card in cards where card.hasData && card.weightUsed > 0 {
            guard let score = card.observationStabilityScore else { continue }
            weightedSum += score * card.weightUsed
            totalWeight += card.weightUsed
        }
        guard totalWeight > 0 else { return nil }
        return min(max(weightedSum / totalWeight, 0.0), 100.0)
    }

    /// 同期カバレッジ率（`0.0...1.0`）を算出します。
    ///
    /// 責務: 対象セッション数 0 件時は `0.0` を返し、解析済み件数が総数を上回る場合も `1.0` へクランプします。
    private func computeSyncCoverageRate(totalSessionCount: Int, analyzedSessionCount: Int) -> Double {
        guard totalSessionCount > 0 else { return 0.0 }
        let ratio = Double(analyzedSessionCount) / Double(totalSessionCount)
        return min(max(ratio, 0.0), 1.0)
    }

    /// 観察安定スコアから安定傾向ラベルを決定します。
    ///
    /// 責務: スコア不在時は `.insufficientData`、しきい値以上は `.stable`、未満は `.attentionRecommended` を返します。
    private func resolveTrend(
        score: Double?,
        hasData: Bool
    ) -> AnalysisHubSummaryResult.StabilityTrend {
        guard hasData, let score else {
            return .insufficientData
        }
        return score >= stableScoreThreshold ? .stable : .attentionRecommended
    }

    /// 入力スコアを `0...100` の有限値へ正規化します。
    ///
    /// 責務: `nil` または非有限値を `nil` として扱い、有限値は `0...100` に収めます。
    private func sanitizedScore(_ score: Double?) -> Double? {
        guard let score, score.isFinite else { return nil }
        return min(max(score, 0.0), 100.0)
    }

    /// 系統別の有効加重値を決定します。
    ///
    /// 責務: スコア不在時は重み 0、明示重みが有限非負ならその値、未指定時は既定重みを返します。
    private func resolvedWeight(
        for kind: AnalysisHubSystemKind,
        explicitWeight: Double?,
        hasScore: Bool
    ) -> Double {
        guard hasScore else { return 0.0 }
        if let explicitWeight, explicitWeight.isFinite, explicitWeight >= 0 {
            return explicitWeight
        }
        return kind.defaultWeight
    }

    /// ハブ統合指標用の `CalculationEvidenceDescriptor` を生成します。
    ///
    /// 責務: 集計に参画した系統数・天候フィルタ・加重平均式・参考しきい値・限界事項を記述します。
    private func buildEvidence(
        inputs: AnalysisHubDomainInputs,
        cards: [AnalysisHubSummaryResult.SystemCardSummary],
        activeSystemCount: Int,
        totalSampleCount: Int,
        hasExtendedOnlyInput: Bool
    ) -> CalculationEvidenceDescriptor {
        let activeNames = cards.filter(\.hasData).map { $0.kind.rawValue }.joined(separator: ", ")
        let activeLabel = activeNames.isEmpty ? "none" : activeNames
        var limitations = [
            "データ未取得（非対応 PID または未ダウンロード）の系統は加重平均の母数から除外されます。",
            "本指標は取得済み走行ログに対する客観的な観察安定指標であり、単体部品の良否や交換時期を断定するものではありません。",
        ]
        if hasExtendedOnlyInput {
            limitations.append("標準安定指標の算出対象 PID が未取得で拡張観察データのみ保持する系統は、観察件数へ含めつつ加重平均の母数から除外されます。")
        }
        return CalculationEvidenceDescriptor(
            title: "analysis.hub.overall_stability.title",
            usedPIDs: [],
            usedWeatherMetrics: weatherMetrics(for: inputs.appliedWeatherFilter),
            extractionConditions: [
                "対象セッション: \(inputs.analyzedSessionCount) / \(inputs.totalSessionCount) 件（フィルタ: \(inputs.appliedWeatherFilter.rawValue)）",
                "集計参画系統（\(activeSystemCount) / \(AnalysisHubSystemKind.allCases.count)）: \(activeLabel)",
            ],
            formulaExpression: "Score_hub = sum(Score_i * W_i) / sum(W_i) (active systems only)",
            referenceThresholds: [
                .init(label: "安定傾向目安", valueText: ">= \(Int(stableScoreThreshold)) / 100"),
                .init(label: "既定重み配分", valueText: "25 / 20 / 20 / 20 / 15 %"),
            ],
            sampleCount: totalSampleCount,
            limitations: limitations
        )
    }

    /// 適用中の共通天候フィルタが参照する気象項目集合を返します。
    ///
    /// 責務: `ⓘ` インスペクターへフィルタで使用した WeatherKit 項目を正確に開示します。
    private func weatherMetrics(for filter: AnalysisWeatherFilter) -> [AnalysisWeatherMetricKind] {
        switch filter {
        case .all:
            []
        case .dryAndClear, .rainOrWet:
            [.precipitationIntensityMillimetersPerHour, .humidityRatio, .windSpeedMetersPerSecond, .conditionCode]
        case .strongWind:
            [.windSpeedMetersPerSecond]
        case .lowTemperature, .highTemperature:
            [.temperatureCelsius]
        }
    }
}
