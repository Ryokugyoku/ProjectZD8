import Foundation
import ZD8Domain

/// 選択中の接続セッション群に対する各一括操作の実行可否と対象内訳を算出します。
struct ConnectionHistoryBatchActionAvailability: Equatable, Sendable {
    /// 一括操作が現在進行中かどうかを示します。
    let isBatchRunning: Bool
    /// 一括削除の対象となる終了済みセッション一覧です。
    let deletableSessions: [ConnectionSession]
    /// 一括iCloud送信の対象となる終了済みセッション一覧です。
    let uploadableSessions: [ConnectionSession]
    /// CloudKit保管証跡が確認済みで安全に容量解放できるセッション一覧です。
    let safeRawRemovalSessions: [ConnectionSession]
    /// CloudKit未保管のためデータ消失警告が必要な容量解放対象セッション一覧です。
    let warningRawRemovalSessions: [ConnectionSession]
    /// すべての容量解放対象セッション一覧（安全対象と警告対象の合計）です。
    let releasableRawSessions: [ConnectionSession]
    /// ユーザー操作による停止として確定できるセッション一覧です。
    let stopReviewableSessions: [ConnectionSession]
    /// 一括削除対象のRaw応答合計件数です。
    let totalDeletionRecordCount: Int64
    /// 一括削除対象のRaw Payload合計バイト数です。
    let totalDeletionByteCount: Int64
    /// 一括容量解放対象のRaw応答合計件数です。
    let totalRawRemovalRecordCount: Int64
    /// 一括容量解放対象のRaw Payload合計バイト数です。
    let totalRawRemovalByteCount: Int64

    /// まとめて削除を実行できるかを示します。
    var canDelete: Bool { !isBatchRunning && !deletableSessions.isEmpty }

    /// まとめてiCloud送信を実行できるかを示します。
    var canUpload: Bool { !isBatchRunning && !uploadableSessions.isEmpty }

    /// まとめて容量を解放を実行できるかを示します。
    var canReleaseRawCache: Bool { !isBatchRunning && !releasableRawSessions.isEmpty }

    /// まとめて正式データ扱いにする（停止確認）を実行できるかを示します。
    var canReviewStop: Bool { !isBatchRunning && !stopReviewableSessions.isEmpty }

    /// 安全に容量解放できるセッション件数を返します。
    var safeCount: Int { safeRawRemovalSessions.count }

    /// データ消失警告が必要な容量解放対象セッション件数を返します。
    var warningCount: Int { warningRawRemovalSessions.count }

    /// 選択済みセッション群から4種の一括操作可否と確認用集計値を構築します。
    ///
    /// 責務: 記録中セッションを防御的に除外した上で、削除・送信・容量解放（安全/警告分離）・停止確認の各対象を算出します。
    /// - Parameters:
    ///   - selectedSessions: 選択中の接続セッション一覧。
    ///   - pendingLocationTrackSessionIDs: 位置軌跡の送信または再送が必要なセッションID集合。
    ///   - isBatchRunning: 現在一括処理を実行中かどうか。
    init(
        selectedSessions: [ConnectionSession],
        pendingLocationTrackSessionIDs: Set<ConnectionSessionID> = [],
        isBatchRunning: Bool = false
    ) {
        self.isBatchRunning = isBatchRunning
        let eligibleSessions = selectedSessions.filter {
            $0.status != .connected && $0.endedAt != nil
        }
        let uploadPolicy = ConnectionHistorySessionActionPolicy()
        let removalPolicy = ConnectionSessionLocalRemovalPolicy()

        self.deletableSessions = eligibleSessions
        self.uploadableSessions = eligibleSessions.filter {
            uploadPolicy.isEligibleForUpload(
                $0,
                pendingLocationTrackSessionIDs: pendingLocationTrackSessionIDs
            )
        }
        self.safeRawRemovalSessions = eligibleSessions.filter {
            removalPolicy.decision(for: $0) == .safe
        }
        self.warningRawRemovalSessions = eligibleSessions.filter {
            removalPolicy.decision(for: $0) == .requiresDataLossWarning
        }
        self.releasableRawSessions = eligibleSessions.filter {
            removalPolicy.decision(for: $0) != .unavailable
        }
        self.stopReviewableSessions = eligibleSessions.filter(\.needsStopReview)
        self.totalDeletionRecordCount = Self.sumRecordCount(in: eligibleSessions)
        self.totalDeletionByteCount = Self.sumByteCount(in: eligibleSessions)
        self.totalRawRemovalRecordCount = Self.sumRecordCount(in: releasableRawSessions)
        self.totalRawRemovalByteCount = Self.sumByteCount(in: releasableRawSessions)
    }

    /// セッション一覧のRaw応答件数を非負で合算します。
    ///
    /// 責務: 確認ダイアログ表示用のRawレコード合計件数を安全に集計します。
    /// - Parameter sessions: 集計対象の接続セッション一覧。
    /// - Returns: 合計Raw応答件数。
    private static func sumRecordCount(in sessions: [ConnectionSession]) -> Int64 {
        sessions.reduce(0) { $0 + max(0, $1.rawLogSummary.recordCount) }
    }

    /// セッション一覧のRaw Payloadバイト数を非負で合算します。
    ///
    /// 責務: 確認ダイアログ表示用の合計データ容量を安全に集計します。
    /// - Parameter sessions: 集計対象の接続セッション一覧。
    /// - Returns: 合計バイト数。
    private static func sumByteCount(in sessions: [ConnectionSession]) -> Int64 {
        sessions.reduce(0) { $0 + max(0, $1.rawLogSummary.byteCount) }
    }
}
