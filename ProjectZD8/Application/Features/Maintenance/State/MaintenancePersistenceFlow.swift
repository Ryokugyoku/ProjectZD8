import Foundation
import ZD8Domain

/// 整備記録のローカル読込・保存・削除・CloudKit 同期の非同期実行結果を表現して仲介します。
@MainActor
struct MaintenancePersistenceFlow {
    /// ローカル整備記録の初期読込結果です。
    enum LoadOutcome {
        /// 表示可能な非削除記録を取得しました。
        case loaded([MaintenanceRecord])
        /// タスクがキャンセルされました。
        case cancelled
        /// 読込に失敗しました。
        case failed
    }

    /// CloudKit 双方向同期の実行結果です。
    enum SyncOutcome {
        /// 同期が完了し最新の表示用記録を取得しました。
        case synchronized([MaintenanceRecord])
        /// タスクがキャンセルされました。
        case cancelled
        /// 同期に失敗しました。ローカルの代替一覧を保持します。
        case failed(fallback: [MaintenanceRecord])
    }

    /// 保存または削除墓石永続化の実行結果です。
    enum MutationOutcome {
        /// ローカル保存が完了しました。読込めた場合は最新の表示用ローカル一覧と保存済み記録を保持します。
        case saved(localRecords: [MaintenanceRecord]?, savedRecord: MaintenanceRecord)
        /// タスクがキャンセルされました。
        case cancelled
        /// 永続化に失敗しました。
        case failed
    }

    /// 端末内の整備記録保存先です。
    let repository: any MaintenanceRecordRepository
    /// GRDB と CloudKit を双方向統合するユースケースです。
    let synchronize: SynchronizeMaintenanceRecordsUseCase

    /// ローカル保存先から削除墓石を除く整備記録を読み込みます。
    ///
    /// 責務: キャンセルとエラーを結果型へ変換し、オフライン表示用の一覧を返します。
    /// - Parameter accountIdentifier: 対象アカウント識別子。
    /// - Returns: 読込結果。
    func loadLocalRecords(for accountIdentifier: String) async -> LoadOutcome {
        do {
            let localRecords = try await repository.records(for: accountIdentifier)
            return .loaded(Self.visible(localRecords))
        } catch is CancellationError {
            return .cancelled
        } catch {
            return .failed
        }
    }

    /// ローカルと CloudKit の双方向同期を実行し、失敗時はローカル読込結果へフォールバックします。
    ///
    /// 責務: 同期の成功・キャンセル・失敗を明確な結果型へ写像します。
    /// - Parameter accountIdentifier: 対象アカウント識別子。
    /// - Returns: 同期結果。
    func synchronizeRecords(for accountIdentifier: String) async -> SyncOutcome {
        do {
            let synchronized = try await synchronize.execute(accountIdentifier: accountIdentifier)
            return .synchronized(synchronized)
        } catch is CancellationError {
            return .cancelled
        } catch {
            let fallback = (try? await repository.records(for: accountIdentifier)) ?? []
            return .failed(fallback: Self.visible(fallback))
        }
    }

    /// 編集ドラフトを Domain 整備記録としてローカル保存します。
    ///
    /// 責務: ドラフトの永続化結果（成功・キャンセル・失敗）を返します。
    /// - Parameters:
    ///   - draft: 保存対象の編集ドラフト。
    ///   - accountIdentifier: 所有アカウント識別子。
    ///   - updatedAt: 設定する更新日時。
    /// - Returns: 保存結果。
    func saveDraft(
        _ draft: MaintenanceEditorDraft,
        for accountIdentifier: String,
        updatedAt: Date
    ) async -> MutationOutcome {
        await persistRecord(draft.makeRecord(updatedAt: updatedAt), for: accountIdentifier)
    }

    /// 指定記録へ削除日時を設定した墓石をローカル保存します。
    ///
    /// 責務: 削除墓石の永続化結果（成功・キャンセル・失敗）を返します。
    /// - Parameters:
    ///   - record: 削除対象の整備記録。
    ///   - accountIdentifier: 所有アカウント識別子。
    ///   - deletedAt: 設定する削除・更新日時。
    /// - Returns: 保存結果。
    func deleteRecord(
        _ record: MaintenanceRecord,
        for accountIdentifier: String,
        deletedAt: Date
    ) async -> MutationOutcome {
        var tombstone = record
        tombstone.deletedAt = deletedAt
        tombstone.updatedAt = deletedAt
        return await persistRecord(tombstone, for: accountIdentifier)
    }

    /// 整備記録または削除墓石を端末内保存先へ保存し、最新の表示用ローカル一覧を取得します。
    ///
    /// 責務: 保存と一覧再読込を共通化し、保存直後の画面即時反映に必要な最新一覧を返します。
    private func persistRecord(
        _ record: MaintenanceRecord,
        for accountIdentifier: String
    ) async -> MutationOutcome {
        do {
            try await repository.save(record, for: accountIdentifier)
            let localRecords = (try? await repository.records(for: accountIdentifier)).map(Self.visible)
            return .saved(localRecords: localRecords, savedRecord: record)
        } catch is CancellationError {
            return .cancelled
        } catch {
            return .failed
        }
    }

    /// 削除墓石を除き、実施日時の新しい順に並べます。
    ///
    /// 責務: 保存先から読んだ記録を一覧表示用に整えます。
    static func visible(_ records: [MaintenanceRecord]) -> [MaintenanceRecord] {
        records.filter { $0.deletedAt == nil }.sorted { $0.performedAt > $1.performedAt }
    }

    /// 保存・削除直後の表示用記録一覧を解決します。
    ///
    /// 責務: 保存先から読めた最新一覧を優先し、読込失敗時は現在のメモリ上一覧へ保存結果を反映した代替一覧を返します。
    static func resolvedRecords(
        loaded: [MaintenanceRecord]?,
        current: [MaintenanceRecord],
        savedRecord: MaintenanceRecord
    ) -> [MaintenanceRecord] {
        if let loaded { return loaded }
        var merged = current.filter { $0.id != savedRecord.id }
        merged.append(savedRecord)
        return visible(merged)
    }

    /// 保存・削除直後の選択中記録 ID を最新一覧と整合させます。
    ///
    /// 責務: 削除された記録や最新一覧から消えた記録が選択状態に残らないようにします。
    static func resolvedSelectedRecordID(
        current selectedID: MaintenanceRecordID?,
        records: [MaintenanceRecord],
        deletedID: MaintenanceRecordID?
    ) -> MaintenanceRecordID? {
        guard let selectedID,
              selectedID != deletedID,
              records.contains(where: { $0.id == selectedID }) else {
            return nil
        }
        return selectedID
    }
}
