import XCTest
@testable import ProjectZD8

/// `AdapterLinkHeldWatchTransition` の手動接続開始・終了に伴う常駐リンクの一時休止・再開を検証します。
@MainActor
final class AdapterLinkHeldWatchExternalUseTests: XCTestCase {
    private typealias F = AdapterLinkSupervisionFixtures
    private typealias A = AdapterLinkSupervisionResultAssertions

    private let transition = AdapterLinkHeldWatchTransition(timing: .standard)

    /// 抑止中の手動接続開始・終了で、非 `.ready` リンクの一時休止と再開が見張り状態に応じて安全に結合することを検証します。
    ///
    /// 責務: `externalAdapterUseBegan` / `externalAdapterUseEnded` での `.suspendLinkForExternalUse` と `.resumeLinkAfterExternalUse` 出力を確認します。
    func testExternalAdapterUseBeganAndEndedSuspendAndResumeLink() {
        let suspendConditions = F.conditions(linkState: .connecting)
        let watching = AdapterLinkHeldWatch(consecutiveNoResponses: 0, phase: .watching(endsAt: F.date(F.heldWatchSeconds)))
        let watchingSuspend = transition.externalAdapterUseBegan(watching, conditions: suspendConditions)
        A.assertResult(watchingSuspend, state: F.watching(noResponses: 0), effects: [.cancelOperations, .suspendLinkForExternalUse])

        let stoppedWatch = AdapterLinkHeldWatch(consecutiveNoResponses: 0, phase: .stopped)
        let stoppedSuspend = transition.externalAdapterUseBegan(stoppedWatch, conditions: suspendConditions)
        A.assertResult(stoppedSuspend, state: .heldAfterUserStop(stoppedWatch), effects: [.suspendLinkForExternalUse])

        let resumeConditions = F.conditions(linkState: .idle, now: F.date(10), isLinkSuspendedForExternalUse: true)
        let awaiting = AdapterLinkHeldWatch.awaitingStart
        let waitingResume = transition.externalAdapterUseEnded(awaiting, conditions: resumeConditions)
        A.assertResult(waitingResume, state: .heldAfterUserStop(awaiting), effects: [.resumeLinkAfterExternalUse])

        let watchingWithOneMiss = AdapterLinkHeldWatch(consecutiveNoResponses: 1, phase: .watching(endsAt: F.date(F.heldWatchSeconds)))
        let watchingResume = transition.externalAdapterUseEnded(watchingWithOneMiss, conditions: resumeConditions)
        A.assertResult(watchingResume, state: F.watching(noResponses: 1), effects: [.resumeLinkAfterExternalUse])

        let expiredResume = transition.externalAdapterUseEnded(
            watchingWithOneMiss,
            conditions: F.conditions(linkState: .idle, now: F.date(F.heldWatchSeconds + 1), isLinkSuspendedForExternalUse: true)
        )
        A.assertResult(
            expiredResume,
            state: .heldAfterUserStop(AdapterLinkHeldWatch(consecutiveNoResponses: 1, phase: .stopped)),
            effects: [.resumeLinkAfterExternalUse]
        )
    }

    /// `.heldAfterUserStop(.awaitingLink)` 中に手動接続が終了したとき、休止中なら `.resumeLinkAfterExternalUse` を返し、非休止なら無操作とします。
    ///
    /// 責務: リンク待ち保持段階での手動接続終了時における休止再開および状態不変を確認します。
    func testExternalAdapterUseEndedInAwaitingLinkResumesOnlyWhenSuspended() {
        let awaitingLink = AdapterLinkHeldWatch.awaitingLink(userStoppedAt: F.date(5))
        let resumeResult = transition.externalAdapterUseEnded(
            awaitingLink,
            conditions: F.conditions(linkState: .idle, now: F.date(20), isLinkSuspendedForExternalUse: true)
        )
        A.assertResult(resumeResult, state: .heldAfterUserStop(awaitingLink), effects: [.resumeLinkAfterExternalUse])

        let nonSuspendedResult = transition.externalAdapterUseEnded(
            awaitingLink,
            conditions: F.conditions(linkState: .connecting, now: F.date(20), isLinkSuspendedForExternalUse: false)
        )
        A.assertIgnored(nonSuspendedResult, from: .heldAfterUserStop(awaitingLink))
    }
}
