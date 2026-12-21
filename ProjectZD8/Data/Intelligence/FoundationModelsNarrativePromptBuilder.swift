import Foundation
import ZD8Domain

/// Layer 2 入力 DTO から `FoundationModels` 用の安全制約指示文と PII 非包含プロンプトを組み立てるビルダーです。
nonisolated enum FoundationModelsNarrativePromptBuilder {
    /// 生成モデルに課す安全制約・禁止表現・ID 遵守のシステム指示文を組み立てます。
    ///
    /// 責務: 数値創作・故障断定・修理処方・健康度(%)・残存寿命予測の禁止と実在 `eventID` 限定ルールを指示します。
    /// - Parameters:
    ///   - locale: 応答言語の基準とするロケール。
    ///   - allowJumpSuggestions: `jumpSuggestions` の出力を許可するか。
    /// - Returns: `LanguageModelSession` へ渡す指示文。
    static func makeInstructions(for locale: Locale, allowJumpSuggestions: Bool) -> String {
        let jumpRule = allowJumpSuggestions
            ? "jumpSuggestions の eventID は入力の highlightEvents に実在する eventID だけを完全一致で選択すること。"
            : "車両総括では jumpSuggestions を必ず空配列にすること。"
        return [
            "あなたは車両テレメトリ観察結果の客観的な要約アシスタントです。出力言語ロケール: \(locale.identifier)。",
            "提示された数値・統計・カバレッジ・時刻・構造化区分のみを参照し、新たな数値・時刻・事実を創作しないこと。",
            "故障の断定、異常なし/異常ありの断定、部品交換や修理の処方、残存寿命予測、健康スコア(%)、「健全なベースライン」という表現は一切出力しないこと。",
            "未取得・データ不足の系統や指標がある場合はその透明性を保ち、推定値で補完しないこと。",
            jumpRule
        ].joined(separator: "\n")
    }

    /// 単一セッション入力から個人情報・生座標を一切含まないプロンプト文字列を組み立てます。
    ///
    /// 責務: 車両一般分類・走行時間距離・カバレッジ・統計・注目イベント・環境数値要約のみをテキスト化します。
    /// - Parameter input: 安全化された単一セッション観察入力。
    /// - Returns: 生成モデルへ渡すプロンプト本文。
    static func makeSessionPrompt(from input: SessionAnalysisNarrativeInput) -> String {
        var lines: [String] = [
            "対象: 単一走行セッション観察",
            "車両分類: \(input.vehicleClassificationLabel)",
            "走行タイプキー: \(input.drivingTypeKey)",
            "継続時間(分): \(input.durationMinutes)"
        ]
        if let distance = input.distanceKilometers {
            lines.append(String(format: "走行距離(km): %.2f", distance))
        }
        lines.append(formatCoverage(input.coverageSummary))
        lines.append(contentsOf: formatSystemFacts(input.systemFacts))
        lines.append(contentsOf: formatHighlightEvents(input.highlightEvents))
        if let environment = input.environmentHeadline {
            lines.append(formatEnvironment(environment))
        }
        return lines.joined(separator: "\n")
    }

    /// 車両総括入力から個人情報・自由記述を一切含まないプロンプト文字列を組み立てます。
    ///
    /// 責務: 車両一般分類・フィルタ・セッション件数・系統傾向・環境数値要約・構造化整備要約のみをテキスト化します。
    /// - Parameter input: 安全化された車両総括観察入力。
    /// - Returns: 生成モデルへ渡すプロンプト本文。
    static func makeVehiclePrompt(from input: VehicleConditionNarrativeInput) -> String {
        var lines: [String] = [
            "対象: 車両コンディション・性能総括",
            "車両分類: \(input.vehicleClassificationLabel)",
            "環境フィルタ: \(input.environmentFilter.rawValue)",
            "評価有効セッション数: \(input.evaluatedSessionCount)",
            "ローカルRaw未保持除外セッション数: \(input.locallyMissingSessionCount)",
            "全体継続性: \(input.overallPersistence.rawValue)",
            String(format: "データ信頼度: %.2f", input.dataConfidence)
        ]
        if let score = input.overallChangeScore {
            lines.append(String(format: "総合変化指標: %.2f", score))
        }
        lines.append(formatCoverage(input.coverageSummary))
        lines.append(contentsOf: formatSystemTrends(input.systemTrends))
        if let environment = input.environmentHeadline {
            lines.append(formatEnvironment(environment))
        }
        lines.append(contentsOf: formatMaintenanceEvents(input.recentMaintenanceEvents))
        return lines.joined(separator: "\n")
    }

    /// カバレッジ要約を 1 行以上のテキストへ整形します。
    ///
    /// 責務: 5 系統別の取得 PID 数・サンプル数・充足状態を欠落なくプロンプトへ反映します。
    private static func formatCoverage(_ coverage: NarrativeCoverageSummary) -> String {
        let systemDetails = coverage.systems.map { item in
            "\(item.system.rawValue):\(item.observedPIDCount)/\(item.baselineExpectedPIDCount)(\(item.status.rawValue),samples=\(item.totalSampleCount))"
        }.joined(separator: ", ")
        return "PIDカバレッジ[\(coverage.overallStatus.rawValue)] \(coverage.observedPIDCount)/\(coverage.baselineExpectedPIDCount): \(systemDetails)"
    }

    /// 単一セッションの系統指標統計列をテキスト行配列へ整形します。
    ///
    /// 責務: 中央値・p95・最大値と単位・乖離方向を読み取りやすい行へ変換します。
    private static func formatSystemFacts(_ facts: [NarrativeSystemFact]) -> [String] {
        guard !facts.isEmpty else {
            return ["主要指標統計: なし"]
        }
        return ["主要指標統計:"] + facts.map { fact in
            let stats = String(
                format: "median=%.2f, p95=%.2f, max=%.2f %@",
                fact.median,
                fact.p95,
                fact.maximum,
                fact.unit
            )
            let direction = fact.deviationDirection.map { ", deviation=\($0.rawValue)" } ?? ""
            return "- [\(fact.system.rawValue)] \(fact.pidLabel): \(stats)\(direction)"
        }
    }

    /// 注目イベント列をテキスト行配列へ整形します。
    ///
    /// 責務: 実測時刻（ISO8601）と `eventID` を明記し、ジャンプ先候補をモデルへ提示します。
    private static func formatHighlightEvents(_ events: [NarrativeHighlightFact]) -> [String] {
        guard !events.isEmpty else {
            return ["highlightEvents: なし"]
        }
        return ["highlightEvents:"] + events.map { event in
            let timestamp = event.observedAt.formatted(.iso8601)
            let valueText = String(format: "%.2f %@", event.value, event.unit)
            return "- eventID=\(event.eventID) | time=\(timestamp) | \(event.label) | \(valueText)"
        }
    }

    /// 車両総括の 5 系統トレンド列をテキスト行配列へ整形します。
    ///
    /// 責務: 系統ごとの代表統計・比較状態・乖離方向・継続性をプロンプトへ出力します。
    private static func formatSystemTrends(_ trends: [NarrativeSystemTrend]) -> [String] {
        guard !trends.isEmpty else {
            return ["系統トレンド: なし"]
        }
        return ["系統トレンド:"] + trends.map { trend in
            let metricText = formatRepresentativeMetric(trend)
            let deviationText = trend.maxAbsoluteDeviation.map { String(format: "%.2f", $0) } ?? "n/a"
            return "- [\(trend.system.rawValue)] status=\(trend.comparisonStatus.rawValue), "
                + "dir=\(trend.deviationDirection.rawValue), persistence=\(trend.persistence.rawValue), "
                + "maxDev=\(deviationText)\(metricText)"
        }
    }

    /// 系統トレンド内の代表指標統計文字列を生成します。
    ///
    /// 責務: 代表指標が取得できている場合のみ統計値を整形して付加します。
    private static func formatRepresentativeMetric(_ trend: NarrativeSystemTrend) -> String {
        guard let label = trend.representativeMetricLabel else {
            return ""
        }
        let unit = trend.representativeUnit ?? ""
        let medianText = trend.representativeMedian.map { String(format: "%.2f", $0) } ?? "n/a"
        let p95Text = trend.representativeP95.map { String(format: "%.2f", $0) } ?? "n/a"
        let maxText = trend.representativeMaximum.map { String(format: "%.2f", $0) } ?? "n/a"
        return ", metric=\(label)(median=\(medianText), p95=\(p95Text), max=\(maxText) \(unit))"
    }

    /// 環境数値要約を 1 行のテキストへ整形します。
    ///
    /// 責務: 位置情報を含まない平均気温・降雨有無・最大風速だけを記述します。
    private static func formatEnvironment(_ environment: NarrativeEnvironmentHeadline) -> String {
        let temp = environment.averageTemperatureCelsius.map { String(format: "%.1fC", $0) } ?? "n/a"
        let wind = environment.maxWindSpeedMetersPerSecond.map { String(format: "%.1fm/s", $0) } ?? "n/a"
        let countText = environment.availableSessionCount.map { ", sessions=\($0)" } ?? ""
        return "環境数値要約: avgTemp=\(temp), hasRain=\(environment.hasRain), maxWind=\(wind)\(countText)"
    }

    /// 直近整備の構造化要約列をテキスト行配列へ整形します。
    ///
    /// 責務: 自由記述を含まない整備区分・構造化作業種別・経過日数・距離のみを出力します。
    private static func formatMaintenanceEvents(_ events: [NarrativeMaintenanceSummary]) -> [String] {
        guard !events.isEmpty else {
            return ["直近整備参考: なし"]
        }
        return ["直近整備参考:"] + events.map { event in
            let works = event.workTypes.map(\.rawValue).joined(separator: ",")
            let distance = event.odometerKilometers.map { String(format: "%.0fkm", $0) } ?? "n/a"
            return "- kind=\(event.kind.rawValue), works=[\(works)], damage=\(event.isDamageReport), "
                + "daysAgo=\(event.daysSincePerformed), odometer=\(distance)"
        }
    }
}
