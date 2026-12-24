import Foundation
import GRDB
import ZD8Domain

extension GRDBConnectionSessionRepository {
    /// 検証済みRaw転送Payloadを既存ローカル接続履歴へ取り込みます。
    ///
    /// 責務: 1件の検証済みRaw Payloadを同じ安定セッションIDへ冪等に再結合します。
    /// - Parameter transfer: CloudKitから取得した検証済み転送Payload。
    /// - Throws: セッション不在、アカウント不一致、順序欠損、またはSQLite書込み失敗。
    func importVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws {
        try restoreVerifiedTransfer(transfer)
    }

    /// CloudKitセッション概要をRaw Payloadなしでローカル履歴へ取り込みます。
    ///
    /// 責務: 1件の検証済み概要を車両競合解決および端末固有Raw状態を保持したセッション一覧へ反映します。
    /// - Parameter metadata: Raw Payloadを含まないセッション概要とManifest。
    /// - Throws: 既存内容との不一致、状態不正、またはSQLite書込み失敗。
    func importCloudMetadata(_ metadata: ConnectionSessionCloudMetadata) throws {
        try databaseQueue.write { database in
            let transferred = metadata.session
            guard transferred.endedAt != nil,
                  !transferred.accountIdentifier.isEmpty,
                  !metadata.manifestDigest.isEmpty else {
                throw ConnectionSessionRepositoryError.integrityConflict
            }
            if let existing = try fetchSessionWithRecord(transferred.id, database: database) {
                try importExistingCloudMetadata(
                    metadata,
                    existingSession: existing.session,
                    pendingPublish: existing.record.metadataPendingPublish,
                    database: database
                )
                return
            }
            try insertNewCloudMetadata(metadata, database: database)
        }
    }

    /// 明示要求されたセッションID検証済みRaw Payloadをローカルキャッシュへ復元します。
    ///
    /// 責務: 1件のオンデマンド転送を既存車両情報・取得証跡整合を保ちながらRaw子行として復元します。
    /// - Parameter transfer: CloudKitから取得した検証済みセッション転送。
    /// - Throws: アカウント不一致、順序欠損、またはSQLite書込み失敗。
    func restoreVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws {
        try databaseQueue.write { database in
            let package = transfer.package
            guard package.entries.enumerated().allSatisfy({ Int64($0.offset) == $0.element.sequence }),
                  let existing = try fetchSessionWithRecord(package.sessionID, database: database),
                  existing.session.accountIdentifier == package.accountIdentifier,
                  existing.session.endedAt != nil else {
                throw ConnectionSessionRepositoryError.integrityConflict
            }
            var restored = existing.session
            restored.rawLogSummary = restoredSummary(
                for: package,
                manifestDigest: transfer.manifestDigest,
                existing: existing.session.rawLogSummary
            )
            if package.entries.contains(where: { $0.pid > 255 || $0.header != nil || $0.service == 0x22 }) {
                restored.requiresExtendedPIDFormat = true
            }
            try ConnectionSessionRecord(
                session: restored,
                metadataPendingPublish: existing.record.metadataPendingPublish
            ).save(database)
            try replaceRawEntriesIfNeeded(package.entries, for: restored.id, database: database)
        }
    }

    /// 既存ローカルセッションへCloudKit概要を統合して保存します。
    ///
    /// 責務: 互換性・Digest検証、車両・メタデータ統合、再公開待ちフラグ引継ぎを1トランザクションで実施します。
    /// - Parameters:
    ///   - metadata: 取り込むCloudKit概要。
    ///   - existingSession: DBから復元済みのローカルセッション。
    ///   - pendingPublish: DBから読み出した既存の再公開待ちフラグ。
    ///   - database: 現在のSQLite書込み接続。
    /// - Throws: 互換性またはDigest矛盾時は `ConnectionSessionRepositoryError.integrityConflict`、SQLite失敗時はGRDBエラー。
    private func importExistingCloudMetadata(
        _ metadata: ConnectionSessionCloudMetadata,
        existingSession: ConnectionSession,
        pendingPublish: Bool,
        database: Database
    ) throws {
        let transferred = metadata.session
        guard GRDBConnectionSessionMetadataReconciler.areCompatibleArchivedMetadata(existingSession, transferred) else {
            throw ConnectionSessionRepositoryError.integrityConflict
        }
        if let digest = existingSession.rawLogSummary.manifestDigest,
           digest != metadata.manifestDigest,
           existingSession.rawLogSummary.cloudState == .uploaded {
            throw ConnectionSessionRepositoryError.integrityConflict
        }
        var reconciled = GRDBConnectionSessionMetadataReconciler.reconcile(
            existing: existingSession,
            transferred: transferred
        )
        reconciled.rawLogSummary.recordCount = transferred.rawLogSummary.recordCount
        reconciled.rawLogSummary.byteCount = transferred.rawLogSummary.byteCount
        reconciled.rawLogSummary.cloudState = .uploaded
        reconciled.rawLogSummary.manifestDigest = metadata.manifestDigest
        if reconciled.rawLogSummary.macImportReceipt?.manifestDigest != metadata.manifestDigest {
            reconciled.rawLogSummary.macImportReceipt = nil
        }
        try ConnectionSessionRecord(
            session: reconciled,
            metadataPendingPublish: pendingPublish
        ).save(database)
    }

    /// 未保存のCloudKit概要を新規セッションとして挿入します。
    ///
    /// 責務: 端末固有Raw状態を空/除去済みで初期化し、車両更新日時を保った新規行を挿入します。
    /// - Parameters:
    ///   - metadata: 挿入するCloudKit概要。
    ///   - database: 現在のSQLite書込み接続。
    /// - Throws: SQLite挿入失敗時のGRDBエラー。
    private func insertNewCloudMetadata(
        _ metadata: ConnectionSessionCloudMetadata,
        database: Database
    ) throws {
        var imported = metadata.session
        imported.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: imported.rawLogSummary.recordCount,
            byteCount: imported.rawLogSummary.byteCount,
            localState: imported.rawLogSummary.recordCount == 0 ? .empty : .removed,
            cloudState: .uploaded,
            manifestDigest: metadata.manifestDigest,
            macImportReceipt: nil,
            lastAccessedAt: nil
        )
        try ConnectionSessionRecord(session: imported, metadataPendingPublish: false).insert(database)
    }

    /// 復元後のRawログ概要を構築します。
    ///
    /// 責務: 転送Payloadの件数・容量と既存受領証・閲覧日時を引き継いだ概要を返します。
    /// - Parameters:
    ///   - package: 転送Raw Payload。
    ///   - manifestDigest: 転送ManifestのSHA-256。
    ///   - existing: 復元前のローカルRawログ概要。
    /// - Returns: 更新後のRawログ概要。
    private func restoredSummary(
        for package: ConnectionSessionTransferPackage,
        manifestDigest: String,
        existing: ConnectionSessionRawLogSummary
    ) -> ConnectionSessionRawLogSummary {
        ConnectionSessionRawLogSummary(
            recordCount: Int64(package.entries.count),
            byteCount: package.entries.reduce(0) { $0 + Int64($1.payload.count) },
            localState: package.entries.isEmpty ? .empty : .available,
            cloudState: .uploaded,
            manifestDigest: manifestDigest,
            macImportReceipt: existing.macImportReceipt?.manifestDigest == manifestDigest
                ? existing.macImportReceipt
                : nil,
            lastAccessedAt: existing.lastAccessedAt
        )
    }

    /// 既存Rawログと不一致な場合のみ取得batch整理を伴ってRaw子行を置換します。
    ///
    /// 責務: 完全一致時は削除を省略して取得証跡を保護し、置換時は事前batch削除により `ON DELETE CASCADE` 歯抜けを防止します。
    /// - Parameters:
    ///   - entries: 転送されたRawログ一覧。
    ///   - sessionID: 対象の接続セッションID。
    ///   - database: 現在のSQLite書込み接続。
    /// - Throws: 読戻し検証不一致時は `.integrityConflict`、SQLite操作失敗時はGRDBエラー。
    private func replaceRawEntriesIfNeeded(
        _ entries: [ConnectionSessionRawLogEntry],
        for sessionID: ConnectionSessionID,
        database: Database
    ) throws {
        let storedRecords = try rawLogRecords(for: sessionID, database: database)
        let storedEntries = storedRecords.compactMap { $0.makeDomainEntry() }
        if storedEntries.count == storedRecords.count,
           rawEntriesMatchPersistence(storedEntries, entries) {
            return
        }
        let key = sessionID.rawValue.uuidString.lowercased()
        try database.execute(
            sql: "DELETE FROM connection_session_acquisition_batches WHERE sessionID = ?",
            arguments: [key]
        )
        try ConnectionSessionRawLogRecord
            .filter(Column("sessionID") == key)
            .deleteAll(database)
        for entry in entries {
            try ConnectionSessionRawLogRecord(entry: entry, sessionID: sessionID).insert(database)
        }
        let readBackEntries = try rawLogRecords(for: sessionID, database: database)
            .compactMap { $0.makeDomainEntry() }
        guard rawEntriesMatchPersistence(readBackEntries, entries) else {
            throw ConnectionSessionRepositoryError.integrityConflict
        }
    }

    /// GRDB読み戻し結果が転送Rawログと永続化精度で一致するかを返します。
    ///
    /// 責務: 2つのRawログ配列を日時の1ミリ秒許容差とその他フィールドの完全一致で検証します。
    /// - Parameters:
    ///   - stored: GRDBから読み戻したRawログ。
    ///   - transferred: Digest検証済みPayloadのRawログ。
    /// - Returns: 件数、順序、Raw内容が一致し日時差が1ミリ秒以内なら `true`。
    private func rawEntriesMatchPersistence(
        _ stored: [ConnectionSessionRawLogEntry],
        _ transferred: [ConnectionSessionRawLogEntry]
    ) -> Bool {
        guard stored.count == transferred.count else { return false }
        return zip(stored, transferred).allSatisfy { storedEntry, transferredEntry in
            storedEntry.sequence == transferredEntry.sequence
                && GRDBConnectionSessionMetadataReconciler.datesMatchTransferPrecision(
                    storedEntry.observedAt,
                    transferredEntry.observedAt
                )
                && storedEntry.batchElapsedNanoseconds == transferredEntry.batchElapsedNanoseconds
                && storedEntry.service == transferredEntry.service
                && storedEntry.pid == transferredEntry.pid
                && storedEntry.header == transferredEntry.header
                && storedEntry.payload == transferredEntry.payload
        }
    }
}
