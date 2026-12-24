import Foundation
import ZD8Domain

/// 第 1 層「全体解析ハブ（#12）」の iOS / macOS 共通表示データを構築する純粋プレゼンテーションモデルです。
nonisolated struct AnalysisHubPresentation: Equatable, Sendable {
    /// 車両切替セレクターの 1 項目です。
    nonisolated struct VehicleOption: Equatable, Identifiable, Sendable {
        /// 車両識別子です。
        let id: VehicleID
        /// 車両名称です（VIN 等の個人識別子は露出しません）。
        let name: String
        /// 入力済みエンジン型式です。未入力時は `nil`。
        let engineModel: String?
        /// 現在選択中かを示します。
        let isSelected: Bool
    }

    /// 期間フィルタ選択肢の 1 項目です。
    nonisolated struct PeriodOption: Equatable, Identifiable, Sendable {
        /// 期間フィルタ値です。
        let value: AnalysisPeriodFilter
        /// 表示用ローカライズキーです。
        let titleKey: String
        /// 現在選択中かを示します。
        let isSelected: Bool
        /// `Identifiable` 用識別子です。
        var id: AnalysisPeriodFilter { value }
    }

    /// 共通天候フィルタ選択肢の 1 項目です。
    nonisolated struct WeatherOption: Equatable, Identifiable, Sendable {
        /// 天候フィルタ値です。
        let value: AnalysisWeatherFilter
        /// 表示用ローカライズキーです。
        let titleKey: String
        /// 現在選択中かを示します。
        let isSelected: Bool
        /// `Identifiable` 用識別子です。
        var id: AnalysisWeatherFilter { value }
    }

    /// 一括ダウンロード開始前に表示する確認アラート内容です。
    nonisolated struct BatchDownloadConfirmationAlert: Equatable, Sendable {
        /// 対象車両 ID です。
        let vehicleID: VehicleID
        /// ダウンロード対象セッション件数です。
        let targetSessionCount: Int
        /// 推定合計容量（バイト）です。
        let totalEstimatedBytes: Int64
        /// フォーマット済み推定容量文字列です。
        let formattedEstimatedSize: String
        /// アラートタイトルのローカライズキーです。
        let titleKey: String
        /// アラート本文のローカライズキーです。
        let messageKey: String
        /// 実行確定ボタンのローカライズキーです。
        let confirmButtonKey: String
        /// キャンセルボタンのローカライズキーです。
        let cancelButtonKey: String
        /// 日本語の確認メッセージ（件数・推定容量埋め込み済み）です。
        let messageTextJA: String
        /// 英語の確認メッセージ（件数・推定容量埋め込み済み）です。
        let messageTextEN: String
    }

    /// 一括ダウンロードバナーの表示段階とボタン・進捗状態です。
    nonisolated struct BatchDownloadBanner: Equatable, Sendable {
        /// バナーの表示状態種別です。
        nonisolated enum Mode: Equatable, Sendable {
            /// 表示不要です（車両未選択または対象セッション 0 件で待機中）。
            case hidden
            /// 全対象セッションがローカルに揃っています。
            case upToDate
            /// 未ダウンロードセッションが存在し一括ダウンロード可能です。
            case availableToDownload
            /// 対象件数・推定容量を見積り中です。
            case estimating
            /// 1 セッション排他区間で順次ダウンロード中です。
            case downloading(overallFraction: Double, completedCount: Int, totalCount: Int, failedCount: Int)
            /// すべての一括ダウンロード処理が完了しました。
            case completed(restoredCount: Int, skippedCount: Int)
            /// 一部セッションが失敗し、再試行可能な状態です。
            case partialFailure(restoredCount: Int, failedCount: Int, remainingCount: Int)
            /// 一括ダウンロード開始または終了処理が失敗しました。
            case failed
        }

        /// バナー表示モードです。
        let mode: Mode
        /// 対象セッション総数です。
        let totalSessionCount: Int
        /// ローカル解析済みセッション数です。
        let analyzedSessionCount: Int
        /// 未ダウンロードセッション残件数です。
        let pendingDownloadCount: Int
        /// 未ダウンロード推定合計容量（バイト）です。
        let pendingEstimatedBytes: Int64
        /// 整形済み推定合計容量文字列です。
        let formattedEstimatedSize: String
        /// 同期カバレッジ率（0.0...1.0）です。
        let syncCoverageRate: Double
        /// 同期カバレッジ率の百分率表示文字列です。
        let syncCoveragePercentText: String
        /// バナー見出しのローカライズキーです。
        let titleKey: String
        /// バナー補足説明のローカライズキーです。
        let detailKey: String
        /// 一括ダウンロードボタンを表示するかを示します。
        let shouldShowDownloadButton: Bool
        /// キャンセルボタンを表示するかを示します。
        let shouldShowCancelButton: Bool
        /// 再試行ボタンを表示するかを示します。
        let shouldShowRetryButton: Bool
        /// エラーバナーのローカライズキーです（エラーなし時は `nil`）。
        let failureKey: String?
        /// ユーザー確認待ちの確認アラートです（非表示時は `nil`）。
        let confirmationAlert: BatchDownloadConfirmationAlert?
    }

    /// 共通期間・天候・気象補正フィルタの表示状態です。
    nonisolated struct FilterState: Equatable, Sendable {
        /// 選択中の期間フィルタです。
        let selectedPeriod: AnalysisPeriodFilter
        /// 期間フィルタ選択肢一覧です。
        let periodOptions: [PeriodOption]
        /// 選択中の天候フィルタです。
        let selectedWeather: AnalysisWeatherFilter
        /// 天候フィルタ選択肢一覧です。
        let weatherOptions: [WeatherOption]
        /// 湿り空気密度による LTFT 気象補正の有効状態です。
        let isWeatherCorrectionEnabled: Bool
        /// フィルタ一致セッション件数です。
        let filteredSessionCount: Int
        /// 車両全セッション件数です。
        let totalVehicleSessionCount: Int
        /// 天候環境データが揃った一致セッション件数です。
        let weatherMatchedSessionCount: Int
        /// 平均外気温の整形文字列です（未取得時は `nil`）。
        let averageTemperatureText: String?
        /// 最大風速の整形文字列です（未取得時は `nil`）。
        let maxWindSpeedText: String?
        /// 代表天気アイコンの SF Symbols 名です（未取得時は `nil`）。
        let dominantConditionSymbolName: String?
    }

    /// ハブ最上部の観察安定指標カード用表示データです。
    nonisolated struct OverallStabilitySummary: Equatable, Sendable {
        /// 指標タイトルのローカライズキーです。
        let titleKey: String
        /// 観察安定指標（0...100、全系統不在時は `nil`）です。
        let score: Double?
        /// スコア文字列（例: `"92"` または `"--"`）です。
        let formattedScore: String
        /// スケール表記（`"/ 100"`）です。
        let scoreScaleText: String
        /// 安定傾向区分です。
        let trend: AnalysisHubSummaryResult.StabilityTrend
        /// 安定傾向ラベルのローカライズキーです。
        let trendLabelKey: String
        /// 累計走行距離の整形文字列です。
        let totalDistanceText: String
        /// 有効データが存在する系統数（0...5）です。
        let activeSystemCount: Int
        /// 全系統合算の実測サンプル数です。
        let totalSampleCount: Int
        /// 全系統合算の注目・確認目安トピック件数です。
        let totalAttentionTopicCount: Int
        /// `ⓘ` 算出根拠インスペクター用プリミティブ表示モデルです。
        let inspector: AnalysisCalculationInspectorPresentation?
    }

    /// Bento グリッドに並べる 5 系統サマリーカード 1 枚分の表示データです。
    nonisolated struct SystemCard: Equatable, Identifiable, Sendable {
        /// 対象系統種別です。
        let kind: AnalysisHubSystemKind
        /// タイトルのローカライズキーです。
        let titleKey: String
        /// 系統アイコンの SF Symbol 名です。
        let symbolName: String
        /// 有効観測データが存在するかを示します。
        let hasData: Bool
        /// 系統別の観察安定指標（0...100）です。
        let score: Double?
        /// 整形済みスコア文字列です。
        let formattedScore: String
        /// 系統別の安定傾向区分です。
        let trend: AnalysisHubSummaryResult.StabilityTrend
        /// 安定傾向ラベルのローカライズキーです。
        let trendLabelKey: String
        /// 実測サンプル数です。
        let sampleCount: Int
        /// 注目トピック要約のローカライズキーです。
        let highlightSummaryKey: String
        /// 注目・確認目安トピック件数です。
        let attentionTopicCount: Int
        /// 全体指標への実適用重みパーセント表記です。
        let weightPercentText: String
        /// `Identifiable` 用識別子です。
        var id: AnalysisHubSystemKind { kind }
    }

    /// ハブ下部の代表 4 整備ケア目安サマリーです。
    nonisolated struct MaintenanceCareSummary: Equatable, Sendable {
        /// ケア目安総数です。
        let totalCareItemCount: Int
        /// 設定目安に接近・超過している確認目安件数です。
        let attentionCount: Int
        /// 表示用の代表項目（最大 4 件）です。
        let items: [AnalysisMaintenanceCarePresentation.CareItem]
        /// ケア項目 0 件時の空状態ローカライズキーです。
        let emptyMessageKey: String?
    }

    /// ワークスペース読込段階です。
    let phase: AnalysisWorkspaceState.Phase
    /// 選択中車両識別子です。
    let selectedVehicleID: VehicleID?
    /// 選択中車両の名称です（未選択時は空文字）。
    let vehicleName: String
    /// 入力済みエンジン型式です（未入力・未選択時は `nil` として非表示）。
    let engineModelDisplay: String?
    /// 選択可能な車両一覧です。
    let vehicleOptions: [VehicleOption]
    /// 初回読込中かを示します。
    let isLoading: Bool
    /// 既存表示を保ったまま裏で再集計中かを示します。
    let isRefreshing: Bool
    /// 有効スナップショットが構築済みかを示します。
    let hasSnapshot: Bool
    /// データ読込失敗時のエラーローカライズキーです。
    let failureKey: String?
    /// データ未取得時の空状態メッセージキーです。
    let emptyStateKey: String?
    /// 一括ダウンロードバナーおよび確認アラート表示状態です。
    let batchDownloadBanner: BatchDownloadBanner
    /// 共通フィルタ表示状態です。
    let filterState: FilterState
    /// 全体観察安定指標ヘッダーです。
    let overallStability: OverallStabilitySummary
    /// 表示順固定の 5 系統 Bento カード一覧です。
    let systemCards: [SystemCard]
    /// 代表 4 整備ケア目安リストです。
    let maintenanceCare: MaintenanceCareSummary

    /// `AnalysisWorkspaceState` から第 1 層全体解析ハブの純粋表示データを構築します。
    ///
    /// 責務: 一括 DL バナー/確認アラート・観察安定指標・5 系統 Bento カード・代表 4 整備ケア・共通フィルタ状態を一貫生成します。
    /// - Parameter state: 解析ワークスペースの現在状態。
    /// - Returns: ハブ画面描画用の純粋プレゼンテーションモデル。
    static func build(from state: AnalysisWorkspaceState) -> AnalysisHubPresentation {
        let snapshot = state.snapshot
        let engineModel = normalizedNonEmpty(state.vehicleProfile?.engineModel)
        let vehicleOptions = state.availableVehicles.map { profile in
            VehicleOption(
                id: profile.id,
                name: profile.name,
                engineModel: normalizedNonEmpty(profile.engineModel),
                isSelected: profile.id == state.selectedVehicleID
            )
        }
        let banner = buildBatchDownloadBanner(from: state, snapshot: snapshot)
        let filterState = buildFilterState(from: state.filter, snapshot: snapshot)
        let overall = buildOverallStability(
            from: snapshot?.hubSummary,
            definitions: snapshot?.resolvedDefinitions ?? [:]
        )
        let cards = buildSystemCards(from: snapshot?.hubSummary)
        let care = buildMaintenanceCare(from: snapshot?.maintenanceSummary)
        let emptyKey = resolveEmptyStateKey(state: state, snapshot: snapshot)

        return AnalysisHubPresentation(
            phase: state.phase,
            selectedVehicleID: state.selectedVehicleID,
            vehicleName: state.vehicleProfile?.name ?? "",
            engineModelDisplay: engineModel,
            vehicleOptions: vehicleOptions,
            isLoading: state.phase == .loading,
            isRefreshing: state.isRefreshing,
            hasSnapshot: snapshot != nil,
            failureKey: state.failureKey,
            emptyStateKey: emptyKey,
            batchDownloadBanner: banner,
            filterState: filterState,
            overallStability: overall,
            systemCards: cards,
            maintenanceCare: care
        )
    }

    /// 系統識別子に対応する SF Symbols 名を返します。
    ///
    /// 責務: ハブ Bento カードと詳細ヘッダーで統一された系統アイコンを提供します。
    static func symbolName(for kind: AnalysisHubSystemKind) -> String {
        switch kind {
        case .engine: "engine.combustion"
        case .thermalManagement: "thermometer.medium"
        case .drivetrain: "gearshape.2"
        case .drivingBehavior: "road.lanes"
        case .electrical: "bolt.car"
        }
    }

    /// 前後空白を除去し空文字を `nil` へ正規化します。
    ///
    /// 責務: 未入力エンジン型式を確実に非表示判定できるよう正規化します。
    private static func normalizedNonEmpty(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
