import Foundation
import ZD8Domain

/// CloudKit Public DB 共通 PID マスタ差分同期の実行結果です。
nonisolated enum SynchronizePublicPIDMasterOutcome: Equatable, Sendable {
    /// 型式未確定・24時間TTL内・バックオフ期限内・キャンセルにより通信を省略しました。
    case skipped
    /// 新規差分がなく最新状態（ネガティブキャッシュ含む）として記録しました。
    case upToDate(revision: Int)
    /// 有効な定義を取り込み、連続正常改訂番号まで同期状態を更新しました。
    case updated(appliedCount: Int, syncedRevision: Int, rejectedCount: Int)
    /// 通信・検証・永続化の失敗により同期を完了できませんでした。
    case failed
}

/// 車両型式コード単位で CloudKit Public DB から拡張 PID 定義を差分同期し、ローカル GRDB へ反映します。
@MainActor
struct SynchronizePublicPIDMasterUseCase {
    /// 既定のレート制限バックオフ秒数です。
    private static let defaultRateLimitBackoffSeconds: TimeInterval = 60

    /// Public DB 共通マスタ読取ポートです。
    private let remotePort: any PublicPIDMasterRemotePort
    /// 型式別同期状態・ネガティブキャッシュ永続化境界です。
    private let syncStateRepository: any PublicPIDMasterSyncStateRepository
    /// PID 定義のローカル GRDB 永続化境界です。
    private let definitionRepository: any OBDPIDDefinitionRepository
    /// 同期状態書込み失敗を記録する診断境界です。
    private let diagnostics: (any PublicPIDMasterSyncDiagnosticsPort)?
    /// Public DB 受入安全性バリデータです。
    private let validationPolicy: PIDDefinitionValidationPolicy
    /// 車両型式正規化ポリシーです。
    private let matchingPolicy: VehicleConnectionMatchingPolicy
    /// 現在時刻を供給するクロックです。
    private let now: @Sendable () -> Date

    /// 同期に必要な遠隔・ローカル境界を固定して生成します。
    ///
    /// 責務: Public DB 差分取得・受入検証・連続正常 `revision` 境界更新の依存を注入します。
    /// - Parameters:
    ///   - remotePort: Public DB 共通マスタ取得ポート。
    ///   - syncStateRepository: 型式別同期状態リポジトリ。
    ///   - definitionRepository: ローカル PID 定義リポジトリ。
    ///   - diagnostics: 同期状態書込み失敗時の診断記録先。
    ///   - validationPolicy: 定義受入バリデータ。
    ///   - matchingPolicy: 型式コード正規化ポリシー。
    ///   - now: 現在時刻供給元。
    init(
        remotePort: any PublicPIDMasterRemotePort,
        syncStateRepository: any PublicPIDMasterSyncStateRepository,
        definitionRepository: any OBDPIDDefinitionRepository,
        diagnostics: (any PublicPIDMasterSyncDiagnosticsPort)? = nil,
        validationPolicy: PIDDefinitionValidationPolicy = .init(),
        matchingPolicy: VehicleConnectionMatchingPolicy = .init(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.remotePort = remotePort
        self.syncStateRepository = syncStateRepository
        self.definitionRepository = definitionRepository
        self.diagnostics = diagnostics
        self.validationPolicy = validationPolicy
        self.matchingPolicy = matchingPolicy
        self.now = now
    }

    /// 指定型式に同期試行履歴が既に存在するかを返します。
    ///
    /// 責務: 車両保存時の「未同期なら即時取得」判定に使用するローカル履歴の有無を返します。
    /// - Parameter vehicleModelCode: 照会する車両型式コード。
    /// - Returns: 同期状態レコードが存在する場合は `true`。
    func hasSyncAttempt(for vehicleModelCode: String?) -> Bool {
        guard let normalized = matchingPolicy.normalizedModelCode(vehicleModelCode) else {
            return true
        }
        return (try? syncStateRepository.syncState(for: normalized)) != nil
    }

    /// 24時間 TTL およびバックオフ期限を尊重して差分同期を実行します。
    ///
    /// 責務: 既知の最新状態や未知型式ネガティブキャッシュに対する不要な CloudKit クエリを抑止します。
    /// - Parameters:
    ///   - vehicleModelCode: 同期対象の車両型式コード。
    ///   - ttl: 自動再同期を抑止する TTL 秒数（既定 24 時間）。
    /// - Returns: 実行結果。
    @discardableResult
    func executeIfStale(
        vehicleModelCode: String?,
        ttl: TimeInterval = PublicPIDMasterSyncState.defaultStaleTTL
    ) async -> SynchronizePublicPIDMasterOutcome {
        await synchronize(vehicleModelCode: vehicleModelCode, ignoreTTL: false, ttl: ttl)
    }

    /// 24時間 TTL を無視し、バックオフ期限外であれば即時に差分同期を実行します。
    ///
    /// 責務: 車両新規登録や型式・年式変更直後に最新の Public DB マスタを即時取得します。
    /// - Parameter vehicleModelCode: 同期対象の車両型式コード。
    /// - Returns: 実行結果。
    @discardableResult
    func executeImmediately(
        vehicleModelCode: String?
    ) async -> SynchronizePublicPIDMasterOutcome {
        await synchronize(
            vehicleModelCode: vehicleModelCode,
            ignoreTTL: true,
            ttl: PublicPIDMasterSyncState.defaultStaleTTL
        )
    }

    /// 指定型式の差分同期を実行し、不正レコード境界とバックオフ状態を記録します。
    ///
    /// 責務: 受入検証通過分のみを保存し、`lastSyncedRevision` を不正レコード未満の最大連続改訂番号へ更新します。
    private func synchronize(
        vehicleModelCode: String?,
        ignoreTTL: Bool,
        ttl: TimeInterval
    ) async -> SynchronizePublicPIDMasterOutcome {
        guard let normalizedCode = matchingPolicy.normalizedModelCode(vehicleModelCode) else {
            return .skipped
        }
        let currentNow = now()
        let existing = try? syncStateRepository.syncState(for: normalizedCode)
        guard shouldProceed(existing: existing, ignoreTTL: ignoreTTL, at: currentNow, ttl: ttl) else {
            return .skipped
        }
        let afterRevision = existing?.lastSyncedRevision ?? 0
        do {
            let fetched = try await remotePort.fetchDefinitions(
                vehicleModelCode: normalizedCode,
                afterRevision: afterRevision
            )
            return try applyFetchedResult(
                fetched,
                modelCode: normalizedCode,
                existing: existing,
                afterRevision: afterRevision,
                at: currentNow
            )
        } catch is CancellationError {
            return .skipped
        } catch {
            recordFailure(error, modelCode: normalizedCode, existing: existing, afterRevision: afterRevision, at: currentNow)
            return .failed
        }
    }

    /// 既存の同期状態と TTL 指定から今クエリを実行してよいかを判定します。
    ///
    /// 責務: `retryAfterUntil` バックオフと 24 時間 TTL（即時指定時は除外）を一貫評価します。
    private func shouldProceed(
        existing: PublicPIDMasterSyncState?,
        ignoreTTL: Bool,
        at currentNow: Date,
        ttl: TimeInterval
    ) -> Bool {
        guard let existing else { return true }
        return ignoreTTL ? existing.canAttempt(at: currentNow) : existing.shouldAutoSync(at: currentNow, ttl: ttl)
    }

    /// 取得バッチを検証・保存し、連続正常 `revision` 境界まで同期状態を更新します。
    ///
    /// 責務: 不正バッチ混入時に `lastSyncedRevision` を不正要素手前へ留めつつ、正常要素の取り込みを確定します。
    private func applyFetchedResult(
        _ fetched: PublicPIDMasterFetchResult,
        modelCode: String,
        existing: PublicPIDMasterSyncState?,
        afterRevision: Int,
        at currentNow: Date
    ) throws -> SynchronizePublicPIDMasterOutcome {
        let filtered = filterValidDefinitions(fetched, expectedModelCode: modelCode)
        if !filtered.accepted.isEmpty {
            try definitionRepository.upsertAll(filtered.accepted)
        }
        let newRevision = nextSyncedRevision(
            afterRevision: afterRevision,
            accepted: filtered.accepted,
            lowestRejected: filtered.lowestRejected
        )
        let syncedAt = (filtered.accepted.isEmpty && filtered.rejectedCount > 0)
            ? existing?.lastSyncedAt
            : currentNow
        let errorCode = filtered.rejectedCount > 0 ? "rejected_definitions_\(filtered.rejectedCount)" : nil
        let nextState = PublicPIDMasterSyncState(
            vehicleModelCode: modelCode,
            lastSyncedRevision: newRevision,
            lastSyncedAt: syncedAt,
            lastAttemptedAt: currentNow,
            retryAfterUntil: nil,
            lastErrorCode: errorCode
        )
        persistSyncState(nextState)
        if filtered.accepted.isEmpty && filtered.rejectedCount == 0 {
            return .upToDate(revision: newRevision)
        }
        return .updated(
            appliedCount: filtered.accepted.count,
            syncedRevision: newRevision,
            rejectedCount: filtered.rejectedCount
        )
    }

    /// 取得済み定義配列を `PIDDefinitionValidationPolicy` と型式一致で再検証します。
    ///
    /// 責務: ポート境界を通過した項目に対しても多層防御として受入検証を行い、不正最小改訂番号を統合します。
    private func filterValidDefinitions(
        _ fetched: PublicPIDMasterFetchResult,
        expectedModelCode: String
    ) -> (accepted: [OBDPIDDefinition], lowestRejected: Int?, rejectedCount: Int) {
        var accepted: [OBDPIDDefinition] = []
        var lowestRejected = fetched.lowestRejectedRevision
        var rejectedCount = fetched.rejectedCount
        for definition in fetched.validDefinitions {
            do {
                try validationPolicy.validatePublicMaster(definition)
                guard matchingPolicy.normalizedModelCode(definition.vehicleModelCode) == expectedModelCode else {
                    throw PIDDefinitionValidationError.invalidVehicleModelCode
                }
                accepted.append(definition)
            } catch {
                rejectedCount += 1
                let rev = max(0, definition.revision)
                lowestRejected = lowestRejected.map { min($0, rev) } ?? rev
            }
        }
        return (accepted, lowestRejected, rejectedCount)
    }

    /// 不正レコード境界を考慮した連続正常 `revision` の最大値を算出します。
    ///
    /// 責務: `lowestRejected` 未満の正常定義の最大改訂番号まで（不正なし時は全体最大まで）安全に進めます。
    private func nextSyncedRevision(
        afterRevision: Int,
        accepted: [OBDPIDDefinition],
        lowestRejected: Int?
    ) -> Int {
        if let lowestRejected {
            let continuousMax = accepted.map(\.revision).filter { $0 < lowestRejected }.max()
            return max(afterRevision, continuousMax ?? afterRevision)
        }
        return max(afterRevision, accepted.map(\.revision).max() ?? afterRevision)
    }

    /// 同期失敗時のエラーコードと `CKRetryAfter` バックオフ期限を保存します。
    ///
    /// 責務: 一時的失敗で `lastAttemptedAt` を進めず再試行機会を保ちつつ、レート制限時は `retryAfterUntil` を設定します。
    private func recordFailure(
        _ error: any Error,
        modelCode: String,
        existing: PublicPIDMasterSyncState?,
        afterRevision: Int,
        at currentNow: Date
    ) {
        let retryAfterUntil: Date?
        let errorCode: String
        switch error {
        case let PublicPIDMasterRemoteError.rateLimited(retryAfterSeconds, code):
            let backoff = max(retryAfterSeconds ?? Self.defaultRateLimitBackoffSeconds, 1)
            retryAfterUntil = currentNow.addingTimeInterval(backoff)
            errorCode = code
        case PublicPIDMasterRemoteError.paginationLimitExceeded:
            retryAfterUntil = existing?.retryAfterUntil
            errorCode = "pagination_limit_exceeded"
        default:
            retryAfterUntil = existing?.retryAfterUntil
            errorCode = String(describing: type(of: error))
        }
        let nextState = PublicPIDMasterSyncState(
            vehicleModelCode: modelCode,
            lastSyncedRevision: afterRevision,
            lastSyncedAt: existing?.lastSyncedAt,
            lastAttemptedAt: existing?.lastAttemptedAt,
            retryAfterUntil: retryAfterUntil,
            lastErrorCode: errorCode
        )
        persistSyncState(nextState)
    }

    /// 同期状態を永続化し、書込み失敗時は診断境界へ記録のみ残して車両登録・接続を妨げません。
    ///
    /// 責務: `upsertSyncState` のサイレント握りつぶしを防ぎつつ非ブロッキング方針を維持します。
    private func persistSyncState(_ nextState: PublicPIDMasterSyncState) {
        do {
            try syncStateRepository.upsertSyncState(nextState)
        } catch {
            diagnostics?.syncStatePersistenceFailed(
                vehicleModelCode: nextState.vehicleModelCode,
                error: error
            )
        }
    }
}
