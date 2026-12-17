import Foundation
import XCTest
@testable import ProjectZD8

/// `SessionRoadRegulationReviewModel` の交通規制データ変更通知（`.regulationDatasetsChanged`）対応を検証します。
@MainActor
final class SessionRoadRegulationReviewModelTests: XCTestCase {
    private typealias Values = SessionRoadRegulationReviewModelTestValues

    private var harness = SessionRoadRegulationReviewModelHarness()

    override func tearDown() async throws {
        harness.openAllGates()
        try await super.tearDown()
    }

    /// `.ready` 表示中に `.regulationDatasetsChanged` を受けると、同じ Raw でも重複抑止を外して再照合します。
    ///
    /// 責務: データセット更新通知後に最新結果で一覧が更新されることを確認します。
    func testRegulationDatasetsChangedReevaluatesWhenReadyAndLoaded() async {
        await harness.load(Values.standardReview(), raw: .onDevice)
        XCTAssertEqual(harness.port.calls.count, 1)

        harness.enqueue(.success(.reviewed(Values.stopOnlyReview())))
        harness.send(.regulationDatasetsChanged)
        await harness.waitForCompletion(ofCall: 1)
        await harness.waitForStatus(.loaded)

        XCTAssertEqual(harness.port.calls, [harness.sessionID, harness.sessionID])
        XCTAssertEqual(harness.state.summaries.map(\.total), [0, 1, 0, 0])
    }

    /// `.noRegulationData` や `.failed` でも `.ready` 状態のままなら `.regulationDatasetsChanged` で再照合が走ります。
    ///
    /// 責務: 規制データ未取得・失敗表示中にデータ追加されたケースで再照合が起動することを確認します。
    func testRegulationDatasetsChangedReevaluatesFromNoRegulationDataAndFailed() async {
        for initialResult in [
            Result<SessionRoadRegulationReviewResult, any Error>.success(.noRegulationData),
            .failure(URLError(.badURL)),
        ] {
            let localHarness = SessionRoadRegulationReviewModelHarness()
            localHarness.enqueue(initialResult)
            localHarness.sendReadiness(.ready(.inCloud))
            await localHarness.waitForCalls(1)
            await localHarness.waitForCompletion(ofCall: 0)
            await localHarness.settle()

            localHarness.enqueue(.success(.reviewed(Values.stopOnlyReview())))
            localHarness.send(.regulationDatasetsChanged)
            await localHarness.waitForCompletion(ofCall: 1)
            await localHarness.waitForStatus(.loaded)

            XCTAssertEqual(localHarness.port.calls.count, 2)
        }
    }

    /// 非表示（初期 `.idle` / `.dismissed` 後）または未準備（`.waitingForRoute` 等）のときは再照合しません。
    ///
    /// 責務: 表示中でないセッションやルート・Raw未準備時に不要な照合を実行しないことを確認します。
    func testRegulationDatasetsChangedDoesNothingWhenNotReadyOrDismissed() async {
        harness.send(.regulationDatasetsChanged)
        await harness.settle()
        XCTAssertEqual(harness.port.calls, [])

        for readiness in [
            SessionRoadRegulationReviewReadiness.waitingForRoute,
            .routeUnavailable,
            .waitingForRawLog,
        ] {
            harness.sendReadiness(readiness)
            harness.send(.regulationDatasetsChanged)
            await harness.settle()
            XCTAssertEqual(harness.port.calls, [], "\(readiness)")
        }

        await harness.load()
        XCTAssertEqual(harness.port.calls.count, 1)

        harness.send(.dismissed)
        harness.send(.regulationDatasetsChanged)
        await harness.settle()
        XCTAssertEqual(harness.port.calls.count, 1)
        XCTAssertEqual(harness.state.status, .idle)
    }
}
