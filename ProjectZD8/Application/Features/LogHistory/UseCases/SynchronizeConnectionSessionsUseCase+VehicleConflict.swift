import Foundation
import ZD8Domain

extension SynchronizeConnectionSessionsUseCase {
    /// CloudKit上にRaw Payloadが実在するローカルセッション概要を公開・再公開します。
    ///
    /// 責務: 未公開セッションおよび車両更新・停止確認済みセッションの概要をCloudKitへ同期し、再公開待ちフラグをCAS解除します。
    /// - Parameters:
    ///   - accountIdentifier: 同期対象のAppleアカウント識別子。
    ///   - remoteManifestDigests: CloudKitに実在するセッション別Raw Manifest。
    ///   - remoteMetadataByID: CloudKitに実在するセッション別概要。
    ///   - pendingPublishSessionIDs: ローカルで車両更新や停止確認により再公開待ちとなっているセッションID集合。
    ///   - excludedSessionIDs: 削除済みまたは今回アップロード済みの除外セッションID集合。
    /// - Throws: 履歴取得、Manifest整合性検証、概要保存、またはフラグ解除に失敗した場合のエラー。
    func publishLocalMetadata(
        accountIdentifier: String,
        remoteManifestDigests: [ConnectionSessionID: String],
        remoteMetadataByID: [ConnectionSessionID: ConnectionSessionCloudMetadata],
        pendingPublishSessionIDs: Set<ConnectionSessionID>,
        excluding excludedSessionIDs: Set<ConnectionSessionID>
    ) async throws {
        for session in try sessionRepository.sessions(for: accountIdentifier)
        where session.endedAt != nil && !excludedSessionIDs.contains(session.id) {
            guard let remoteDigest = remoteManifestDigests[session.id] else { continue }
            try await publishSessionMetadataIfNeeded(
                session: session,
                accountIdentifier: accountIdentifier,
                remoteDigest: remoteDigest,
                existingRemote: remoteMetadataByID[session.id],
                isPendingPublish: pendingPublishSessionIDs.contains(session.id)
            )
        }
    }

    /// 1件の終了済みセッション概要を未公開または競合規則上ローカル優位のときのみ公開します。
    ///
    /// 責務: 1件のセッションについてManifest整合性確認、再公開要否判定、マージ済み概要保存、およびCASフラグ解除を行います。
    /// - Parameters:
    ///   - session: 対象のローカル終了済みセッション。
    ///   - accountIdentifier: 同期対象のAppleアカウント識別子。
    ///   - remoteDigest: CloudKitに実在するRaw Manifest。
    ///   - existingRemote: 既にCloudKitへ公開済みの概要（未公開時は `nil`）。
    ///   - isPendingPublish: ローカルで再公開待ちフラグが立っているか。
    /// - Throws: Manifest不一致、概要保存失敗、またはCAS解除失敗。
    private func publishSessionMetadataIfNeeded(
        session: ConnectionSession,
        accountIdentifier: String,
        remoteDigest: String,
        existingRemote: ConnectionSessionCloudMetadata?,
        isPendingPublish: Bool
    ) async throws {
        let needsRepairPublish = existingRemote.map {
            hasMetadataPublishDifference(
                local: session,
                remote: $0.session,
                includingVehicleUpdate: false
            )
        } ?? false
        guard existingRemote == nil || isPendingPublish || needsRepairPublish else {
            return
        }
        try validateLocalDigest(session: session, remoteDigest: remoteDigest)
        if let existingRemote,
           !hasMetadataPublishDifference(
               local: session,
               remote: existingRemote.session,
               includingVehicleUpdate: true
           ) {
            try clearPendingPublishIfNeeded(for: session, isPendingPublish: isPendingPublish)
            return
        }
        let publishableSession = reconciledSessionForMetadataPublish(
            local: session,
            existingRemote: existingRemote
        )
        try await transferRepository.publishMetadata(
            ConnectionSessionCloudMetadata(
                session: metadataSession(publishableSession, manifestDigest: remoteDigest),
                manifestDigest: remoteDigest
            ),
            for: accountIdentifier
        )
        try clearPendingPublishIfNeeded(for: session, isPendingPublish: isPendingPublish)
    }

    /// 既存リモート概要に対してローカル側に再公開すべき差分があるかを判定します。
    ///
    /// 責務: 停止確認・走行KPI・拡張PID要否および任意指定の車両更新の差分を統合して再公開要否を返します。
    private func hasMetadataPublishDifference(
        local: ConnectionSession,
        remote: ConnectionSession,
        includingVehicleUpdate: Bool
    ) -> Bool {
        if shouldPublishStopReviewDecision(local: local, remote: remote)
            || shouldPublishDrivingKPI(local: local, remote: remote) {
            return true
        }
        if local.requiresExtendedPIDFormat && !remote.requiresExtendedPIDFormat {
            return true
        }
        return includingVehicleUpdate && shouldPublishUpdatedVehicle(local: local, remote: remote)
    }

    /// アップロード済みローカルセッションの Manifest と CloudKit 上の Manifest の整合性を検証します。
    ///
    /// 責務: 同一セッションで異なる Raw Payload Digest が混在している場合に `.integrityConflict` を送出します。
    private func validateLocalDigest(session: ConnectionSession, remoteDigest: String) throws {
        if let localDigest = session.rawLogSummary.manifestDigest,
           session.rawLogSummary.cloudState == .uploaded,
           localDigest != remoteDigest {
            throw ConnectionSessionRepositoryError.integrityConflict
        }
    }

    /// 再公開待ちフラグが立っている場合のみ 4 引数 CAS で安全に解除します。
    ///
    /// 責務: 旧版救済（`isPendingPublish == false`）では呼出を省略し、公開中の更新割り込みを保護します。
    private func clearPendingPublishIfNeeded(
        for session: ConnectionSession,
        isPendingPublish: Bool
    ) throws {
        guard isPendingPublish else { return }
        try rawLogRepository.clearMetadataPendingPublish(
            sessionID: session.id,
            expectedVehicleUpdatedAt: session.vehicleUpdatedAt,
            expectedStopReviewDecision: session.stopReviewDecision,
            expectedDrivingKPIComputedAt: session.drivingKPI?.computedAt
        )
    }

    /// ローカルの走行KPIを既存CloudKit概要へ再公開すべきかを判定します。
    ///
    /// 責務: ローカルにKPIが存在し、リモートが未集計またはローカルが持つ非 `nil` 指標がリモート側で欠落している場合のみ `true` を返します。
    /// - Parameters:
    ///   - local: ローカルセッション。
    ///   - remote: CloudKit上の既存セッション概要。
    /// - Returns: 走行KPIをCloudKitへ再公開すべき場合は `true`。
    func shouldPublishDrivingKPI(
        local: ConnectionSession,
        remote: ConnectionSession
    ) -> Bool {
        guard let localKPI = local.drivingKPI else { return false }
        guard let remoteKPI = remote.drivingKPI else { return true }
        return (localKPI.maxRPM != nil && remoteKPI.maxRPM == nil)
            || (localKPI.maxSpeedKilometersPerHour != nil && remoteKPI.maxSpeedKilometersPerHour == nil)
            || (localKPI.maxOilTemperatureCelsius != nil && remoteKPI.maxOilTemperatureCelsius == nil)
            || (localKPI.maxCoolantTemperatureCelsius != nil && remoteKPI.maxCoolantTemperatureCelsius == nil)
    }

    /// ローカルのユーザー停止確認を既存CloudKit概要へ再公開すべきかを判定します。
    ///
    /// 責務: ローカルが `.userInitiated` でリモートが未確認（`nil`）の場合のみ `true` を返し、旧版救済と収束を両立します。
    /// - Parameters:
    ///   - local: ローカルセッション。
    ///   - remote: CloudKit上の既存セッション概要。
    /// - Returns: 停止確認結果をCloudKitへ再公開すべき場合は `true`。
    func shouldPublishStopReviewDecision(
        local: ConnectionSession,
        remote: ConnectionSession
    ) -> Bool {
        local.stopReviewDecision == .userInitiated && remote.stopReviewDecision == nil
    }

    /// 既存リモート概要がある場合に車両競合・停止確認を調停した公開用セッションを返します。
    ///
    /// 責務: CloudKit へメタデータを公開・再公開する前に既存リモートと統合し、先祖返りによる劣化上書きを防ぎます。
    /// - Parameters:
    ///   - local: 現在のローカルセッション。
    ///   - existingRemote: 既にCloudKitへ公開済みの概要（未公開時は `nil`）。
    /// - Returns: 公開に使用する統合済みセッション。
    func reconciledSessionForMetadataPublish(
        local: ConnectionSession,
        existingRemote: ConnectionSessionCloudMetadata?
    ) -> ConnectionSession {
        guard let existingRemote,
              ConnectionSessionMetadataReconciliationPolicy.areCompatibleArchivedMetadata(
                  local,
                  existingRemote.session
              ) else {
            return local
        }
        var reconciled = ConnectionSessionMetadataReconciliationPolicy.reconcile(
            existing: local,
            transferred: existingRemote.session
        )
        reconciled.requiresExtendedPIDFormat = local.requiresExtendedPIDFormat
            || existingRemote.session.requiresExtendedPIDFormat
        return reconciled
    }

    /// ローカルの車両変更を既存CloudKit概要へ再公開すべきかを競合解決規則で判定します。
    ///
    /// 責務: Domain の `ConnectionSessionMetadataReconciliationPolicy` へ委譲し、ローカル優位時のみ `true` を返します。
    /// - Parameters:
    ///   - local: ローカルセッション。
    ///   - remote: CloudKit上の既存セッション概要。
    /// - Returns: CloudKitへ再公開すべき場合は `true`。
    func shouldPublishUpdatedVehicle(
        local: ConnectionSession,
        remote: ConnectionSession
    ) -> Bool {
        ConnectionSessionMetadataReconciliationPolicy.shouldPublishUpdatedVehicle(
            local: local,
            remote: remote
        )
    }
}
