import Foundation
import ZD8Domain

/// 車両コンディション・性能総括画面向けの iOS / macOS 共通表示データを構築する純粋プレゼンテーションモデルです。
nonisolated struct VehicleConditionSummaryPresentation: Equatable, Sendable {
    /// ヘッダーカード向けの車両分類・カバレッジ・参照世代・信頼度サマリーです。
    nonisolated struct HeaderSummary: Equatable, Sendable {
        /// パワートレイン一般分類のローカライズキーです。
        let powertrainKey: String
        /// エネルギー源一覧のローカライズキー配列です。
        let energySourceKeys: [String]
        /// モデル年です（未設定時は `nil`）。
        let modelYear: Int?
        /// 解析対象となった有効セッション数です。
        let analyzedSessionCount: Int
        /// 入力された対象車両の全セッション総数です。
        let totalSessionCount: Int
        /// 全系統で有効観測されたユニーク PID 数です。
        let observedPIDCount: Int
        /// 5 系統合計の基準期待 PID 数です。
        let baselineExpectedPIDCount: Int
        /// 値域外・非有限として除外されたサンプル合計件数です。
        let excludedOutOfRangeCount: Int
        /// 全体のカバレッジ充足状態です。
        let overallCoverageStatus: CoverageStatus
        /// 全体カバレッジ状態のローカライズキーです。
        let coverageBadgeKey: String
        /// 過去参照として使用したセッション数（参照世代数）です。
        let referenceSessionCount: Int
        /// 比較に必要な最小参照セッション数です。
        let minimumReferenceSessionCount: Int
        /// 参照世代・比較成立状況を表すローカライズメッセージです。
        let referenceGenerationMessage: VehicleConditionLocalizedMessage
        /// スコアと独立したデータ信頼度（0.0〜1.0）です。
        let dataConfidence: Double
        /// データ信頼度区分を表すローカライズキーです。
        let confidenceBadgeKey: String
        /// ローカル Raw 未保持により母数外となったセッション件数です。
        let locallyMissingSessionCount: Int
        /// ローカル未保持セッション注記メッセージです（0 件時は `nil`）。
        let locallyMissingNotice: VehicleConditionLocalizedMessage?
    }

    /// 過去傾向比較サマリーカード向けの純粋表示データです。
    nonisolated struct ComparisonSummary: Equatable, Sendable {
        /// 比較状態（`.compared` / `.insufficientData`）です。
        let status: VehicleTelemetryTrendComparison.Status
        /// 比較状態のローカライズキーです。
        let statusKey: String
        /// `.insufficientData` 時の透明説明メッセージです（比較成立時は `nil`）。
        let insufficientDataMessage: VehicleConditionLocalizedMessage?
        /// 非隠蔽総合変化スコアです（比較不能時は `nil`）。
        let overallChangeScore: Double?
        /// 全体の乖離継続性区分です。
        let persistence: VehicleTelemetryTrendComparison.Persistence
        /// 継続性区分のローカライズキーです。
        let persistenceKey: String
        /// 除外件数・中断セッション・重整備等の透明注記メッセージ一覧です。
        let notes: [VehicleConditionLocalizedMessage]
        /// 値域外サンプル除外注記メッセージです（0 件時は `nil`）。
        let excludedOutOfRangeMessage: VehicleConditionLocalizedMessage?
    }

    /// 直近整備イベント参考表示の 1 行モデルです（自由記述は保持しません）。
    nonisolated struct MaintenanceItem: Equatable, Sendable {
        /// 整備実施日時です。
        let performedAt: Date
        /// 基準日時からの経過日数です。
        let daysSincePerformed: Int
        /// 整備時点の走行距離（km）です。
        let odometerKilometers: Double?
        /// 軽整備／重整備区分のローカライズキーです。
        let kindKey: String
        /// 構造化作業種別一覧のローカライズキー配列です。
        let workTypeKeys: [String]
        /// 外装損傷の記録かを示します。
        let isDamageReport: Bool
    }

    /// ヘッダー表示データです。
    let header: HeaderSummary
    /// 環境条件フィルタと 1〜2 行環境サマリーです。
    let environmentSummary: VehicleConditionEnvironmentSummary
    /// 過去傾向比較サマリーと透明注記です。
    let comparisonSummary: ComparisonSummary
    /// 横断トレンドチャート用データです。
    let trendChart: VehicleConditionTrendChartData
    /// 固定順の動的 5 系統折りたたみセクション一覧です。
    let systemSections: [VehicleConditionSystemSection]
    /// 自由記述を含まない直近整備イベント参考一覧です。
    let maintenanceItems: [MaintenanceItem]

    /// `VehiclePerformanceProfile` から iOS / macOS 共通の表示モデル一式を構築します。
    ///
    /// 責務: 5 系統行・チャート・環境 1〜2 行要約・カバレッジ/参照世代/未保持注記のキーを純粋に組み立てます。
    /// - Parameter profile: 統合済みの車両総括プロファイル。
    /// - Returns: 画面描画用の純粋プレゼンテーションデータ。
    static func build(from profile: VehiclePerformanceProfile) -> VehicleConditionSummaryPresentation {
        let header = buildHeader(from: profile)
        let environmentSummary = VehicleConditionEnvironmentSummary.build(
            from: profile.environmentAggregate,
            selectedFilter: profile.appliedFilter
        )
        let comparisonSummary = buildComparisonSummary(from: profile)
        let trendChart = VehicleConditionTrendChartData.build(from: profile.trendComparison)
        let systemSections = VehicleConditionSystemSection.buildAll(from: profile)
        let maintenanceItems = profile.recentMaintenanceEvents.map(makeMaintenanceItem(from:))

        return VehicleConditionSummaryPresentation(
            header: header,
            environmentSummary: environmentSummary,
            comparisonSummary: comparisonSummary,
            trendChart: trendChart,
            systemSections: systemSections,
            maintenanceItems: maintenanceItems
        )
    }

    /// データ信頼度（0.0〜1.0）に対応する表示バッジキーを返します。
    ///
    /// 責務: 連続値信頼度を 3 段階の透明ラベルキーへ変換します。
    static func confidenceBadgeKey(for confidence: Double) -> String {
        guard confidence.isFinite else { return "analysis.condition.confidence.low" }
        if confidence >= 0.75 {
            return "analysis.condition.confidence.high"
        }
        if confidence >= 0.40 {
            return "analysis.condition.confidence.moderate"
        }
        return "analysis.condition.confidence.low"
    }

    /// AI 要約が利用できない理由に対応するローカライズキーを返します。
    ///
    /// 責務: フォールバック理由の列挙値から画面表示用キーを返します。
    static func narrativeUnavailableKey(for reason: SessionAnalysisNarrativeUnavailableReason) -> String {
        reason.localizationKey
    }

    /// ヘッダー表示用サマリーを構築します。
    ///
    /// 責務: 車両区分・カバレッジ・参照世代・信頼度・ローカル未保持注記を集約します。
    private static func buildHeader(from profile: VehiclePerformanceProfile) -> HeaderSummary {
        let coverage = profile.overallCoverage
        let comparison = profile.trendComparison
        let referenceMessage = makeReferenceGenerationMessage(comparison: comparison, analyzedCount: profile.analyzedSessionCount)
        let locallyMissingCount = profile.excludedRemovedRawSessionCount
        let locallyMissingNotice: VehicleConditionLocalizedMessage? = locallyMissingCount > 0
            ? VehicleConditionLocalizedMessage(
                key: "analysis.condition.notice.removed_raw_excluded",
                arguments: [.int(locallyMissingCount)]
            )
            : nil

        return HeaderSummary(
            powertrainKey: "garage.powertrain.\(profile.powertrain.rawValue)",
            energySourceKeys: profile.energySources.map { "analysis.condition.energy_source.\($0.rawValue)" },
            modelYear: profile.modelYear,
            analyzedSessionCount: profile.analyzedSessionCount,
            totalSessionCount: profile.totalSessionCount,
            observedPIDCount: coverage.observedPIDCount,
            baselineExpectedPIDCount: coverage.baselineExpectedPIDCount,
            excludedOutOfRangeCount: coverage.excludedOutOfRangeCount,
            overallCoverageStatus: coverage.status,
            coverageBadgeKey: coverage.status.localizationKey,
            referenceSessionCount: comparison.referenceSessionCount,
            minimumReferenceSessionCount: comparison.minimumReferenceSessionCount,
            referenceGenerationMessage: referenceMessage,
            dataConfidence: comparison.dataConfidence,
            confidenceBadgeKey: confidenceBadgeKey(for: comparison.dataConfidence),
            locallyMissingSessionCount: locallyMissingCount,
            locallyMissingNotice: locallyMissingNotice
        )
    }

    /// 過去傾向比較サマリーを構築します。
    ///
    /// 責務: `.insufficientData` 明示メッセージ・継続性キー・透明注記一覧を整形します。
    private static func buildComparisonSummary(from profile: VehiclePerformanceProfile) -> ComparisonSummary {
        let comparison = profile.trendComparison
        let statusKey = comparison.status == .compared
            ? "analysis.condition.comparison.status.compared"
            : "analysis.condition.comparison.status.insufficient_data"
        let insufficientMessage: VehicleConditionLocalizedMessage? = comparison.status == .insufficientData
            ? VehicleConditionLocalizedMessage(
                key: "analysis.condition.comparison.insufficient_detail",
                arguments: [
                    .int(comparison.referenceSessionCount),
                    .int(comparison.minimumReferenceSessionCount)
                ]
            )
            : nil
        let outOfRangeCount = profile.overallCoverage.excludedOutOfRangeCount
        let outOfRangeMessage: VehicleConditionLocalizedMessage? = outOfRangeCount > 0
            ? VehicleConditionLocalizedMessage(
                key: "analysis.condition.notice.out_of_range_excluded",
                arguments: [.int(outOfRangeCount)]
            )
            : nil

        return ComparisonSummary(
            status: comparison.status,
            statusKey: statusKey,
            insufficientDataMessage: insufficientMessage,
            overallChangeScore: comparison.overallChangeScore,
            persistence: comparison.persistence,
            persistenceKey: VehicleConditionSystemSection.persistenceLocalizationKey(for: comparison.persistence),
            notes: profile.referenceNotes.map(makeNoteMessage(from:)),
            excludedOutOfRangeMessage: outOfRangeMessage
        )
    }

    /// 参照世代・比較成立状況のメッセージを構築します。
    ///
    /// 責務: 比較成立時と参照不足時で異なるローカライズキーと件数引数を生成します。
    private static func makeReferenceGenerationMessage(
        comparison: VehicleTelemetryTrendComparison,
        analyzedCount: Int
    ) -> VehicleConditionLocalizedMessage {
        if comparison.status == .compared {
            return VehicleConditionLocalizedMessage(
                key: "analysis.condition.reference.compared",
                arguments: [.int(comparison.referenceSessionCount), .int(analyzedCount)]
            )
        }
        return VehicleConditionLocalizedMessage(
            key: "analysis.condition.reference.insufficient",
            arguments: [
                .int(comparison.referenceSessionCount),
                .int(comparison.minimumReferenceSessionCount)
            ]
        )
    }

    /// ドメイン層の構造化注記をローカライズメッセージへ変換します。
    ///
    /// 責務: 除外件数・中断セッション・参照不足・重整備の 5 種注記を漏れなくキー化します。
    private static func makeNoteMessage(from note: VehiclePerformanceProfile.ReferenceNote) -> VehicleConditionLocalizedMessage {
        switch note {
        case let .incompleteSessionsExcluded(count):
            VehicleConditionLocalizedMessage(
                key: "analysis.condition.notice.incomplete_excluded",
                arguments: [.int(count)]
            )
        case let .removedRawSessionsExcluded(count):
            VehicleConditionLocalizedMessage(
                key: "analysis.condition.notice.removed_raw_excluded",
                arguments: [.int(count)]
            )
        case let .interruptedSessionsIncluded(count):
            VehicleConditionLocalizedMessage(
                key: "analysis.condition.notice.interrupted_included",
                arguments: [.int(count)]
            )
        case let .insufficientReferenceSessions(current, required):
            VehicleConditionLocalizedMessage(
                key: "analysis.condition.notice.insufficient_reference",
                arguments: [.int(current), .int(required)]
            )
        case let .recentHeavyMaintenanceRecorded(daysAgo):
            VehicleConditionLocalizedMessage(
                key: "analysis.condition.notice.recent_heavy_maintenance",
                arguments: [.int(daysAgo)]
            )
        }
    }

    /// 安全整備要約を画面表示用の整備参考行へ変換します。
    ///
    /// 責務: 構造化整備区分・作業種別キー・日時・距離のみを保持した表示項目を生成します。
    private static func makeMaintenanceItem(
        from summary: VehiclePerformanceProfile.SafeMaintenanceSummary
    ) -> MaintenanceItem {
        MaintenanceItem(
            performedAt: summary.performedAt,
            daysSincePerformed: summary.daysSincePerformed,
            odometerKilometers: summary.odometerKilometers,
            kindKey: "analysis.condition.maintenance.kind.\(summary.kind.rawValue)",
            workTypeKeys: summary.workTypes.map(workTypeKey(for:)),
            isDamageReport: summary.isDamageReport
        )
    }

    /// 作業種別に対応する固定ローカライズキーを返します。
    ///
    /// 責務: `nonisolated` 文脈から安全に `MaintenanceWorkType` の表示キーを解決します。
    private static func workTypeKey(for workType: MaintenanceWorkType) -> String {
        switch workType {
        case .periodicReplacement: "maintenance.work_type.periodic_replacement"
        case .inspection: "maintenance.work_type.inspection"
        case .partReplacement: "maintenance.work_type.part_replacement"
        case .unitSwap: "maintenance.work_type.unit_swap"
        case .overhaul: "maintenance.work_type.overhaul"
        case .installation: "maintenance.work_type.installation"
        case .troubleshooting: "maintenance.work_type.troubleshooting"
        }
    }
}
