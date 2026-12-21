import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ReviewInterruptedConnectionSessionUseCase` の入力検証と停止確認保存委譲を検証します。
@MainActor
final class ReviewInterruptedConnectionSessionUseCaseTests: XCTestCase {
    /// 確認可能な中断セッションで `saveUserInitiatedStopReview` を呼び出して `.userInitiated` を返します。
    ///
    /// 責務: `endedAt != nil && needsStopReview` の場合に保存契約へ委譲され、確認済みセッションが返ることを確認します。
    func testExecuteCallsSaveUserInitiatedStopReviewForEligibleSession() throws {
        let spy = StopReviewRepositorySpy()
        let useCase = ReviewInterruptedConnectionSessionUseCase(repository: spy)
        var session = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 100))
        session.endedAt = Date(timeIntervalSince1970: 200)
        session.endReason = .connectionLost

        let result = try useCase.execute(session: session)

        XCTAssertEqual(result.stopReviewDecision, .userInitiated)
        XCTAssertEqual(spy.saveUserInitiatedStopReviewCalls, [session.id])
    }

    /// 未終了・要確認でないセッションは保存を呼ばずに `invalidState` で拒否します。
    ///
    /// 責務: 前提条件を満たさないセッションでリポジトリ保存が発生しないことを確認します。
    func testExecuteRejectsIneligibleSessionsWithoutSaving() {
        let spy = StopReviewRepositorySpy()
        let useCase = ReviewInterruptedConnectionSessionUseCase(repository: spy)

        let open = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 100))
        var userDisconnected = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 110)
        )
        userDisconnected.endedAt = Date(timeIntervalSince1970: 120)
        userDisconnected.endReason = .userDisconnected

        var alreadyReviewed = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 130)
        )
        alreadyReviewed.endedAt = Date(timeIntervalSince1970: 140)
        alreadyReviewed.endReason = .vehicleNoResponse
        alreadyReviewed.stopReviewDecision = .userInitiated

        for invalid in [open, userDisconnected, alreadyReviewed] {
            XCTAssertThrowsError(try useCase.execute(session: invalid)) { error in
                XCTAssertEqual(error as? ConnectionSessionRepositoryError, .invalidState)
            }
        }
        XCTAssertTrue(spy.saveUserInitiatedStopReviewCalls.isEmpty)
    }

    /// 互換デフォルト実装（`ConnectionSessionRepository` 拡張）でも `.userInitiated` が `save(_:)` へ渡されます。
    ///
    /// 責務: `saveUserInitiatedStopReview` を独自実装しないリポジトリでも互換保存が機能することを確認します。
    func testDefaultProtocolExtensionFallsBackToSave() throws {
        let fallbackRepo = DefaultExtensionOnlyRepositoryStub()
        let useCase = ReviewInterruptedConnectionSessionUseCase(repository: fallbackRepo)
        var session = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 100))
        session.endedAt = Date(timeIntervalSince1970: 200)
        session.endReason = .vehicleNoResponse

        let result = try useCase.execute(session: session)

        XCTAssertEqual(result.stopReviewDecision, .userInitiated)
        XCTAssertEqual(fallbackRepo.savedSessions.map(\.stopReviewDecision), [.userInitiated])
    }
}

private final class StopReviewRepositorySpy: ConnectionSessionRepository {
    private(set) var saveUserInitiatedStopReviewCalls: [ConnectionSessionID] = []

    func save(_ session: ConnectionSession) throws {}
    func sessions(for accountIdentifier: String) throws -> [ConnectionSession] { [] }

    func saveUserInitiatedStopReview(_ session: ConnectionSession) throws -> ConnectionSession {
        saveUserInitiatedStopReviewCalls.append(session.id)
        var updated = session
        updated.stopReviewDecision = .userInitiated
        return updated
    }
}

private final class DefaultExtensionOnlyRepositoryStub: ConnectionSessionRepository {
    private(set) var savedSessions: [ConnectionSession] = []

    func save(_ session: ConnectionSession) throws {
        savedSessions.append(session)
    }

    func sessions(for accountIdentifier: String) throws -> [ConnectionSession] { [] }
}
