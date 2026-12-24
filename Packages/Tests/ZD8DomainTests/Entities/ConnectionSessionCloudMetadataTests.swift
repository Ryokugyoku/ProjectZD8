import Foundation
import XCTest
@testable import ZD8Domain

/// `ConnectionSessionCloudMetadata` のローカル専用フィールド除外契約（M-1 是正）と `ConnectionSession` 単体往復を検証します。
final class ConnectionSessionCloudMetadataTests: XCTestCase {
    /// `acquisitionLoadSummary` 非 `nil` の `ConnectionSession` から生成・エンコードしても JSON に含まれないことを検証します。
    ///
    /// 責務: CloudKit 同期メタデータ境界でローカル専用の取得負荷要約が構造的にストリップされることを確認します。
    func testCloudMetadataStripsAcquisitionLoadSummaryOnInitAndEncode() throws {
        let summary = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 240.0,
            completedBatchCount: 120,
            averageRoundDurationSeconds: 2.0,
            effectiveStandardHighRateHz: 0.5,
            hasExtendedHeaderPID: true,
            activePIDCount: 28,
            highFrequencyPIDCount: 10,
            isRateDegradedOrHighLoad: true
        )
        var session = ConnectionSession(
            accountIdentifier: "acc-1",
            startedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        session.acquisitionLoadSummary = summary

        let metadata = ConnectionSessionCloudMetadata(session: session, manifestDigest: "sha256-abc")
        XCTAssertNil(metadata.session.acquisitionLoadSummary)

        let encoded = try JSONEncoder().encode(metadata)
        let jsonString = try XCTUnwrap(String(data: encoded, encoding: .utf8))
        XCTAssertFalse(jsonString.contains("acquisitionLoadSummary"))

        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let sessionObject = try XCTUnwrap(root["session"] as? [String: Any])
        XCTAssertNil(sessionObject["acquisitionLoadSummary"])
        XCTAssertEqual(root["manifestDigest"] as? String, "sha256-abc")
    }

    /// 外部 JSON の `session` に `acquisitionLoadSummary` を強制注入してデコードしても `nil` へ正規化されることを検証します。
    ///
    /// 責務: 受信 Payload にローカル専用フィールドが混入していても復号時に必ず破棄されることを確認します。
    func testCloudMetadataDecodeNormalizesInjectedAcquisitionLoadSummaryToNil() throws {
        let summary = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 185.0,
            completedBatchCount: 20,
            averageRoundDurationSeconds: 9.25,
            effectiveStandardHighRateHz: 20.0 / 185.0,
            hasExtendedHeaderPID: true,
            activePIDCount: 25,
            highFrequencyPIDCount: 8,
            isRateDegradedOrHighLoad: true
        )
        var session = ConnectionSession(
            accountIdentifier: "acc-2",
            startedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        session.acquisitionLoadSummary = summary

        // ConnectionSession 単体エンコードは acquisitionLoadSummary を含むため、これをそのまま metadata.session に注入する
        let sessionData = try JSONEncoder().encode(session)
        let sessionDict = try XCTUnwrap(JSONSerialization.jsonObject(with: sessionData) as? [String: Any])
        XCTAssertNotNil(sessionDict["acquisitionLoadSummary"])

        let injectedRoot: [String: Any] = [
            "session": sessionDict,
            "manifestDigest": "sha256-injected"
        ]
        let injectedData = try JSONSerialization.data(withJSONObject: injectedRoot)
        let decoded = try JSONDecoder().decode(ConnectionSessionCloudMetadata.self, from: injectedData)

        XCTAssertNil(decoded.session.acquisitionLoadSummary)
        XCTAssertEqual(decoded.session.id, session.id)
        XCTAssertEqual(decoded.manifestDigest, "sha256-injected")
    }

    /// `ConnectionSession` 単体の `Codable` 往復では `acquisitionLoadSummary` が全項目保持されることを検証します。
    ///
    /// 責務: ローカル永続・単体シリアライズ境界では取得負荷要約が欠落しないことを確認します。
    func testConnectionSessionStandaloneCodablePreservesAcquisitionLoadSummary() throws {
        let summary = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 300.0,
            completedBatchCount: 150,
            averageRoundDurationSeconds: 2.0,
            effectiveStandardHighRateHz: 0.5,
            hasExtendedHeaderPID: true,
            activePIDCount: 30,
            highFrequencyPIDCount: 9,
            isRateDegradedOrHighLoad: true
        )
        var session = ConnectionSession(
            accountIdentifier: "acc-3",
            startedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        session.acquisitionLoadSummary = summary

        let encoded = try JSONEncoder().encode(session)
        let decoded = try JSONDecoder().decode(ConnectionSession.self, from: encoded)

        XCTAssertEqual(decoded.acquisitionLoadSummary, summary)
        XCTAssertEqual(decoded, session)
    }
}
