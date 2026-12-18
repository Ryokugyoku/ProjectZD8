import Foundation
import XCTest
@testable import ProjectZD8

/// 解析画面の本文種別の同値性を検証します。
@MainActor
final class SessionLogAnalysisContentTests: XCTestCase {
    /// 異なる種別は等しくありません。
    ///
    /// 責務: 新設・既存の全ケースが互いに区別されることを確認します。
    func testDifferentCasesAreNotEqual() {
        let cases: [SessionLogAnalysisContent] = [
            .awaitingDownloadConfirmation(byteCount: 128),
            .downloading(progress: 0.5),
            .initialLoading,
            .failed(failureKey: "analysis.timeline.error.storage"),
            .partialFailure(failureKey: "analysis.timeline.error.partial", loadedCount: 3, totalCount: 10),
            .empty,
            .results(showsProgress: false)
        ]
        for (lhsIndex, lhs) in cases.enumerated() {
            for (rhsIndex, rhs) in cases.enumerated() {
                if lhsIndex == rhsIndex {
                    XCTAssertEqual(lhs, rhs)
                } else {
                    XCTAssertNotEqual(lhs, rhs)
                }
            }
        }
    }

    /// 関連値が同じなら等しく、違えば等しくありません。
    ///
    /// 責務: 予定バイト数・取得率・エラーキー・読込件数・進捗表示の有無が同値性へ含まれることを確認します。
    func testAssociatedValuesParticipateInEquality() {
        XCTAssertEqual(SessionLogAnalysisContent.awaitingDownloadConfirmation(byteCount: 256), .awaitingDownloadConfirmation(byteCount: 256))
        XCTAssertNotEqual(SessionLogAnalysisContent.awaitingDownloadConfirmation(byteCount: 256), .awaitingDownloadConfirmation(byteCount: 512))
        XCTAssertEqual(SessionLogAnalysisContent.downloading(progress: 0.5), .downloading(progress: 0.5))
        XCTAssertNotEqual(SessionLogAnalysisContent.downloading(progress: 0.5), .downloading(progress: 0.6))
        XCTAssertEqual(SessionLogAnalysisContent.failed(failureKey: "a"), .failed(failureKey: "a"))
        XCTAssertNotEqual(SessionLogAnalysisContent.failed(failureKey: "a"), .failed(failureKey: "b"))
        XCTAssertEqual(
            SessionLogAnalysisContent.partialFailure(failureKey: "k", loadedCount: 2, totalCount: 5),
            .partialFailure(failureKey: "k", loadedCount: 2, totalCount: 5)
        )
        XCTAssertNotEqual(
            SessionLogAnalysisContent.partialFailure(failureKey: "k", loadedCount: 2, totalCount: 5),
            .partialFailure(failureKey: "k", loadedCount: 3, totalCount: 5)
        )
        XCTAssertNotEqual(
            SessionLogAnalysisContent.partialFailure(failureKey: "k", loadedCount: 2, totalCount: 5),
            .partialFailure(failureKey: "k", loadedCount: 2, totalCount: nil)
        )
        XCTAssertNotEqual(
            SessionLogAnalysisContent.partialFailure(failureKey: "k1", loadedCount: 2, totalCount: 5),
            .partialFailure(failureKey: "k2", loadedCount: 2, totalCount: 5)
        )
        XCTAssertEqual(SessionLogAnalysisContent.results(showsProgress: true), .results(showsProgress: true))
        XCTAssertNotEqual(SessionLogAnalysisContent.results(showsProgress: true), .results(showsProgress: false))
    }
}
