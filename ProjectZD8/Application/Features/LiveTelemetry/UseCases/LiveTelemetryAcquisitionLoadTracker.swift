import Foundation
import ZD8Domain

/// 取得ループ中に完了バッチの経過時間・件数・PID構成をインメモリ積算し、終了時の負荷要約を即時算出します。
///
/// 永続化を待たずに Live Activity 終了表示へ同期反映するため、現在世代の計測実績だけを軽量に保持します。
nonisolated struct LiveTelemetryAcquisitionLoadTracker: Sendable {
    /// 誤報防止4条件ガード付きの評価ポリシーです。
    private let summaryPolicy: AcquisitionLoadSummaryPolicy
    /// 各PIDの実効ポーリング階層を判定するポリシーです。
    private let pollingPolicy: OBDPIDPollingPolicy
    /// 完了バッチ群から積算した有効計測経過時間（秒）です。
    private(set) var validElapsedSeconds: Double = 0
    /// 正常完了したバッチ件数です。
    private(set) var completedBatchCount: Int = 0
    /// 取得対象に拡張CANヘッダー付きPIDが含まれるかどうかです。
    private(set) var hasExtendedHeaderPID: Bool = false
    /// 有効収集PID総数です。
    private(set) var activePIDCount: Int = 0
    /// 高頻度（`.high`）PID件数です。
    private(set) var highFrequencyPIDCount: Int = 0

    /// ポリシーを固定して空の積算器を生成します。
    ///
    /// 責務: 取得負荷のインメモリ積算に用いる評価ポリシーとポーリングポリシーを初期化します。
    /// - Parameters:
    ///   - summaryPolicy: 負荷評価と誤報防止4条件判定のポリシー。
    ///   - pollingPolicy: 高頻度PID件数を数えるためのポーリングポリシー。
    init(
        summaryPolicy: AcquisitionLoadSummaryPolicy = .init(),
        pollingPolicy: OBDPIDPollingPolicy = .init()
    ) {
        self.summaryPolicy = summaryPolicy
        self.pollingPolicy = pollingPolicy
    }

    /// 新しい取得セッション開始時に統計を初期化し、開始時のPID構成を登録します。
    ///
    /// 責務: 前世代の経過時間と完了バッチ件数を0へ戻し、初期定義一覧からPID構成指標を算出します。
    /// - Parameter definitions: セッション開始時に準備された取得対象定義一覧。
    mutating func reset(definitions: [OBDPIDDefinition]) {
        validElapsedSeconds = 0
        completedBatchCount = 0
        updateConfiguration(definitions: definitions)
    }

    /// 初回周回で確定した取得対象定義に応じてPID構成指標を更新します。
    ///
    /// 責務: 拡張ヘッダー有無・有効収集総数・高頻度PID件数を最新の実取得対象から再算出します。
    /// - Parameter definitions: 初回正応答で確定した取得対象定義一覧。
    mutating func updateConfiguration(definitions: [OBDPIDDefinition]) {
        activePIDCount = definitions.count
        hasExtendedHeaderPID = definitions.contains { $0.header != nil }
        highFrequencyPIDCount = definitions.filter { pollingPolicy.effectiveTier(for: $0) == .high }.count
    }

    /// 正常完了した1周回分の経過時間を積算します。
    ///
    /// 責務: 周回開始・完了の時刻差から非負の有効経過時間を加算し、完了バッチ件数を1増やします。
    /// - Parameters:
    ///   - startedAt: 周回開始日時。
    ///   - completedAt: 周回完了日時。
    mutating func recordCompletedRound(startedAt: Date, completedAt: Date) {
        let elapsed = max(0.0, completedAt.timeIntervalSince(startedAt))
        guard elapsed.isFinite else { return }
        validElapsedSeconds += elapsed
        completedBatchCount += 1
    }

    /// 現時点までの積算値とPID構成から負荷サマリーを算出します。
    ///
    /// 責務: インメモリ統計を `AcquisitionLoadSummaryPolicy` へ渡し、誤報防止ガード付きの要約を返します。
    /// - Returns: 現時点の `ConnectionSessionAcquisitionLoadSummary`。
    func makeSummary() -> ConnectionSessionAcquisitionLoadSummary {
        summaryPolicy.evaluate(
            validElapsedSeconds: validElapsedSeconds,
            completedBatchCount: completedBatchCount,
            hasExtendedHeaderPID: hasExtendedHeaderPID,
            activePIDCount: activePIDCount,
            highFrequencyPIDCount: highFrequencyPIDCount
        )
    }
}
