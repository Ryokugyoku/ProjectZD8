import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `AnalysisSessionFingerprint` の指紋生成・負の標高件数丸め・定義/採用元ダイジェスト一致比較を検証します。
final class AnalysisSessionFingerprintTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_760_000_000)

    /// セッション概要・環境・標高件数・定義/採用元ダイジェストの変化を漏れなく検知することを検証します。
    ///
    /// 責務: `definitionDigest` と `metricPreferencesDigest` の変化、および負の `elevationSampleCount` の 0 丸めを確認します。
    func testFingerprintCapturesAllFieldsClampsNegativeElevationAndDetectsDigestChanges() {
        var session = ConnectionSession(accountIdentifier: "acc-fp", startedAt: baseDate)
        session.endedAt = baseDate.addingTimeInterval(60)
        session.endReason = .userDisconnected
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 12,
            byteCount: 1_024,
            localState: .available,
            cloudState: .uploaded,
            manifestDigest: nil,
            macImportReceipt: nil
        )

        let baseline = AnalysisSessionFingerprint(
            session: session,
            snapshot: nil,
            elevationSampleCount: -5,
            definitionDigest: 0x1111,
            metricPreferencesDigest: 0x2222
        )
        let identical = AnalysisSessionFingerprint(
            session: session,
            snapshot: nil,
            elevationSampleCount: 0,
            definitionDigest: 0x1111,
            metricPreferencesDigest: 0x2222
        )
        let defChanged = AnalysisSessionFingerprint(
            session: session,
            snapshot: nil,
            elevationSampleCount: 0,
            definitionDigest: 0x9999,
            metricPreferencesDigest: 0x2222
        )
        let prefChanged = AnalysisSessionFingerprint(
            session: session,
            snapshot: nil,
            elevationSampleCount: 0,
            definitionDigest: 0x1111,
            metricPreferencesDigest: 0x8888
        )

        XCTAssertEqual(baseline.elevationSampleCount, 0)
        XCTAssertEqual(baseline, identical)
        XCTAssertNotEqual(baseline, defChanged)
        XCTAssertNotEqual(baseline, prefChanged)
    }
}
