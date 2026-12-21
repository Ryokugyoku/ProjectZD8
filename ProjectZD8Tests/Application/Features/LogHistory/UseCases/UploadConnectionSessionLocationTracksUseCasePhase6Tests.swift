import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `UploadConnectionSessionLocationTracksUseCase.execute(sessionID:accountIdentifier:)` の全分岐を検証します。
@MainActor
final class UploadConnectionSessionLocationTracksUseCasePhase6Tests: XCTestCase {
    /// テスト用アカウント識別子です。
    private static let account = "account-a"
    /// 固定現在時刻です。
    private static let now = Date(timeIntervalSince1970: 1_900_000_000)

    /// テスト用の注入エラーです。
    private enum TestFailure: Error, Equatable {
        /// クラウド軌跡削除失敗です。
        case remotePurgeFailed
        /// アカウント削除マーカー検出です。
        case accountDeleted
    }

    /// ローカル同期境界 Fake です。
    private let sync = ConnectionSessionLocationTrackSyncRepositoryFake()
    /// クラウド境界 Fake です。
    private let cloud = ConnectionSessionLocationTrackCloudRepositoryFake()
    /// 削除済みセッションID集合です。
    private var deletedIDs: Set<ConnectionSessionID> = []
    /// ローカル物理削除呼び出しの記録です。
    private var erasedLocalSessions: [(ConnectionSessionID, String)] = []
    /// アカウント削除チェックで投げるエラーです。
    private var accountDeletionError: (any Error)?
    /// アカウント削除チェック呼び出し回数です。
    private var accountDeletionCheckCount = 0

    /// 空アカウントでは `.invalidState` を投げ、外部境界を一切呼びません。
    ///
    /// 責務: 空文字アカウントの事前ガードを確認します。
    func testSingleExecuteEmptyAccountThrowsInvalidState() async throws {
        let sessionID = try addSession(sampleCount: 2)

        do {
            _ = try await makeUseCase().execute(sessionID: sessionID, accountIdentifier: "")
            XCTFail("空アカウントで成功しました")
        } catch {
            XCTAssertEqual(error as? ConnectionSessionRepositoryError, .invalidState)
        }
        XCTAssertTrue(sync.calls.isEmpty)
        XCTAssertTrue(cloud.calls.isEmpty)
    }

    /// 削除マーカー検出時はクラウド残骸削除＋ローカル削除を行い `.remotelyDeleted` で送信阻止します。
    ///
    /// 責務: 他端末削除済みセッションが再作成されずローカル整合と `.remotelyDeleted` 送出が行われることを確認します。
    func testSingleExecuteWhenDeletedPurgesRemoteAndErasesLocalAndThrowsRemotelyDeleted() async throws {
        let sessionID = try addSession(sampleCount: 2)
        try seedRemote(sessionID)
        deletedIDs = [sessionID]

        do {
            _ = try await makeUseCase().execute(sessionID: sessionID, accountIdentifier: Self.account)
            XCTFail("削除済みセッションで成功しました")
        } catch {
            XCTAssertEqual(error as? ConnectionSessionRepositoryError, .remotelyDeleted)
        }

        XCTAssertEqual(cloud.deleteCallSessionIDs(), [sessionID])
        XCTAssertEqual(erasedLocalSessions.map(\.0), [sessionID])
        XCTAssertEqual(erasedLocalSessions.map(\.1), [Self.account])
        XCTAssertEqual(accountDeletionCheckCount, 0)
        XCTAssertEqual(cloud.uploadCallSessionIDs(), [])
    }

    /// 削除マーカー検出時のクラウド軌跡削除が通常エラーで失敗しても送信阻止とローカル削除を優先します。
    ///
    /// 責務: クラウド削除の非キャンセル失敗で `.remotelyDeleted` 送信阻止が潰されないことを確認します。
    func testSingleExecuteWhenDeletedStillThrowsRemotelyDeletedIfRemotePurgeFails() async throws {
        let sessionID = try addSession(sampleCount: 2)
        deletedIDs = [sessionID]
        cloud.setFailure(TestFailure.remotePurgeFailed, for: .delete, sessionID: sessionID)

        do {
            _ = try await makeUseCase().execute(sessionID: sessionID, accountIdentifier: Self.account)
            XCTFail("削除済みセッションで成功しました")
        } catch {
            XCTAssertEqual(error as? ConnectionSessionRepositoryError, .remotelyDeleted)
        }

        XCTAssertEqual(erasedLocalSessions.map(\.0), [sessionID])
        XCTAssertEqual(cloud.uploadCallSessionIDs(), [])
    }

    /// 削除マーカー検出時のクラウド軌跡削除で `CancellationError` が起きた場合はキャンセルを伝播します。
    ///
    /// 責務: `CancellationError` が握り潰されずそのまま伝播することを確認します。
    func testSingleExecuteWhenDeletedPropagatesCancellationFromRemotePurge() async throws {
        let sessionID = try addSession(sampleCount: 2)
        deletedIDs = [sessionID]
        cloud.setFailure(CancellationError(), for: .delete, sessionID: sessionID)

        do {
            _ = try await makeUseCase().execute(sessionID: sessionID, accountIdentifier: Self.account)
            XCTFail("キャンセルが伝播しませんでした")
        } catch is CancellationError {
            XCTAssertTrue(erasedLocalSessions.isEmpty)
            XCTAssertEqual(cloud.uploadCallSessionIDs(), [])
        }
    }

    /// アカウント削除中の場合は送信抑止エラーを投げ、アップロードしません。
    ///
    /// 責務: `accountDeletionCheck` の失敗時に候補取得・アップロードが実行されないことを確認します。
    func testSingleExecuteWhenAccountDeletingThrowsWithoutUploading() async throws {
        let sessionID = try addSession(sampleCount: 2)
        accountDeletionError = TestFailure.accountDeleted

        do {
            _ = try await makeUseCase().execute(sessionID: sessionID, accountIdentifier: Self.account)
            XCTFail("アカウント削除中に成功しました")
        } catch {
            XCTAssertEqual(error as? TestFailure, .accountDeleted)
        }

        XCTAssertEqual(accountDeletionCheckCount, 1)
        XCTAssertEqual(cloud.uploadCallSessionIDs(), [])
    }

    /// 候補に含まれない（送信済み・復元済み・空軌跡・未登録）セッションは `false` を返して送信しません。
    ///
    /// 責務: 送信不要な状態と読込時点の空軌跡が `false` かつ副作用なしで終了することを確認します。
    func testSingleExecuteReturnsFalseWhenNotEligibleOrEmpty() async throws {
        let uploaded = try addSession(sampleCount: 2, recordedSampleCount: 2, origin: .uploaded)
        let restored = try addSession(sampleCount: 3, recordedSampleCount: 1, origin: .restored)
        let empty = try addSession(sampleCount: 0)
        let missing = ConnectionSessionID()

        for id in [uploaded, restored, empty, missing] {
            let result = try await makeUseCase().execute(sessionID: id, accountIdentifier: Self.account)
            XCTAssertFalse(result, "\(id)")
        }
        XCTAssertEqual(cloud.uploadCallSessionIDs(), [])
        XCTAssertEqual(sync.markUploadedCalls, [])
    }

    /// 送信対象のセッションを指定した場合は対象1件だけアップロードして `true` を返します。
    ///
    /// 責務: 他の未送信候補を送らず、指定セッションだけをアップロード・同期記録更新することを確認します。
    func testSingleExecuteUploadsOnlyTargetCandidateAndReturnsTrue() async throws {
        let target = try addSession(sampleCount: 3, eventCount: 1)
        let other = try addSession(sampleCount: 2)

        let didUpload = try await makeUseCase().execute(sessionID: target, accountIdentifier: Self.account)

        XCTAssertTrue(didUpload)
        XCTAssertEqual(cloud.uploadCallSessionIDs(), [target])
        XCTAssertFalse(cloud.uploadCallSessionIDs().contains(other))
        XCTAssertEqual(sync.storedSyncRecord(for: target)?.origin, .uploaded)
        XCTAssertNil(sync.storedSyncRecord(for: other))
    }

    /// 検証対象のユースケースを組み立てます。
    ///
    /// 責務: Fake・削除ID供給・アカウント削除チェック・ローカル削除記録を注入して返します。
    private func makeUseCase() -> UploadConnectionSessionLocationTracksUseCase {
        UploadConnectionSessionLocationTracksUseCase(
            syncRepository: sync,
            cloudRepository: cloud,
            deletedSessionIDs: { [unowned self] _ in self.deletedIDs },
            accountDeletionCheck: { [unowned self] _ in
                self.accountDeletionCheckCount += 1
                if let error = self.accountDeletionError {
                    throw error
                }
            },
            now: { Self.now },
            eraseDeletedLocalSession: { [unowned self] sessionID, account in
                self.erasedLocalSessions.append((sessionID, account))
            }
        )
    }

    /// 検証用セッションをローカル同期 Fake へ登録します。
    ///
    /// 責務: サンプル数・事象数・既同期記録を指定してセッションを登録します。
    private func addSession(
        sampleCount: Int,
        eventCount: Int = 0,
        recordedSampleCount: Int? = nil,
        origin: ConnectionSessionLocationTrackSyncOrigin = .uploaded
    ) throws -> ConnectionSessionID {
        let sessionID = ConnectionSessionID()
        let track = try ConnectionSessionLocationTrackTestValues.track(
            sessionID: sessionID,
            sampleCount: sampleCount,
            eventCount: eventCount
        )
        let record = try recordedSampleCount.map { count in
            ConnectionSessionLocationTrackTestValues.syncRecord(
                sessionID: sessionID,
                origin: origin,
                digest: ConnectionSessionLocationTrackTestValues.digest("a"),
                watermark: try ConnectionSessionLocationTrackTestValues.track(sessionID: sessionID, sampleCount: count).watermark
            )
        }
        sync.addSession(track, accountIdentifier: Self.account, syncRecord: record)
        return sessionID
    }

    /// クラウド Fake に既存レコードを配置します。
    ///
    /// 責務: 削除マーカー検出時のクラウド削除対象が存在する状態を作ります。
    private func seedRemote(_ sessionID: ConnectionSessionID) throws {
        let track = try ConnectionSessionLocationTrackTestValues.track(sessionID: sessionID, sampleCount: 1)
        cloud.seedRecord(track, digest: ConnectionSessionLocationTrackTestValues.digest("b"), accountIdentifier: Self.account)
    }
}
