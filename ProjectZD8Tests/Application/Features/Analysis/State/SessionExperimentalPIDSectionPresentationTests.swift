import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SessionExperimentalPIDSectionPresentation` の表示制御・`.experimental` 抽出・16 進/暫定値整形を検証します。
final class SessionExperimentalPIDSectionPresentationTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_765_000_000)

    /// `showsExperimentalPIDs == false` 時および `.experimental` 不在時は空状態になることを検証します。
    ///
    /// 責務: トグル OFF 時に実験的サンプルが漏洩しないこと、および `.verified` のみでは空になることを確認します。
    func testReturnsEmptyWhenToggleIsOffOrNoExperimentalSamplesExist() {
        let expSample = makeSample(
            seq: 1, offset: 0, service: 0x22, pid: 0x1099, header: 0x7B0,
            value: 42, unit: nil, payload: [0x2A], rawPayload: [0x2A],
            status: .experimental, revision: 1, source: .cloudkitPublic
        )
        let verifiedSample = makeSample(
            seq: 2, offset: 1, service: 0x01, pid: 0x0C, header: nil,
            value: 1_500, unit: "rpm", payload: [0x17, 0x70], rawPayload: nil,
            status: .verified, revision: 1, source: .bundled
        )

        let hidden = SessionExperimentalPIDSectionPresentation.build(
            from: [expSample, verifiedSample],
            showsExperimentalPIDs: false
        )
        XCTAssertTrue(hidden.isEmpty)
        XCTAssertTrue(hidden.entries.isEmpty)

        let verifiedOnly = SessionExperimentalPIDSectionPresentation.build(
            from: [verifiedSample],
            showsExperimentalPIDs: true
        )
        XCTAssertTrue(verifiedOnly.isEmpty)
    }

    /// `showsExperimentalPIDs == true` 時に `.experimental` のみ抽出し、最新バイト列・暫定生値・リビジョン・ソースを整形することを検証します。
    ///
    /// 責務: 複数サンプル集約時の最新選択（時刻/sequence）、空バイト列 `"--"`、`raw` 単位補完、非有限値除外、全配信元キーを確認します。
    func testBuildsSortedEntriesWithHexBytesProvisionalValuesAndSources() throws {
        let locale = Locale(identifier: "en_US_POSIX")
        let timeline = [
            makeSample(
                seq: 1, offset: 0, service: 0x01, pid: 0x0D, header: nil,
                value: 50, unit: "km/h", payload: [0x32], rawPayload: nil,
                status: .verified, revision: 1, source: .bundled
            ),
            // 同一時刻で sequence が後のものが最新になるケース（空バイト・値なし）
            makeSample(
                seq: 2, offset: 5, service: 0x22, pid: 0x1099, header: 0x7B0,
                value: 10, unit: "raw", payload: [0x01], rawPayload: [0x01],
                status: .experimental, revision: 1, source: .cloudkitPublic
            ),
            makeSample(
                seq: 3, offset: 5, service: 0x22, pid: 0x1099, header: 0x7B0,
                value: .nan, unit: " ", payload: [], rawPayload: [],
                status: .experimental, revision: 2, source: .cloudkitPublic
            ),
            // 単位空文字は "raw" 補完、payload フォールバック、bundled ソース
            makeSample(
                seq: 4, offset: 1, service: 0x22, pid: 0x1090, header: 0x7A3,
                value: 12.345, unit: "  ", payload: [0x0A, 0xFF], rawPayload: nil,
                status: .experimental, revision: nil, source: .bundled
            ),
            // 時刻が新しい方が最新（source == nil, 明示単位）
            makeSample(
                seq: 5, offset: 10, service: 0x22, pid: 0x1090, header: 0x7A3,
                value: 45.5, unit: "kPa", payload: [0x2D], rawPayload: [0x0B, 0x1C],
                status: .experimental, revision: 3, source: nil
            ),
            // raw 単位デフォルト
            makeSample(
                seq: 6, offset: 2, service: 0x21, pid: 0x99, header: nil,
                value: 88, unit: nil, payload: [0x58], rawPayload: [0x58],
                status: .experimental, revision: 1, source: .bundled
            )
        ]

        let presentation = SessionExperimentalPIDSectionPresentation.build(
            from: timeline,
            showsExperimentalPIDs: true,
            locale: locale
        )

        XCTAssertFalse(presentation.isEmpty)
        XCTAssertEqual(presentation.entries.count, 3)

        // (service, pid, header) 昇順: 21/99 -> 22/1090 -> 22/1099
        let first = presentation.entries[0]
        XCTAssertEqual(first.formattedCode, "21 99")
        XCTAssertEqual(first.provisionalValueText, "88 raw")
        XCTAssertEqual(first.hexBytesText, "58")
        XCTAssertEqual(first.revisionText, "rev.1")
        XCTAssertEqual(first.sourceKey, "analysis.inspector.source.bundled")
        XCTAssertEqual(first.sampleCount, 1)

        let second = presentation.entries[1]
        XCTAssertEqual(second.formattedCode, "7A3 / 22 1090")
        XCTAssertEqual(second.provisionalValueText, "45.5 kPa")
        XCTAssertEqual(second.hexBytesText, "0B 1C")
        XCTAssertEqual(second.revisionText, "rev.3")
        XCTAssertNil(second.sourceKey)
        XCTAssertEqual(second.sampleCount, 2)

        let third = presentation.entries[2]
        XCTAssertEqual(third.formattedCode, "7B0 / 22 1099")
        XCTAssertNil(third.provisionalValueText)
        XCTAssertEqual(third.hexBytesText, "--")
        XCTAssertEqual(third.revisionText, "rev.2")
        XCTAssertEqual(third.sourceKey, "analysis.inspector.source.cloudkit_public")
        XCTAssertEqual(third.sampleCount, 2)
    }

    private func makeSample(
        seq: Int64,
        offset: TimeInterval,
        service: UInt8,
        pid: UInt16,
        header: UInt16?,
        value: Double?,
        unit: String?,
        payload: [UInt8],
        rawPayload: [UInt8]?,
        status: OBDPIDVerificationStatus?,
        revision: Int?,
        source: OBDPIDMasterSource?
    ) -> SessionLogAnalysisState.TimelineSample {
        SessionLogAnalysisState.TimelineSample(
            sequence: seq,
            observedAt: baseDate.addingTimeInterval(offset),
            service: service,
            pid: pid,
            header: header,
            nameKey: "pid.\(service).\(pid)",
            value: value,
            unit: unit,
            payload: payload,
            decodingFailure: nil,
            appliedDefinitionRevision: revision,
            verificationStatus: status,
            masterSource: source,
            rawPayload: rawPayload
        )
    }
}
