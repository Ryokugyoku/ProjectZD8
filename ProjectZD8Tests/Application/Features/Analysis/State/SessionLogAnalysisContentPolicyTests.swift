import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 解析画面が読込段階と時系列の有無から本文を選ぶ規則を検証します。
@MainActor
final class SessionLogAnalysisContentPolicyTests: XCTestCase {
    /// 検証対象の本文選択です。
    private let policy = SessionLogAnalysisContentPolicy()

    /// ダウンロード中は時系列の有無に関わらず取得率の表示です。
    ///
    /// 責務: downloading が最優先で、取得率がそのまま渡ることを確認します。
    func testDownloadingShowsProgressRegardlessOfTimeline() {
        for hasTimeline in [false, true] {
            let state = makeState(.downloading, hasTimeline: hasTimeline, progress: 0.4)

            XCTAssertEqual(policy.content(for: state), .downloading(progress: 0.4))
        }
    }

    /// 取得率が未設定なら 0 として扱います。
    ///
    /// 責務: downloadProgress が nil のときに 0 になることを確認します。
    func testDownloadingWithoutProgressUsesZero() {
        XCTAssertEqual(policy.content(for: makeState(.downloading, hasTimeline: false)), .downloading(progress: 0))
    }

    /// 取得率の境界値(0 と 1)はそのまま渡ります。
    ///
    /// 責務: 範囲の両端を補正しないことを確認します。
    func testDownloadingKeepsBoundaryProgress() {
        XCTAssertEqual(policy.content(for: makeState(.downloading, hasTimeline: false, progress: 0)), .downloading(progress: 0))
        XCTAssertEqual(policy.content(for: makeState(.downloading, hasTimeline: false, progress: 1)), .downloading(progress: 1))
    }

    /// 読込中は、時系列が空なら初回読込、あれば進捗つきの結果です。
    ///
    /// 責務: loading の2分岐を確認します。
    func testLoadingBranches() {
        XCTAssertEqual(policy.content(for: makeState(.loading, hasTimeline: false)), .initialLoading)
        XCTAssertEqual(policy.content(for: makeState(.loading, hasTimeline: true)), .results(showsProgress: true))
    }

    /// 失敗時は時系列の有無に応じて失敗または部分失敗になり、結果画面へ潰されないことを検証します。
    ///
    /// 責務: `.failed` 時の空/部分/既定キーフォールバック/総件数有無の全分岐を確認します。
    func testFailedBranches() {
        XCTAssertEqual(
            policy.content(for: makeState(.failed, hasTimeline: false)),
            .failed(failureKey: "analysis.timeline.error.storage")
        )
        XCTAssertEqual(
            policy.content(for: makeState(.failed, hasTimeline: false, failureKey: "custom.error")),
            .failed(failureKey: "custom.error")
        )
        XCTAssertEqual(
            policy.content(for: makeState(.failed, hasTimeline: true, totalSampleCount: 10, failureKey: "analysis.timeline.error.partial")),
            .partialFailure(failureKey: "analysis.timeline.error.partial", loadedCount: 1, totalCount: 10)
        )
        XCTAssertEqual(
            policy.content(for: makeState(.failed, hasTimeline: true)),
            .partialFailure(failureKey: "analysis.timeline.error.storage", loadedCount: 1, totalCount: nil)
        )
        XCTAssertNotEqual(
            policy.content(for: makeState(.failed, hasTimeline: true, failureKey: "analysis.timeline.error.partial")),
            .results(showsProgress: false)
        )
    }

    /// 読込完了は、時系列が空なら空表示、あれば結果です。
    ///
    /// 責務: loaded の2分岐を確認します。
    func testLoadedBranches() {
        XCTAssertEqual(policy.content(for: makeState(.loaded, hasTimeline: false)), .empty)
        XCTAssertEqual(policy.content(for: makeState(.loaded, hasTimeline: true)), .results(showsProgress: false))
    }

    /// 未選択（idle）は時系列の有無に関わらず初回読込表示となり、結果へ落とさないことを検証します。
    ///
    /// 責務: `.idle` 段階の安全な表示分岐を確認します。
    func testIdleShowsInitialLoading() {
        for hasTimeline in [false, true] {
            XCTAssertEqual(policy.content(for: makeState(.idle, hasTimeline: hasTimeline)), .initialLoading)
        }
    }

    /// 取得確認待ちは予定バイト数を伴う確認表示となり、未設定時は 0 を返すことを検証します。
    ///
    /// 責務: `.awaitingDownloadConfirmation` の `downloadPrompt` 有無を確認します。
    func testAwaitingDownloadConfirmationReturnsPromptByteCountOrZero() {
        let withPrompt = makeState(.awaitingDownloadConfirmation, hasTimeline: false, byteCount: 4_096)
        let withoutPrompt = makeState(.awaitingDownloadConfirmation, hasTimeline: false)

        XCTAssertEqual(policy.content(for: withPrompt), .awaitingDownloadConfirmation(byteCount: 4_096))
        XCTAssertEqual(policy.content(for: withoutPrompt), .awaitingDownloadConfirmation(byteCount: 0))
    }

    /// 検証用の状態を作ります。
    ///
    /// 責務: 段階・時系列の有無・取得率・エラー情報を指定した解析状態を返します。
    /// - Parameters:
    ///   - phase: 読込段階。
    ///   - hasTimeline: 時系列サンプルを1件持つか。
    ///   - progress: iCloud取得率。
    ///   - totalSampleCount: 総サンプル件数。
    ///   - failureKey: エラーメッセージキー。
    ///   - byteCount: Raw ダウンロード予定バイト数。
    /// - Returns: 検証用の解析状態。
    private func makeState(
        _ phase: SessionLogAnalysisState.Phase,
        hasTimeline: Bool,
        progress: Double? = nil,
        totalSampleCount: Int? = nil,
        failureKey: String? = nil,
        byteCount: Int64? = nil
    ) -> SessionLogAnalysisState {
        var state = SessionLogAnalysisState()
        state.phase = phase
        state.downloadProgress = progress
        state.totalSampleCount = totalSampleCount
        state.failureKey = failureKey
        if let byteCount {
            state.downloadPrompt = .init(sessionID: ConnectionSessionID(), byteCount: byteCount)
        }
        if hasTimeline {
            state.timeline = [SessionLogAnalysisState.TimelineSample(
                sequence: 0, observedAt: Date(timeIntervalSince1970: 0), service: 0x01, pid: 0x0C,
                nameKey: nil, value: 1, unit: nil, payload: [], decodingFailure: nil
            )]
        }
        return state
    }
}
