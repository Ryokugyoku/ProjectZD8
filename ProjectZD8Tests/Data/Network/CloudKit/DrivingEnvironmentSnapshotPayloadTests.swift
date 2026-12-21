import CloudKit
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `DrivingEnvironmentSnapshotPayload` の JSON 符号化・復号・`CKRecord` 構築・整合性検証をテストします。
final class DrivingEnvironmentSnapshotPayloadTests: XCTestCase {
    /// テスト用アカウント識別子です。
    private static let account = "account-alpha"
    /// テスト用アカウント fingerprint です。
    private static let fingerprint = CloudKitRecordDigest.accountFingerprint(for: account)

    /// JSON 符号化と復号の往復で全フィールドが一致し平文アカウント識別子を含まないことを検証します。
    ///
    /// 責務: 風向投影あり/なしの両サンプル復元と決定論的エンコード、平文識別子の非露出を確認します。
    func testEncodeAndDecodeRoundtripAndRedactsPlainAccountIdentifier() throws {
        let sessionID = ConnectionSessionID()
        let snapshot = try makeSnapshot(sessionID: sessionID)

        let data1 = try DrivingEnvironmentSnapshotPayload.encode(snapshot, accountFingerprint: Self.fingerprint)
        let data2 = try DrivingEnvironmentSnapshotPayload.encode(snapshot, accountFingerprint: Self.fingerprint)
        XCTAssertEqual(data1, data2)

        let jsonString = try XCTUnwrap(String(data: data1, encoding: .utf8))
        XCTAssertFalse(jsonString.contains(Self.account))
        XCTAssertTrue(jsonString.contains(Self.fingerprint))

        let decoded = try DrivingEnvironmentSnapshotPayload.decode(
            data1,
            expectedSessionID: sessionID,
            expectedAccountIdentifier: Self.account,
            expectedAccountFingerprint: Self.fingerprint
        )
        XCTAssertEqual(decoded, snapshot)
    }

    /// `encode` でアカウント fingerprint 不一致や範囲外日時が `.integrityConflict` になることを検証します。
    ///
    /// 責務: 他アカウントの fingerprint 指定およびタイムスタンプ範囲外で符号化が拒否されることを確認します。
    func testEncodeRejectsMismatchedFingerprintAndOutOfRangeDate() throws {
        let sessionID = ConnectionSessionID()
        let snapshot = try makeSnapshot(sessionID: sessionID)
        let otherFingerprint = CloudKitRecordDigest.accountFingerprint(for: "account-beta")

        assertIntegrityConflict {
            _ = try DrivingEnvironmentSnapshotPayload.encode(snapshot, accountFingerprint: otherFingerprint)
        }

        let invalidDateSnapshot = try makeSnapshot(
            sessionID: sessionID,
            fetchedAt: Date(timeIntervalSince1970: 1e20)
        )
        assertIntegrityConflict {
            _ = try DrivingEnvironmentSnapshotPayload.encode(invalidDateSnapshot, accountFingerprint: Self.fingerprint)
        }
    }

    /// `decode` が形式版不一致・所有不一致・別セッション・破損 JSON・不変条件違反を拒否することを検証します。
    ///
    /// 責務: 改ざんや旧・未対応版ペイロードがすべて `DrivingEnvironmentError.integrityConflict` になることを確認します。
    func testDecodeRejectsTamperedOrIncompatiblePayloads() throws {
        let sessionID = ConnectionSessionID()
        let snapshot = try makeSnapshot(sessionID: sessionID)
        let validData = try DrivingEnvironmentSnapshotPayload.encode(snapshot, accountFingerprint: Self.fingerprint)
        let validPayload = try JSONDecoder().decode(DrivingEnvironmentSnapshotPayload.self, from: validData)

        assertIntegrityConflict {
            _ = try DrivingEnvironmentSnapshotPayload.decode(
                Data("not-json".utf8),
                expectedSessionID: sessionID,
                expectedAccountIdentifier: Self.account,
                expectedAccountFingerprint: Self.fingerprint
            )
        }

        assertIntegrityConflict {
            _ = try DrivingEnvironmentSnapshotPayload.decode(
                validData,
                expectedSessionID: ConnectionSessionID(),
                expectedAccountIdentifier: Self.account,
                expectedAccountFingerprint: Self.fingerprint
            )
        }

        let otherFingerprint = CloudKitRecordDigest.accountFingerprint(for: "account-beta")
        assertIntegrityConflict {
            _ = try DrivingEnvironmentSnapshotPayload.decode(
                validData,
                expectedSessionID: sessionID,
                expectedAccountIdentifier: "account-beta",
                expectedAccountFingerprint: otherFingerprint
            )
        }

        let futureVersionData = try JSONEncoder().encode(mutatedPayload(validPayload, formatVersion: 99))
        let unknownStrategyData = try JSONEncoder().encode(mutatedPayload(validPayload, samplingStrategy: "unknown"))
        let invalidCoordinateData = try JSONEncoder().encode(mutatedPayload(validPayload, latitude: 95.0))
        let emptySamplesData = try JSONEncoder().encode(mutatedPayload(validPayload, samples: []))

        for badData in [futureVersionData, unknownStrategyData, invalidCoordinateData, emptySamplesData] {
            assertIntegrityConflict {
                _ = try DrivingEnvironmentSnapshotPayload.decode(
                    badData,
                    expectedSessionID: sessionID,
                    expectedAccountIdentifier: Self.account,
                    expectedAccountFingerprint: Self.fingerprint
                )
            }
        }
    }

    /// `recordID`・`makeRecord`・`isOwnedRecord`・`validatedAsset` の正常系を検証します。
    ///
    /// 責務: 決定論的なレコード ID 形式、全 6 フィールド設定、所有判定、検証済みアセット返却を確認します。
    func testRecordCreationOwnershipAndValidatedAssetSuccess() throws {
        let sessionID = ConnectionSessionID()
        let digest = String(repeating: "a", count: 64)
        let fetchedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let assetURL = FileManager.default.temporaryDirectory.appendingPathComponent("payload-\(UUID().uuidString).json")
        try Data("{}".utf8).write(to: assetURL)
        defer { try? FileManager.default.removeItem(at: assetURL) }

        let recordID = DrivingEnvironmentSnapshotPayload.recordID(
            sessionID: sessionID,
            accountFingerprint: Self.fingerprint
        )
        XCTAssertEqual(
            recordID.recordName,
            "driving-environment-\(Self.fingerprint)-\(sessionID.rawValue.uuidString.lowercased())"
        )

        let record = DrivingEnvironmentSnapshotPayload.makeRecord(
            sessionID: sessionID,
            accountFingerprint: Self.fingerprint,
            manifestDigest: digest,
            fetchedAt: fetchedAt,
            assetURL: assetURL
        )
        XCTAssertTrue(DrivingEnvironmentSnapshotPayload.isOwnedRecord(record, accountFingerprint: Self.fingerprint))
        XCTAssertFalse(
            DrivingEnvironmentSnapshotPayload.isOwnedRecord(
                record,
                accountFingerprint: CloudKitRecordDigest.accountFingerprint(for: "account-beta")
            )
        )

        let validated = try DrivingEnvironmentSnapshotPayload.validatedAsset(
            from: record,
            expectedSessionID: sessionID,
            expectedAccountFingerprint: Self.fingerprint
        )
        XCTAssertEqual(validated, DrivingEnvironmentSnapshotPayload.ValidatedAsset(manifestDigest: digest, assetURL: assetURL))
    }

    /// `validatedAsset` が不正メタデータ・不正ダイジェスト・別レコード種別を拒否することを検証します。
    ///
    /// 責務: 形式版不一致・セッション不一致・ダイジェスト形式異常・`fetchedAt` や `payloadAsset` 欠落を拒否することを確認します。
    func testValidatedAssetRejectsInvalidMetadataAndRecordTypes() throws {
        let sessionID = ConnectionSessionID()
        let validDigest = String(repeating: "0", count: 64)
        let assetURL = FileManager.default.temporaryDirectory.appendingPathComponent("asset-\(UUID().uuidString).json")
        try Data("{}".utf8).write(to: assetURL)
        defer { try? FileManager.default.removeItem(at: assetURL) }

        func makeValidRecord() -> CKRecord {
            DrivingEnvironmentSnapshotPayload.makeRecord(
                sessionID: sessionID,
                accountFingerprint: Self.fingerprint,
                manifestDigest: validDigest,
                fetchedAt: Date(timeIntervalSince1970: 1_700_000_000),
                assetURL: assetURL
            )
        }

        let wrongType = CKRecord(recordType: "ConnectionSessionRawLog")
        wrongType[DrivingEnvironmentSnapshotPayload.accountFingerprintKey] = Self.fingerprint
        XCTAssertFalse(DrivingEnvironmentSnapshotPayload.isOwnedRecord(wrongType, accountFingerprint: Self.fingerprint))
        assertIntegrityConflict {
            _ = try DrivingEnvironmentSnapshotPayload.validatedAsset(
                from: wrongType,
                expectedSessionID: sessionID,
                expectedAccountFingerprint: Self.fingerprint
            )
        }

        let badCases: [(CKRecord) -> Void] = [
            { $0[DrivingEnvironmentSnapshotPayload.sessionIDKey] = ConnectionSessionID().rawValue.uuidString.lowercased() },
            { $0[DrivingEnvironmentSnapshotPayload.payloadFormatVersionKey] = NSNumber(value: 2) },
            { $0[DrivingEnvironmentSnapshotPayload.manifestDigestKey] = String(repeating: "A", count: 64) },
            { $0[DrivingEnvironmentSnapshotPayload.manifestDigestKey] = "short" },
            { $0[DrivingEnvironmentSnapshotPayload.fetchedAtKey] = nil },
            { $0[DrivingEnvironmentSnapshotPayload.payloadAssetKey] = nil }
        ]
        for mutate in badCases {
            let record = makeValidRecord()
            mutate(record)
            assertIntegrityConflict {
                _ = try DrivingEnvironmentSnapshotPayload.validatedAsset(
                    from: record,
                    expectedSessionID: sessionID,
                    expectedAccountFingerprint: Self.fingerprint
                )
            }
        }
    }

    // MARK: - Helpers

    /// テスト用スナップショットを構築します。
    ///
    /// 責務: 風向投影あり・なしの両サンプルを含む不変条件適合スナップショットを返します。
    private func makeSnapshot(
        sessionID: ConnectionSessionID,
        fetchedAt: Date = Date(timeIntervalSince1970: 1_700_001_000.25)
    ) throws -> DrivingEnvironmentSnapshot {
        let s0 = DrivingEnvironmentSample(
            sequence: 0,
            coordinate: try XCTUnwrap(GeoCoordinate(latitude: 35.6812, longitude: 139.7671)),
            observedAt: Date(timeIntervalSince1970: 1_700_000_000.5),
            distanceFromStartMeters: 0,
            headingDegrees: 45,
            temperatureCelsius: 21.5,
            humidityRatio: 0.55,
            pressureHectopascals: 1012.4,
            precipitationIntensityMillimetersPerHour: 0.0,
            windSpeedMetersPerSecond: 3.2,
            windDirectionDegrees: 90,
            conditionCode: "clear",
            symbolName: "sun.max",
            windProjection: DrivingEnvironmentWindProjection(
                headwindMetersPerSecond: 2.26,
                crosswindMetersPerSecond: 2.26,
                relativeAngleDegrees: 45
            )
        )
        let s1 = DrivingEnvironmentSample(
            sequence: 1,
            coordinate: try XCTUnwrap(GeoCoordinate(latitude: 35.7200, longitude: 139.8100)),
            observedAt: Date(timeIntervalSince1970: 1_700_000_300.5),
            distanceFromStartMeters: 5_000
        )
        return try XCTUnwrap(
            DrivingEnvironmentSnapshot(
                sessionID: sessionID,
                accountIdentifier: Self.account,
                fetchedAt: fetchedAt,
                samplingStrategy: .everyFiveKilometers,
                totalDistanceMeters: 5_000,
                samples: [s0, s1]
            )
        )
    }

    /// 一部フィールドを差し替えた異常系検証用ペイロードを作ります。
    ///
    /// 責務: 正常ペイロードから任意の 1 要素だけを壊した比較用データを作ります。
    private func mutatedPayload(
        _ base: DrivingEnvironmentSnapshotPayload,
        formatVersion: Int64? = nil,
        samplingStrategy: String? = nil,
        latitude: Double? = nil,
        samples: [DrivingEnvironmentSnapshotPayload.Sample]? = nil
    ) -> DrivingEnvironmentSnapshotPayload {
        let updatedSamples = samples ?? base.samples.map { sample in
            DrivingEnvironmentSnapshotPayload.Sample(
                sequence: sample.sequence,
                latitude: latitude ?? sample.latitude,
                longitude: sample.longitude,
                observedAtMicroseconds: sample.observedAtMicroseconds,
                distanceFromStartMeters: sample.distanceFromStartMeters,
                headingDegrees: sample.headingDegrees,
                temperatureCelsius: sample.temperatureCelsius,
                humidityRatio: sample.humidityRatio,
                pressureHectopascals: sample.pressureHectopascals,
                precipitationIntensityMillimetersPerHour: sample.precipitationIntensityMillimetersPerHour,
                windSpeedMetersPerSecond: sample.windSpeedMetersPerSecond,
                windDirectionDegrees: sample.windDirectionDegrees,
                conditionCode: sample.conditionCode,
                symbolName: sample.symbolName,
                windProjection: sample.windProjection
            )
        }
        return DrivingEnvironmentSnapshotPayload(
            formatVersion: formatVersion ?? base.formatVersion,
            sessionID: base.sessionID,
            accountFingerprint: base.accountFingerprint,
            fetchedAtMicroseconds: base.fetchedAtMicroseconds,
            samplingStrategy: samplingStrategy ?? base.samplingStrategy,
            totalDistanceMeters: base.totalDistanceMeters,
            samples: updatedSamples
        )
    }

    /// `DrivingEnvironmentError.integrityConflict` の送出を検証します。
    ///
    /// 責務: 期待エラーが `.integrityConflict` であることを確認します。
    private func assertIntegrityConflict(
        file: StaticString = #filePath,
        line: UInt = #line,
        _ operation: () throws -> Void
    ) {
        XCTAssertThrowsError(try operation(), file: file, line: line) { error in
            XCTAssertEqual(error as? DrivingEnvironmentError, .integrityConflict, file: file, line: line)
        }
    }
}
