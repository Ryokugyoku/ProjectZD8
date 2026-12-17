import Foundation

/// 接続セッション同期で現在端末が担う役割です。
enum ConnectionSessionSyncDeviceRole: Equatable, Sendable {
    /// セッション概要を送受信し既存Mac受領証を表示するiPhoneです。
    case iPhone
    /// セッション概要をiPhoneと同じ規則で送受信するMacです。
    case macOS
}

/// 終了済みセッション概要を双方向同期し、Raw PayloadをCloudKitへ保管します。
@MainActor
struct SynchronizeConnectionSessionsUseCase {
    /// 接続履歴のローカル保存先です。
    private let sessionRepository: any ConnectionSessionRepository
    /// Rawログと端末別保管状態のローカル保存先です。
    private let rawLogRepository: any ConnectionSessionRawLogRepository
    /// 削除マーカーを現在端末へ反映するセッション物理削除境界です。
    private let sessionErasureRepository: any ConnectionSessionErasureRepository
    /// CloudKitのセッション転送境界です。
    private let transferRepository: any ConnectionSessionTransferRepository
    /// 現在端末が担う同期役割です。
    private let role: ConnectionSessionSyncDeviceRole
    /// アップロードの直前にアカウントの削除済みの印を確認する処理です。印があれば投げ、未設定なら確認しません。
    private let accountDeletionCheck: (@MainActor (String) async throws -> Void)?
    /// ローカル保存先、CloudKit境界、端末役割を固定して生成します。
    ///
    /// 責務: セッションのローカル正本を現在端末のCloudKit同期役割へ結び付けます。
    /// - Parameters:
    ///   - sessionRepository: 接続履歴のローカル保存先。
    ///   - rawLogRepository: Rawログと保管状態のローカル保存先。
    ///   - sessionErasureRepository: 削除マーカーを反映するローカル物理削除境界。
    ///   - transferRepository: CloudKitセッション転送境界。
    ///   - role: 既存受領証を反映するiPhoneまたは対等同期するMacの役割。
    ///   - accountDeletionCheck: アップロード・公開の直前に削除済みの印を確認する処理。省略時は確認しません。
    init(
        sessionRepository: any ConnectionSessionRepository,
        rawLogRepository: any ConnectionSessionRawLogRepository,
        sessionErasureRepository: any ConnectionSessionErasureRepository,
        transferRepository: any ConnectionSessionTransferRepository,
        role: ConnectionSessionSyncDeviceRole,
        accountDeletionCheck: (@MainActor (String) async throws -> Void)? = nil
    ) {
        self.accountDeletionCheck = accountDeletionCheck
        self.sessionRepository = sessionRepository
        self.rawLogRepository = rawLogRepository
        self.sessionErasureRepository = sessionErasureRepository
        self.transferRepository = transferRepository
        self.role = role
    }

    /// 現在アカウントの受信処理と、明示された場合だけ送信待ち処理を実行します。
    ///
    /// 責務: 1件のアカウントスコープを指定された送信方針に従う端末間同期結果へ変換します。
    /// - Parameters:
    ///   - accountIdentifier: 同期対象のAppleアカウント識別子。
    ///   - uploadsPendingSessions: 送信待ちセッションも同期する場合は `true`。通常の履歴更新では `false`。
    /// - Throws: ローカル保存、CloudKit概要・Raw転送、または整合性検証に失敗した場合のエラー。削除済みの印がある場合、または印を確認できない場合は、アップロードと概要公開の前に投げます。
    func execute(
        accountIdentifier: String,
        uploadsPendingSessions: Bool = false
    ) async throws {
        let deletedSessionIDs = try await applySessionDeletions(accountIdentifier: accountIdentifier)
        let remoteMetadata = try await transferRepository.downloadMetadata(for: accountIdentifier)
        let remoteManifestDigests = try await transferRepository.downloadTransferManifests(
            for: accountIdentifier
        )
        try await accountDeletionCheck?(accountIdentifier)
        let uploadedTransfers = uploadsPendingSessions
            ? try await uploadPendingSessions(
                accountIdentifier: accountIdentifier,
                remoteManifestDigests: remoteManifestDigests,
                excluding: deletedSessionIDs
            )
            : []
        let currentManifestDigests = remoteManifestDigests.merging(
            uploadedTransfers.reduce(into: [:]) { output, transfer in
                output[transfer.package.sessionID] = transfer.manifestDigest
            },
            uniquingKeysWith: { _, uploaded in uploaded }
        )
        let remoteMetadataByID = Dictionary(
            remoteMetadata
                .filter { !deletedSessionIDs.contains($0.session.id) }
                .map { ($0.session.id, $0) },
            uniquingKeysWith: { _, latest in latest }
        )
        let pendingPublishSessionIDs = try rawLogRepository.pendingMetadataPublishSessionIDs(
            for: accountIdentifier
        )
        try await publishLocalMetadata(
            accountIdentifier: accountIdentifier,
            remoteManifestDigests: currentManifestDigests,
            remoteMetadataByID: remoteMetadataByID,
            pendingPublishSessionIDs: pendingPublishSessionIDs,
            excluding: deletedSessionIDs.union(uploadedTransfers.map(\.package.sessionID))
        )
        let localSessionsByID = Dictionary(
            uniqueKeysWithValues: try sessionRepository.sessions(for: accountIdentifier).map { ($0.id, $0) }
        )
        let uploadedMetadata = uploadedTransfers.compactMap { transfer in
            localSessionsByID[transfer.package.sessionID].map {
                ConnectionSessionCloudMetadata(
                    session: metadataSession($0, manifestDigest: transfer.manifestDigest),
                    manifestDigest: transfer.manifestDigest
                )
            }
        }
        let filteredMetadata = metadataByReplacingRemoteWithUploads(remoteMetadata, uploads: uploadedMetadata)
            .filter { !deletedSessionIDs.contains($0.session.id) }
        try importMetadata(filteredMetadata)
        if role == .iPhone {
            try await applyMacReceipts(accountIdentifier: accountIdentifier, excluding: deletedSessionIDs)
        }
    }

    /// 指定された終了済みセッションだけをiCloudへ送信します。
    ///
    /// 責務: 1件のローカル終了済みセッションを検証可能なCloudKit転送と同期済み概要へ変換します。
    /// 他端末で削除済みの場合はローカルを物理削除して `ConnectionSessionRepositoryError.remotelyDeleted` を送出します。
    /// - Parameters:
    ///   - sessionID: 送信対象の接続セッションID。
    ///   - accountIdentifier: セッションを所有するAppleアカウント識別子。
    ///   - progress: `0.0...1.0` の範囲で通知するAsset保存進捗。
    /// - Throws: 対象不在、未終了、他端末削除済み、Rawログ読込、CloudKit保存、またはローカル状態更新に失敗した場合のエラー。
    func upload(
        sessionID: ConnectionSessionID,
        accountIdentifier: String,
        progress: @escaping @MainActor (Double) -> Void = { _ in }
    ) async throws {
        guard let session = try sessionRepository.sessions(for: accountIdentifier)
            .first(where: { $0.id == sessionID }),
              session.accountIdentifier == accountIdentifier,
              session.endedAt != nil else {
            throw ConnectionSessionRepositoryError.invalidState
        }
        let deletedSessionIDs = try await transferRepository.deletedSessionIDs(for: accountIdentifier)
        if deletedSessionIDs.contains(sessionID) {
            try? sessionErasureRepository.deleteSession(sessionID, for: accountIdentifier)
            throw ConnectionSessionRepositoryError.remotelyDeleted
        }
        guard session.rawLogSummary.localState != .removed else {
            throw ConnectionSessionRepositoryError.invalidState
        }
        guard session.rawLogSummary.cloudState != .uploaded else { return }
        try await accountDeletionCheck?(accountIdentifier)
        _ = try await uploadSession(
            session,
            accountIdentifier: accountIdentifier,
            progress: progress
        )
    }

    /// CloudKit上にRaw Payloadが実在するローカルセッション概要を公開・再公開します。
    ///
    /// 責務: 未公開セッションおよび後付け車両更新済みセッションの概要をCloudKitへ同期し、再公開待ちフラグをCAS解除します。
    /// - Parameters:
    ///   - accountIdentifier: 同期対象のAppleアカウント識別子。
    ///   - remoteManifestDigests: CloudKitに実在するセッション別Raw Manifest。
    ///   - remoteMetadataByID: CloudKitに実在するセッション別概要。
    ///   - pendingPublishSessionIDs: ローカルで車両更新等により再公開待ちとなっているセッションID集合。
    ///   - excludedSessionIDs: 削除済みまたは今回アップロード済みの除外セッションID集合。
    /// - Throws: 履歴取得、Manifest整合性検証、概要保存、またはフラグ解除に失敗した場合のエラー。
    private func publishLocalMetadata(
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
    /// 責務: 1件のセッションについてManifest整合性確認、再公開要否判定、概要保存、およびCASフラグ解除を行います。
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
        guard existingRemote == nil || isPendingPublish else { return }
        if let localDigest = session.rawLogSummary.manifestDigest,
           session.rawLogSummary.cloudState == .uploaded,
           localDigest != remoteDigest {
            throw ConnectionSessionRepositoryError.integrityConflict
        }
        if let existingRemote,
           !shouldPublishUpdatedVehicle(local: session, remote: existingRemote.session) {
            try rawLogRepository.clearMetadataPendingPublish(
                sessionID: session.id,
                expectedVehicleUpdatedAt: session.vehicleUpdatedAt
            )
            return
        }
        try await transferRepository.publishMetadata(
            ConnectionSessionCloudMetadata(
                session: metadataSession(session, manifestDigest: remoteDigest),
                manifestDigest: remoteDigest
            ),
            for: accountIdentifier
        )
        if isPendingPublish {
            try rawLogRepository.clearMetadataPendingPublish(
                sessionID: session.id,
                expectedVehicleUpdatedAt: session.vehicleUpdatedAt
            )
        }
    }

    /// 端末固有状態を除いたセッション概要を生成します。
    ///
    /// 責務: 1件のローカルセッションを一覧同期用の安定した概要表現へ正規化します。
    /// - Parameters:
    ///   - session: 正規化する終了済みセッション。
    ///   - manifestDigest: CloudKitに実在するRaw Payload Manifest。
    /// - Returns: 件数と容量を保持し端末固有状態を除いたセッション。
    private func metadataSession(
        _ session: ConnectionSession,
        manifestDigest: String
    ) -> ConnectionSession {
        var metadata = session
        metadata.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: session.rawLogSummary.recordCount,
            byteCount: session.rawLogSummary.byteCount,
            localState: session.rawLogSummary.recordCount == 0 ? .empty : .removed,
            cloudState: .uploaded,
            manifestDigest: manifestDigest,
            macImportReceipt: nil,
            lastAccessedAt: nil
        )
        return metadata
    }

    /// 今回公開した概要で同期開始時の古い概要を置き換えます。
    ///
    /// 責務: リモート概要と今回のアップロード概要をセッションID別の最新概要へ統合します。
    /// - Parameters:
    ///   - remoteMetadata: 同期開始時にCloudKitから取得した概要群。
    ///   - uploads: 今回Raw Payloadを公開したセッション概要群。
    /// - Returns: 同一セッションでは今回の概要だけを保持する取込対象群。
    private func metadataByReplacingRemoteWithUploads(
        _ remoteMetadata: [ConnectionSessionCloudMetadata],
        uploads: [ConnectionSessionCloudMetadata]
    ) -> [ConnectionSessionCloudMetadata] {
        let uploadedSessionIDs = Set(uploads.map(\.session.id))
        return remoteMetadata.filter { !uploadedSessionIDs.contains($0.session.id) } + uploads
    }

    /// CloudKit概要群をローカル一覧へ取り込みます。
    ///
    /// 責務: 全セッション概要をRaw Payload非取得のローカル履歴へ変換します。
    /// - Parameter metadata: CloudKitから取得したRaw非包含セッション概要群。
    /// - Throws: 重複Manifest競合またはローカル概要取込に失敗した場合のエラー。
    private func importMetadata(_ metadata: [ConnectionSessionCloudMetadata]) throws {
        var manifests: [ConnectionSessionID: String] = [:]
        for item in metadata {
            let sessionID = item.session.id
            if let existing = manifests[sessionID], existing != item.manifestDigest {
                throw ConnectionSessionRepositoryError.integrityConflict
            }
            manifests[sessionID] = item.manifestDigest
            try rawLogRepository.importCloudMetadata(item)
        }
    }

    /// CloudKit削除マーカーを現在端末の物理削除へ反映し、削除済みID集合を返します。
    ///
    /// 責務: 1件のアカウントに属する全削除マーカーを現在端末のセッション物理削除へ変換し、後続フェーズの除外集合を返します。
    /// - Parameter accountIdentifier: 同期対象のAppleアカウント識別子。
    /// - Returns: CloudKit上で削除済みのセッションID集合。
    /// - Throws: CloudKit削除マーカー取得またはローカル物理削除に失敗した場合のエラー。
    private func applySessionDeletions(accountIdentifier: String) async throws -> Set<ConnectionSessionID> {
        let localSessionIDs = Set(try sessionRepository.sessions(for: accountIdentifier).map(\.id))
        let deletedSessionIDs = try await transferRepository.deletedSessionIDs(for: accountIdentifier)
        for sessionID in deletedSessionIDs where localSessionIDs.contains(sessionID) {
            try sessionErasureRepository.deleteSession(sessionID, for: accountIdentifier)
        }
        return deletedSessionIDs
    }

    /// ローカルの終了済み送信待ちセッションをCloudKitへ保存します。
    ///
    /// 責務: 削除済みでない送信可能な全ローカルセッションをCloudKit Assetと保存済みManifestへ変換します。
    /// - Parameters:
    ///   - accountIdentifier: 同期対象のAppleアカウント識別子。
    ///   - remoteManifestDigests: CloudKitで実在確認できたセッション別Manifest。
    ///   - deletedSessionIDs: CloudKit削除マーカーにより除外すべきセッションID集合。
    /// - Returns: 今回CloudKitへ保存した検証可能な転送Payload。
    /// - Throws: 履歴読込、Rawログ読込、またはCloudKit保存に失敗した場合のエラー。
    private func uploadPendingSessions(
        accountIdentifier: String,
        remoteManifestDigests: [ConnectionSessionID: String],
        excluding deletedSessionIDs: Set<ConnectionSessionID>
    ) async throws -> [VerifiedConnectionSessionTransfer] {
        let sessions = try sessionRepository.sessions(for: accountIdentifier)
        var uploadedTransfers: [VerifiedConnectionSessionTransfer] = []
        for session in sessions where !deletedSessionIDs.contains(session.id) {
            guard try shouldUpload(session, remoteManifestDigest: remoteManifestDigests[session.id]) else {
                continue
            }
            uploadedTransfers.append(
                try await uploadSession(session, accountIdentifier: accountIdentifier)
            )
        }
        return uploadedTransfers
    }

    /// 1件のセッションPayloadと概要をCloudKitへ保存してローカル状態を更新します。
    ///
    /// 責務: 1件の送信可能なセッションをCloudKit保存済み転送へ変換します。
    /// - Parameters:
    ///   - session: Rawログを現在端末に保持する終了済みセッション。
    ///   - accountIdentifier: セッションを所有するAppleアカウント識別子。
    ///   - progress: `0.0...1.0` の範囲で通知するAsset保存進捗。
    /// - Returns: CloudKitが返したManifestで検証できる転送Payload。
    /// - Throws: Rawログ読込、CloudKit保存、またはローカル同期状態更新に失敗した場合のエラー。
    private func uploadSession(
        _ session: ConnectionSession,
        accountIdentifier: String,
        progress: @escaping @MainActor (Double) -> Void = { _ in }
    ) async throws -> VerifiedConnectionSessionTransfer {
        do {
            let entries = try rawLogRepository.entries(for: session.id)
            let package = ConnectionSessionTransferPackage(
                session: sessionForTransfer(session, entries: entries),
                entries: entries
            )
            let digest = try await transferRepository.upload(
                package,
                for: accountIdentifier,
                progress: progress
            )
            try await transferRepository.publishMetadata(
                ConnectionSessionCloudMetadata(
                    session: metadataSession(session, manifestDigest: digest),
                    manifestDigest: digest
                ),
                for: accountIdentifier
            )
            try rawLogRepository.markCloudUploaded(sessionID: session.id, manifestDigest: digest)
            try rawLogRepository.clearMetadataPendingPublish(
                sessionID: session.id,
                expectedVehicleUpdatedAt: session.vehicleUpdatedAt
            )
            return VerifiedConnectionSessionTransfer(package: package, manifestDigest: digest)
        } catch {
            try? rawLogRepository.markCloudUploadFailed(sessionID: session.id)
            throw error
        }
    }

    /// 端末固有の同期証跡を除いたセッション転送表現を生成します。
    ///
    /// 責務: 1件のローカルセッションとRawログを再送しても変化しない転送用セッションへ正規化します。
    /// - Parameters:
    ///   - session: 転送する終了済みセッション。
    ///   - entries: 転送する未デコードRawログ。
    /// - Returns: Raw件数を保持し、端末別CloudKit状態と受領証を除いたセッション。
    private func sessionForTransfer(
        _ session: ConnectionSession,
        entries: [ConnectionSessionRawLogEntry]
    ) -> ConnectionSession {
        var transferable = session
        transferable.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: Int64(entries.count),
            byteCount: entries.reduce(0) { $0 + Int64($1.payload.count) },
            localState: entries.isEmpty ? .empty : .available,
            cloudState: .notUploaded,
            manifestDigest: nil,
            macImportReceipt: nil
        )
        return transferable
    }

    /// セッション履歴が現在CloudKit送信対象かを返します。
    ///
    /// 責務: 1件の接続セッションを終了、ローカル除去、CloudKit実在状態で送信対象判定します。
    /// - Parameters:
    ///   - session: 判定する接続セッション。
    ///   - remoteManifestDigest: CloudKitで実在確認できたManifest。
    /// - Returns: CloudKitへ新規送信または再送する場合は `true`。
    /// - Throws: 同じセッションIDでローカルとCloudKitのManifestが競合する場合のエラー。
    private func shouldUpload(
        _ session: ConnectionSession,
        remoteManifestDigest: String?
    ) throws -> Bool {
        guard session.endedAt != nil,
              session.rawLogSummary.localState != .removed else { return false }
        if let remoteManifestDigest {
            if session.rawLogSummary.cloudState == .pending
                || session.rawLogSummary.cloudState == .failed {
                return true
            }
            if let localManifestDigest = session.rawLogSummary.manifestDigest,
               localManifestDigest != remoteManifestDigest {
                throw ConnectionSessionRepositoryError.integrityConflict
            }
            return false
        }
        return true
    }

    /// CloudKit上のMac受領証をiPhone側セッションへ反映します。
    ///
    /// 責務: 受信したMac受領証群を、削除済みでない同じManifestのローカルセッションへ関連付けます。
    /// - Parameters:
    ///   - accountIdentifier: 同期対象のAppleアカウント識別子。
    ///   - deletedSessionIDs: 除外する削除済みセッションID集合。
    /// - Throws: CloudKit受領証取得に失敗した場合のエラー。
    private func applyMacReceipts(
        accountIdentifier: String,
        excluding deletedSessionIDs: Set<ConnectionSessionID>
    ) async throws {
        let receipts = try await transferRepository.downloadMacReceipts(for: accountIdentifier)
        let localSessionIDs = Set(try sessionRepository.sessions(for: accountIdentifier).map(\.id))
        var appliedSessionIDs = Set<ConnectionSessionID>()
        for (sessionID, receipt) in receipts
        where localSessionIDs.contains(sessionID) && !deletedSessionIDs.contains(sessionID) {
            guard appliedSessionIDs.insert(sessionID).inserted else { continue }
            try rawLogRepository.markMacImported(receipt, sessionID: sessionID)
        }
    }
}
