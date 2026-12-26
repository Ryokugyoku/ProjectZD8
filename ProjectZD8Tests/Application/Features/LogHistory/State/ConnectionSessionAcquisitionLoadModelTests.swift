import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ConnectionSessionAcquisitionLoadModel` のアカウント境界・重複抑止・キャンセル・復元再発火・失敗表面化を検証します。
@MainActor
final class ConnectionSessionAcquisitionLoadModelTests: XCTestCase {
    private enum TestError: Error {
        case computationFailed
    }

    private var activeGate: DrivingRouteLoadGate?

    /// テスト終了時に待機中のゲートを解放します。
    ///
    /// 責務: 途中で失敗したケースでも保留継続が残らないよう全ゲートを解放します。
    override func tearDown() async throws {
        activeGate?.releaseAll()
        activeGate = nil
        try await super.tearDown()
    }

    /// 未サインイン待機・他アカウント無視・既集計即時表示・未終了/空Rawの非対象扱いを検証します。
    ///
    /// 責務: アカウント未確定時は `.waitingForAccount`、一致かつ既集計なら計算せず `.loaded` となることを確認します。
    func testAccountGuardPrecomputedSummaryAndNonEligibleSessions() async {
        var computeCalls = 0
        var notified: [ConnectionSession] = []
        let model = ConnectionSessionAcquisitionLoadModel(
            computeSummary: { session in
                computeCalls += 1
                return session
            },
            onSummaryComputed: { notified.append($0) }
        )
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: nil, phase: .idle))

        let target = makeSession(account: "account-a", localState: .available, recordCount: 5)
        model.send(.sessionShown(target))
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: target.id, phase: .waitingForAccount))
        XCTAssertEqual(computeCalls, 0)

        // High-2: 別アカウント確定時は待機中セッションを破棄して .idle へ戻す
        let mismatchPending = makeSession(account: "account-other", localState: .available, recordCount: 5)
        model.send(.sessionShown(mismatchPending))
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: mismatchPending.id, phase: .waitingForAccount))
        model.send(.accountIdentifierChanged("account-a"))
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: nil, phase: .idle))
        XCTAssertEqual(computeCalls, 0)

        // High-2: 一致アカウント確定時は待機中セッションの遅延推定を自動再開する
        let matchingGate = DrivingRouteLoadGate()
        activeGate = matchingGate
        let expectedSummary = makeSummary(isEstimated: true)
        let resumingModel = ConnectionSessionAcquisitionLoadModel(
            computeSummary: { session in
                computeCalls += 1
                await matchingGate.waitIfHeld(session.id)
                var updated = session
                updated.acquisitionLoadSummary = expectedSummary
                return updated
            },
            onSummaryComputed: { notified.append($0) }
        )
        matchingGate.hold(target.id)
        resumingModel.send(.sessionShown(target))
        XCTAssertEqual(resumingModel.state, ConnectionSessionAcquisitionLoadState(sessionID: target.id, phase: .waitingForAccount))
        resumingModel.send(.accountIdentifierChanged("account-a"))
        XCTAssertEqual(resumingModel.state, ConnectionSessionAcquisitionLoadState(sessionID: target.id, phase: .loading))
        matchingGate.release(target.id)
        await resumingModel.waitUntilIdle()
        XCTAssertEqual(resumingModel.state, ConnectionSessionAcquisitionLoadState(sessionID: target.id, phase: .loaded(expectedSummary)))
        XCTAssertEqual(computeCalls, 1)
        XCTAssertEqual(notified.count, 1)
        notified.removeAll()
        computeCalls = 0

        let foreign = makeSession(account: "account-b", localState: .available, recordCount: 5)
        model.send(.sessionShown(foreign))
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: nil, phase: .idle))
        XCTAssertEqual(computeCalls, 0)

        let existingSummary = makeSummary(isEstimated: false)
        let precomputed = makeSession(account: "account-a", localState: .available, recordCount: 5, summary: existingSummary)
        model.send(.sessionShown(precomputed))
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: precomputed.id, phase: .loaded(existingSummary)))
        XCTAssertEqual(computeCalls, 0)
        XCTAssertTrue(notified.isEmpty)

        let unended = makeSession(account: "account-a", endedAt: nil, localState: .available, recordCount: 5)
        model.send(.sessionShown(unended))
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: unended.id, phase: .idle))

        let empty = makeSession(account: "account-a", localState: .empty, recordCount: 0)
        model.send(.sessionShown(empty))
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: empty.id, phase: .idle))
        XCTAssertEqual(computeCalls, 0)
    }

    /// 同一セッションの重複 `sessionShown` 抑止と `onSummaryComputed` 通知を検証します。
    ///
    /// 責務: `.loading` 中に同じセッションが再通知されても推定処理が二重起動せず、完了時に1回だけ通知されることを確認します。
    func testSessionShownDeduplicatesWhileLoadingAndNotifiesOnCompletion() async {
        let gate = DrivingRouteLoadGate()
        activeGate = gate
        let session = makeSession(account: "account-a", localState: .available, recordCount: 4)
        let estimated = makeSummary(isEstimated: true)
        var computeCalls = 0
        var notified: [ConnectionSession] = []

        gate.hold(session.id)
        let model = ConnectionSessionAcquisitionLoadModel(
            computeSummary: { target in
                computeCalls += 1
                await gate.waitIfHeld(target.id)
                var updated = target
                updated.acquisitionLoadSummary = estimated
                return updated
            },
            onSummaryComputed: { notified.append($0) }
        )
        model.send(.accountIdentifierChanged("account-a"))
        model.send(.sessionShown(session))
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: session.id, phase: .loading))

        await Task.yield()
        model.send(.sessionShown(session))
        XCTAssertEqual(computeCalls, 1)

        gate.releaseAll()
        await model.waitUntilIdle()

        XCTAssertEqual(computeCalls, 1)
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: session.id, phase: .loaded(estimated)))
        XCTAssertEqual(notified.count, 1)
        XCTAssertEqual(notified.first?.acquisitionLoadSummary, estimated)
    }

    /// `.removed` で無断ダウンロードせず `.unavailableLocalRaw` とし、`.available` 復元時の再表示で推定が発火することを検証します。
    ///
    /// 責務: 端末退避状態の明示表示と、オンデマンド復元後の自動遅延推定への遷移を確認します。
    func testRemovedShowsUnavailableAndTriggersComputationAfterRestoredToAvailable() async {
        let estimated = makeSummary(isEstimated: true)
        var computeCalls = 0
        var notified: [ConnectionSession] = []
        let model = ConnectionSessionAcquisitionLoadModel(
            computeSummary: { target in
                computeCalls += 1
                var updated = target
                updated.acquisitionLoadSummary = estimated
                return updated
            },
            onSummaryComputed: { notified.append($0) }
        )
        model.send(.accountIdentifierChanged("account-a"))

        let removed = makeSession(account: "account-a", localState: .removed, recordCount: 8)
        model.send(.sessionShown(removed))
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: removed.id, phase: .unavailableLocalRaw))
        XCTAssertEqual(computeCalls, 0)

        var restored = removed
        restored.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 8,
            byteCount: 16,
            localState: .available,
            cloudState: .uploaded,
            manifestDigest: "digest",
            macImportReceipt: nil,
            lastAccessedAt: Date(timeIntervalSince1970: 500)
        )
        model.send(.sessionShown(restored))
        await model.waitUntilIdle()

        XCTAssertEqual(computeCalls, 1)
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: restored.id, phase: .loaded(estimated)))
        XCTAssertEqual(notified.count, 1)
    }

    /// `accountIdentifierChanged` による停止→消去および遅延到着した別アカウント結果の破棄を検証します。
    ///
    /// 責務: アカウント切替・サインアウト時に進行中推定が取り消され、旧アカウントの遅延結果が新状態を汚染しないことを確認します。
    func testAccountIdentifierChangedStopsClearsAndDiscardsStaleAccountResult() async {
        let gate = DrivingRouteLoadGate()
        activeGate = gate
        let sessionA = makeSession(account: "account-a", localState: .available, recordCount: 4)
        let summaryA = makeSummary(isEstimated: true)
        var notified: [ConnectionSession] = []

        gate.hold(sessionA.id)
        let model = ConnectionSessionAcquisitionLoadModel(
            computeSummary: { target in
                await gate.waitIfHeld(target.id)
                var updated = target
                updated.acquisitionLoadSummary = summaryA
                return updated
            },
            onSummaryComputed: { notified.append($0) }
        )
        model.send(.accountIdentifierChanged("account-a"))
        model.send(.sessionShown(sessionA))
        await Task.yield()
        XCTAssertEqual(model.state.phase, .loading)

        // 別アカウントへ切替: 即時停止→消去
        model.send(.accountIdentifierChanged("account-b"))
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: nil, phase: .idle))

        // 旧タスクを解放しても破棄され通知されない
        gate.releaseAll()
        await model.waitUntilIdle()
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: nil, phase: .idle))
        XCTAssertTrue(notified.isEmpty)

        // 空文字は nil（サインアウト）として正規化され、重複 nil 送信は無視された上で未サインイン待機へ戻る
        model.send(.accountIdentifierChanged(""))
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: nil, phase: .idle))
        model.send(.accountIdentifierChanged(nil))
        model.send(.sessionShown(sessionA))
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: sessionA.id, phase: .waitingForAccount))
    }

    /// `.waitingForAccount` 中の `sessionHidden` が保留セッションを消去し、直後のアカウント確定で誤再開しないことを検証します。
    ///
    /// 責務: 保留中詳細を閉じた後にアカウントが確定しても、閉じたセッションの遅延推定が発火しないことを確認します。
    func testWaitingForAccountSessionHiddenClearsPendingAndPreventsResume() async {
        var computeCalls = 0
        let model = ConnectionSessionAcquisitionLoadModel(
            computeSummary: { session in
                computeCalls += 1
                return session
            }
        )
        let target = makeSession(account: "account-a", localState: .available, recordCount: 4)
        model.send(.sessionShown(target))
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: target.id, phase: .waitingForAccount))

        model.send(.sessionHidden(target.id))
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: nil, phase: .idle))

        model.send(.accountIdentifierChanged("account-a"))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: nil, phase: .idle))
        XCTAssertEqual(computeCalls, 0)
    }

    /// `.loading` 中に別セッションへ直接切り替えた際、旧タスクの結果を破棄し新セッションの結果のみ反映することを検証します。
    ///
    /// 責務: セッションAの遅延完了がセッションBの状態や `onSummaryComputed` 通知を汚染しないことを確認します。
    func testLoadingSwitchesDirectlyToAnotherSessionAndDiscardsStaleResult() async {
        let gate = DrivingRouteLoadGate()
        activeGate = gate
        let sessionA = makeSession(account: "account-a", localState: .available, recordCount: 4)
        let sessionB = makeSession(account: "account-a", localState: .available, recordCount: 6)
        let summaryA = makeSummary(isEstimated: true)
        let summaryB = makeSummary(isEstimated: false)
        var notified: [ConnectionSession] = []

        gate.hold(sessionA.id)
        gate.hold(sessionB.id)
        let model = ConnectionSessionAcquisitionLoadModel(
            computeSummary: { target in
                await gate.waitIfHeld(target.id)
                var updated = target
                updated.acquisitionLoadSummary = target.id == sessionA.id ? summaryA : summaryB
                return updated
            },
            onSummaryComputed: { notified.append($0) }
        )
        model.send(.accountIdentifierChanged("account-a"))
        model.send(.sessionShown(sessionA))
        await Task.yield()
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: sessionA.id, phase: .loading))

        model.send(.sessionShown(sessionB))
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: sessionB.id, phase: .loading))

        gate.release(sessionA.id)
        await Task.yield()
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: sessionB.id, phase: .loading))
        XCTAssertTrue(notified.isEmpty)

        gate.release(sessionB.id)
        await model.waitUntilIdle()
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: sessionB.id, phase: .loaded(summaryB)))
        XCTAssertEqual(notified.map(\.id), [sessionB.id])
    }

    /// `sessionHidden` による進行中推定のキャンセルと、無関係なIDの非表示無視を検証します。
    ///
    /// 責務: 表示中セッションが閉じられた時点で推定を取り消し状態を `.idle` へ戻すことを確認します。
    func testSessionHiddenCancelsActiveLoadAndIgnoresOtherSessionID() async {
        let gate = DrivingRouteLoadGate()
        activeGate = gate
        let session = makeSession(account: "account-a", localState: .available, recordCount: 4)
        var notified: [ConnectionSession] = []

        gate.hold(session.id)
        let model = ConnectionSessionAcquisitionLoadModel(
            computeSummary: { target in
                await gate.waitIfHeld(target.id)
                var updated = target
                updated.acquisitionLoadSummary = self.makeSummary(isEstimated: true)
                return updated
            },
            onSummaryComputed: { notified.append($0) }
        )
        model.send(.accountIdentifierChanged("account-a"))
        model.send(.sessionShown(session))
        await Task.yield()

        model.send(.sessionHidden(ConnectionSessionID()))
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: session.id, phase: .loading))

        model.send(.sessionHidden(session.id))
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: nil, phase: .idle))

        gate.releaseAll()
        await model.waitUntilIdle()
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: nil, phase: .idle))
        XCTAssertTrue(notified.isEmpty)
    }

    /// 推定失敗時の `.failed` 表面化、`CancellationError` 非表面化、`nil` 結果時の `.idle` 遷移を検証します。
    ///
    /// 責務: エラーを成功や空に潰さず `.failed` として表面化し、キャンセルや推定不能時は誤通知しないことを確認します。
    func testFailureSurfacesFailedPhaseWhileCancellationAndNilSummaryDoNot() async {
        enum Mode { case fail, cancel, emptySummary }
        var mode: Mode = .fail
        var notified: [ConnectionSession] = []

        let model = ConnectionSessionAcquisitionLoadModel(
            computeSummary: { target in
                switch mode {
                case .fail:
                    throw TestError.computationFailed
                case .cancel:
                    throw CancellationError()
                case .emptySummary:
                    return target
                }
            },
            onSummaryComputed: { notified.append($0) }
        )
        model.send(.accountIdentifierChanged("account-a"))

        let s1 = makeSession(account: "account-a", localState: .available, recordCount: 3)
        model.send(.sessionShown(s1))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: s1.id, phase: .failed))
        XCTAssertTrue(notified.isEmpty)

        mode = .emptySummary
        let s2 = makeSession(account: "account-a", localState: .available, recordCount: 3)
        model.send(.sessionShown(s2))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: s2.id, phase: .idle))
        XCTAssertTrue(notified.isEmpty)

        mode = .cancel
        let s3 = makeSession(account: "account-a", localState: .available, recordCount: 3)
        model.send(.sessionShown(s3))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state, ConnectionSessionAcquisitionLoadState(sessionID: s3.id, phase: .loading))
        XCTAssertNotEqual(model.state.phase, .failed)
        XCTAssertTrue(notified.isEmpty)

        // 外部キャンセル（sessionHidden）経由の CancellationError でも .failed に落ちず .idle へ戻る
        let cancelGate = DrivingRouteLoadGate()
        activeGate = cancelGate
        let s4 = makeSession(account: "account-a", localState: .available, recordCount: 3)
        cancelGate.hold(s4.id)
        let cancellingModel = ConnectionSessionAcquisitionLoadModel(
            computeSummary: { target in
                await cancelGate.waitIfHeld(target.id)
                try Task.checkCancellation()
                return target
            },
            onSummaryComputed: { notified.append($0) }
        )
        cancellingModel.send(.accountIdentifierChanged("account-a"))
        cancellingModel.send(.sessionShown(s4))
        await Task.yield()
        cancellingModel.send(.sessionHidden(s4.id))
        cancelGate.release(s4.id)
        await cancellingModel.waitUntilIdle()
        XCTAssertEqual(cancellingModel.state, ConnectionSessionAcquisitionLoadState(sessionID: nil, phase: .idle))
        XCTAssertTrue(notified.isEmpty)
    }

    /// テスト用の接続セッションを生成します。
    ///
    /// 責務: アカウント・終了有無・Raw状態・既存負荷要約を指定した検証用セッションを組み立てます。
    private func makeSession(
        account: String,
        endedAt: Date? = Date(timeIntervalSince1970: 300),
        localState: ConnectionSessionLocalRawState,
        recordCount: Int64,
        summary: ConnectionSessionAcquisitionLoadSummary? = nil
    ) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: account,
            startedAt: Date(timeIntervalSince1970: 100),
            acquisitionLoadSummary: summary
        )
        session.endedAt = endedAt
        session.endReason = endedAt == nil ? nil : .userDisconnected
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: recordCount,
            byteCount: recordCount * 2,
            localState: localState,
            cloudState: .notUploaded,
            manifestDigest: nil,
            macImportReceipt: nil,
            lastAccessedAt: nil
        )
        return session
    }

    /// テスト用の取得負荷要約を生成します。
    ///
    /// 責務: `isEstimatedFromRawLogs` の真偽を指定した負荷要約を返します。
    private func makeSummary(isEstimated: Bool) -> ConnectionSessionAcquisitionLoadSummary {
        ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 200.0,
            completedBatchCount: 40,
            averageRoundDurationSeconds: 2.0,
            effectiveStandardHighRateHz: 0.5,
            hasExtendedHeaderPID: true,
            activePIDCount: 25,
            highFrequencyPIDCount: 8,
            isRateDegradedOrHighLoad: true,
            isEstimatedFromRawLogs: isEstimated
        )
    }
}
