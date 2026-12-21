import Foundation

/// 未デコードOBD応答を接続セッション単位で永続化します(読み出し・転送状態・転送からの復元・端末内の削除)。
///
/// 記録中のRawの追記は取得チャンク(`ConnectionSessionAcquisitionChunkRepository`)が担います。
@MainActor
public protocol ConnectionSessionRawLogRepository {
    /// セッション内のRaw応答を記録順で返します。
    ///
    /// 責務: 1件のセッションIDに属する未デコード応答を順序付きで復元します。
    /// - Parameter sessionID: 読み込む接続セッションID。
    /// - Returns: `sequence`昇順のRawログ。
    /// - Throws: 永続化済みログを読み込めない場合の保存先エラー。
    func entries(for sessionID: ConnectionSessionID) throws -> [ConnectionSessionRawLogEntry]

    /// セッション内のRaw応答件数を返します。
    ///
    /// 責務: 1件のセッションIDに属するRawログ総件数を復元します。
    /// - Parameter sessionID: 件数を取得する接続セッションID。
    /// - Returns: 保存済みRawログ件数。
    /// - Throws: 永続化済みログ件数を読み込めない場合の保存先エラー。
    func entryCount(for sessionID: ConnectionSessionID) throws -> Int

    /// セッション内のRaw応答を指定順序より後から上限件数まで返します。
    ///
    /// 責務: 1件のセッションRawログを記録順カーソルで分割して復元します。
    /// - Parameters:
    ///   - sessionID: 読み込む接続セッションID。
    ///   - sequence: 直前に読み込んだ記録順序。先頭ページでは `nil`。
    ///   - limit: 1回で返す最大件数。
    /// - Returns: `sequence`昇順で指定上限以下のRawログ。
    /// - Throws: 永続化済みログを読み込めない場合の保存先エラー。
    func entries(
        for sessionID: ConnectionSessionID,
        after sequence: Int64?,
        limit: Int
    ) throws -> [ConnectionSessionRawLogEntry]

    /// セッション内の指定PID集合に一致するRaw応答を、指定順序より後から上限件数まで返します。
    ///
    /// 責務: 走行KPI集計など特定PIDだけが必要な処理向けに、対象PIDへ絞り込んだ記録順カーソル読取を提供します。
    /// - Parameters:
    ///   - sessionID: 読み込む接続セッションID。
    ///   - requests: 抽出対象のOBD Service/PID集合。
    ///   - sequence: 直前に読み込んだ記録順序。先頭ページでは `nil`。
    ///   - limit: 1回で返す最大件数。
    /// - Returns: `sequence`昇順で指定PIDに一致する上限以下のRawログ。
    /// - Throws: 永続化済みログを読み込めない場合の保存先エラー。
    func entries(
        for sessionID: ConnectionSessionID,
        matching requests: Set<OBDPIDRequest>,
        after sequence: Int64?,
        limit: Int
    ) throws -> [ConnectionSessionRawLogEntry]

    /// 車両に属する全セッションのRaw応答を時系列で返します。
    ///
    /// 責務: 1件のアカウントと車両IDに属する未デコード応答をセッション境界付きで復元します。
    /// - Parameters:
    ///   - vehicleID: 学習抽出対象の登録車両ID。
    ///   - accountIdentifier: 車両とセッションを所有するAppleアカウント識別子。
    /// - Returns: セッション開始日時、セッションID、`sequence` の安定順で並ぶRawログ。
    /// - Throws: 永続化済みログを読み込めない場合の保存先エラー。
    func entries(
        for vehicleID: VehicleID,
        accountIdentifier: String
    ) throws -> [VehicleConnectionSessionRawLogEntry]

    /// CloudKitへの保存結果をセッションへ記録します。
    ///
    /// 責務: 1件のセッションを指定ManifestでCloudKit保存済みへ遷移させます。
    /// - Parameters:
    ///   - sessionID: 更新する接続セッションID。
    ///   - manifestDigest: 保存済みAssetバイトのSHA-256。
    /// - Throws: セッション更新を完了できない場合の保存先エラー。
    func markCloudUploaded(sessionID: ConnectionSessionID, manifestDigest: String) throws

    /// CloudKit転送失敗を再試行可能状態として記録します。
    ///
    /// 責務: 1件のセッションをCloudKit転送失敗状態へ遷移させます。
    /// - Parameter sessionID: 更新する接続セッションID。
    /// - Throws: セッション更新を完了できない場合の保存先エラー。
    func markCloudUploadFailed(sessionID: ConnectionSessionID) throws

    /// Mac取込受領証をセッションへ保存します。
    ///
    /// 責務: 1件のMac受領証を対応するセッションManifestへ関連付けます。
    /// - Parameters:
    ///   - receipt: Macが発行した永続取込受領証。
    ///   - sessionID: 更新する接続セッションID。
    /// - Throws: セッション更新を完了できない場合の保存先エラー。
    func markMacImported(_ receipt: ConnectionSessionMacImportReceipt, sessionID: ConnectionSessionID) throws

    /// 検証済みRaw転送Payloadを既存セッションへ冪等に取り込みます。
    ///
    /// 責務: 1件の検証済みRaw Payloadを同じ安定セッションIDのRawログへ復元します。
    /// - Parameter transfer: CloudKitから取得した検証済み転送Payload。
    /// - Throws: セッション不在、所有者不一致、制約違反、または永続化失敗。
    func importVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws

    /// 検証済みセッション概要をRaw Payloadなしで取り込みます。
    ///
    /// 責務: 1件のCloudKit概要をローカル一覧表示用セッションへ反映します。
    /// - Parameter metadata: Raw Payloadを含まない検証対象セッション概要。
    /// - Throws: 既存内容との不一致または永続化失敗。
    func importCloudMetadata(_ metadata: ConnectionSessionCloudMetadata) throws

    /// 明示要求された検証済みRaw Payloadを既存セッションへ復元します。
    ///
    /// 責務: 1件のオンデマンド転送を同じ安定セッションIDのローカルRawキャッシュへ復元します。
    /// - Parameter transfer: CloudKitから取得した検証済み転送Payload。
    /// - Throws: セッション不在、所有者不一致、制約違反、または永続化失敗。
    func restoreVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws

    /// Rawログの最終閲覧日時を現在端末だけへ記録します。
    ///
    /// 責務: 1件のローカルRawキャッシュへ最終閲覧日時を関連付けます。
    /// - Parameters:
    ///   - date: 閲覧可能状態へした日時。
    ///   - sessionID: 更新する接続セッションID。
    /// - Throws: セッション不在、Raw不在、または永続化失敗。
    func markRawLogAccessed(at date: Date, sessionID: ConnectionSessionID) throws

    /// セッション概要を残して現在端末のRaw応答だけを除去します。
    ///
    /// 責務: 1件の終了済みセッションから端末内RawログPayloadだけを削除します。
    /// - Parameter sessionID: ローカルPayloadを除去するセッションID。
    /// - Throws: セッション状態不正または永続化失敗。
    func removeLocalEntries(for sessionID: ConnectionSessionID) throws

    /// 後付け車両変更など、CloudKitへ再公開が必要なセッションID集合を返します。
    ///
    /// 責務: 指定アカウントでローカルメタデータの再公開待ちフラグが立っているセッションIDを収集します。
    /// - Parameter accountIdentifier: 取得対象のAppleアカウント識別子。
    /// - Returns: メタデータ再公開待ちの接続セッションID集合。
    /// - Throws: 永続化情報の読取に失敗した場合の保存先エラー。
    func pendingMetadataPublishSessionIDs(for accountIdentifier: String) throws -> Set<ConnectionSessionID>

    /// 車両更新日時・停止確認結果・走行KPI算出日時が一致する場合のみ、メタデータ再公開待ちフラグを解除します。
    ///
    /// 責務: 公開開始時の `vehicleUpdatedAt`・`stopReviewDecision`・`drivingKPI?.computedAt` と現在値がすべて一致する
    /// セッションだけ再公開待ちフラグを原子的に解除します。
    /// - Parameters:
    ///   - sessionID: 解除対象の接続セッションID。
    ///   - expectedVehicleUpdatedAt: 公開処理開始時点で参照していた車両更新日時。
    ///   - expectedStopReviewDecision: 公開処理開始時点で参照していた停止確認結果。
    ///   - expectedDrivingKPIComputedAt: 公開処理開始時点で参照していた走行KPI算出日時。
    /// - Throws: 永続化情報の更新に失敗した場合の保存先エラー。
    func clearMetadataPendingPublish(
        sessionID: ConnectionSessionID,
        expectedVehicleUpdatedAt: Date?,
        expectedStopReviewDecision: ConnectionSessionStopReviewDecision?,
        expectedDrivingKPIComputedAt: Date?
    ) throws
}

/// 既存のRawログRepository実装へ新しいキャッシュ操作の互換動作を提供します。
@MainActor
extension ConnectionSessionRawLogRepository {
    /// 互換実装では概要取込を変更なしで受け付けます。
    ///
    /// 責務: 既存テスト実装の概要取込要求を副作用なしで満たします。
    /// - Parameter metadata: 使用しないセッション概要。
    public func importCloudMetadata(_ metadata: ConnectionSessionCloudMetadata) throws {}

    /// 互換実装では従来の検証済み転送取込を使用します。
    ///
    /// 責務: オンデマンドRaw復元要求を既存の転送取込能力へ委譲します。
    /// - Parameter transfer: 復元する検証済み転送Payload。
    /// - Throws: 既存転送取込に失敗した場合のエラー。
    public func restoreVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws {
        try importVerifiedTransfer(transfer)
    }

    /// 互換実装では閲覧日時記録を変更なしで受け付けます。
    ///
    /// 責務: 既存テスト実装の閲覧日時更新要求を副作用なしで満たします。
    /// - Parameters:
    ///   - date: 使用しない閲覧日時。
    ///   - sessionID: 使用しないセッションID。
    public func markRawLogAccessed(at date: Date, sessionID: ConnectionSessionID) throws {}

    /// 互換実装ではメタデータ再公開待ちセッションを空集合として返します。
    ///
    /// 責務: 既存テスト実装の再公開待ち照会要求を副作用なしで満たします。
    /// - Parameter accountIdentifier: 使用しないAppleアカウント識別子。
    /// - Returns: 常に空集合。
    public func pendingMetadataPublishSessionIDs(for accountIdentifier: String) throws -> Set<ConnectionSessionID> {
        []
    }

    /// 互換実装ではメタデータ再公開待ちフラグの解除を変更なしで受け付けます。
    ///
    /// 責務: 既存テスト実装の再公開待ち解除要求を副作用なしで満たします。
    /// - Parameters:
    ///   - sessionID: 使用しないセッションID。
    ///   - expectedVehicleUpdatedAt: 使用しない車両更新日時。
    ///   - expectedStopReviewDecision: 使用しない停止確認結果。
    ///   - expectedDrivingKPIComputedAt: 使用しない走行KPI算出日時。
    public func clearMetadataPendingPublish(
        sessionID: ConnectionSessionID,
        expectedVehicleUpdatedAt: Date?,
        expectedStopReviewDecision: ConnectionSessionStopReviewDecision?,
        expectedDrivingKPIComputedAt: Date?
    ) throws {}

    /// KPI算出日時指定なしの旧3引数呼出を安全側（`expectedDrivingKPIComputedAt: nil`）で4引数契約へ橋渡しします。
    ///
    /// 責務: 公開中に完了した走行KPIの `metadataPendingPublish` を誤って解除しないよう安全側へ委譲します。
    /// - Parameters:
    ///   - sessionID: 解除対象の接続セッションID。
    ///   - expectedVehicleUpdatedAt: 公開処理開始時点で参照していた車両更新日時。
    ///   - expectedStopReviewDecision: 公開処理開始時点で参照していた停止確認結果。
    /// - Throws: 永続化情報の更新に失敗した場合の保存先エラー。
    public func clearMetadataPendingPublish(
        sessionID: ConnectionSessionID,
        expectedVehicleUpdatedAt: Date?,
        expectedStopReviewDecision: ConnectionSessionStopReviewDecision?
    ) throws {
        try clearMetadataPendingPublish(
            sessionID: sessionID,
            expectedVehicleUpdatedAt: expectedVehicleUpdatedAt,
            expectedStopReviewDecision: expectedStopReviewDecision,
            expectedDrivingKPIComputedAt: nil
        )
    }

    /// 停止確認指定なしの旧2引数呼出を安全側（`expectedStopReviewDecision: nil`）で3引数契約へ橋渡しします。
    ///
    /// 責務: 旧呼び出し元が `.userInitiated` の再公開待ちフラグを誤って解除しないよう安全側へ委譲します。
    /// - Parameters:
    ///   - sessionID: 解除対象の接続セッションID。
    ///   - expectedVehicleUpdatedAt: 公開処理開始時点で参照していた車両更新日時。
    /// - Throws: 永続化情報の更新に失敗した場合の保存先エラー。
    public func clearMetadataPendingPublish(
        sessionID: ConnectionSessionID,
        expectedVehicleUpdatedAt: Date?
    ) throws {
        try clearMetadataPendingPublish(
            sessionID: sessionID,
            expectedVehicleUpdatedAt: expectedVehicleUpdatedAt,
            expectedStopReviewDecision: nil
        )
    }
}


/// ページ読取を専用実装しないリポジトリへ互換動作を提供します。
@MainActor
extension ConnectionSessionRawLogRepository {
    /// 全件読取結果からRawログ件数を返します。
    ///
    /// 責務: 既存の全件読取能力をRawログ件数へ変換します。
    /// - Parameter sessionID: 件数を取得する接続セッションID。
    /// - Returns: 保存済みRawログ件数。
    /// - Throws: 全件読取に失敗した場合の保存先エラー。
    public func entryCount(for sessionID: ConnectionSessionID) throws -> Int {
        try entries(for: sessionID).count
    }

    /// 全件読取結果へ記録順カーソルと上限を適用します。
    ///
    /// 責務: 既存の全件読取能力を互換的な1ページのRawログへ変換します。
    /// - Parameters:
    ///   - sessionID: 読み込む接続セッションID。
    ///   - sequence: 直前に読み込んだ記録順序。先頭ページでは `nil`。
    ///   - limit: 1回で返す最大件数。
    /// - Returns: `sequence`昇順で指定上限以下のRawログ。
    /// - Throws: 全件読取に失敗した場合の保存先エラー。
    public func entries(
        for sessionID: ConnectionSessionID,
        after sequence: Int64?,
        limit: Int
    ) throws -> [ConnectionSessionRawLogEntry] {
        let lowerBound = sequence ?? -1
        return Array(
            try entries(for: sessionID)
                .sorted { $0.sequence < $1.sequence }
                .lazy
                .filter { $0.sequence > lowerBound }
                .prefix(max(0, limit))
        )
    }

    /// 既存のページング読取を順次走査し、指定PID集合に一致するエントリだけを収集します。
    ///
    /// 責務: PID絞り込み専用クエリを持たない実装向けに、読み落としなく指定PIDエントリだけをページング返却します。
    /// - Parameters:
    ///   - sessionID: 読み込む接続セッションID。
    ///   - requests: 抽出対象のOBD Service/PID集合。
    ///   - sequence: 直前に読み込んだ記録順序。先頭ページでは `nil`。
    ///   - limit: 1回で返す最大件数。
    /// - Returns: `sequence`昇順で指定PIDに一致する上限以下のRawログ。
    /// - Throws: ページング読取に失敗した場合の保存先エラー。
    public func entries(
        for sessionID: ConnectionSessionID,
        matching requests: Set<OBDPIDRequest>,
        after sequence: Int64?,
        limit: Int
    ) throws -> [ConnectionSessionRawLogEntry] {
        guard !requests.isEmpty, limit > 0 else { return [] }
        var collected: [ConnectionSessionRawLogEntry] = []
        var cursor = sequence
        while collected.count < limit {
            let batch = try entries(for: sessionID, after: cursor, limit: limit)
            guard let lastSequence = batch.last?.sequence else { break }
            for entry in batch where requests.contains(OBDPIDRequest(service: entry.service, pid: entry.pid)) {
                collected.append(entry)
                if collected.count == limit {
                    break
                }
            }
            if batch.count < limit || lastSequence == cursor {
                break
            }
            cursor = lastSequence
        }
        return collected
    }
}
