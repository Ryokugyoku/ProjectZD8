import XCTest
@testable import ProjectZD8

/// `DrivingEnvironmentSnapshot` の生成時不変条件と `Codable` 復元時検証を検証します。
final class DrivingEnvironmentSnapshotTests: XCTestCase {
    private let sessionID = ConnectionSessionID()
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    /// 指定連番のテスト用サンプル配列を生成します。
    ///
    /// 責務: `DrivingEnvironmentSnapshot` の件数・連番境界テストに必要なサンプル列を構築します。
    private func makeSamples(sequences: [Int]) throws -> [DrivingEnvironmentSample] {
        let coordinate = try XCTUnwrap(GeoCoordinate(latitude: 35.6812, longitude: 139.7671))
        return sequences.enumerated().map { index, sequence in
            DrivingEnvironmentSample(
                sequence: sequence,
                coordinate: coordinate,
                observedAt: baseDate.addingTimeInterval(TimeInterval(index * 60)),
                distanceFromStartMeters: Double(index) * 5_000.0,
                headingDegrees: 90.0,
                temperatureCelsius: 20.0
            )
        }
    }

    /// 最小 1 件および最大 10 件かつ距離 0 以上の有効入力で生成できることを検証します。
    ///
    /// 責務: 境界値（1 件・10 件・距離 0.0 m）でプロパティがそのまま保持されることを確かめます。
    func testInitSucceedsForValidBoundaryCountsAndDistances() throws {
        let oneSample = try makeSamples(sequences: [0])
        let zeroDistanceSnapshot = try XCTUnwrap(
            DrivingEnvironmentSnapshot(
                sessionID: sessionID,
                accountIdentifier: "account-1",
                fetchedAt: baseDate,
                samplingStrategy: .everyFiveKilometers,
                totalDistanceMeters: 0.0,
                samples: oneSample
            )
        )
        XCTAssertEqual(zeroDistanceSnapshot.sessionID, sessionID)
        XCTAssertEqual(zeroDistanceSnapshot.accountIdentifier, "account-1")
        XCTAssertEqual(zeroDistanceSnapshot.totalDistanceMeters, 0.0)
        XCTAssertEqual(zeroDistanceSnapshot.samples, oneSample)

        let tenSamples = try makeSamples(sequences: Array(0..<10))
        let tenSampleSnapshot = try XCTUnwrap(
            DrivingEnvironmentSnapshot(
                sessionID: sessionID,
                accountIdentifier: "account-1",
                fetchedAt: baseDate,
                samplingStrategy: .tenEqualDivisions,
                totalDistanceMeters: 80_000.0,
                samples: tenSamples
            )
        )
        XCTAssertEqual(tenSampleSnapshot.samples.count, 10)
        XCTAssertEqual(tenSampleSnapshot.samplingStrategy, .tenEqualDivisions)
    }

    /// 空または空白のみのアカウント識別子を拒否することを検証します。
    ///
    /// 責務: アカウント境界のない不正スナップショットが生成されないことを確かめます。
    func testInitRejectsEmptyOrWhitespaceAccountIdentifier() throws {
        let samples = try makeSamples(sequences: [0])
        for invalidAccount in ["", "   ", "\n\t "] {
            XCTAssertNil(
                DrivingEnvironmentSnapshot(
                    sessionID: sessionID,
                    accountIdentifier: invalidAccount,
                    fetchedAt: baseDate,
                    samplingStrategy: .everyFiveKilometers,
                    totalDistanceMeters: 1_000.0,
                    samples: samples
                )
            )
        }
    }

    /// 負の距離および非有限の総移動距離を拒否することを検証します。
    ///
    /// 責務: `-0.01`・`NaN`・`±infinity` の総距離で `init?` が `nil` を返すことを確かめます。
    func testInitRejectsNegativeOrNonFiniteTotalDistance() throws {
        let samples = try makeSamples(sequences: [0])
        for invalidDistance in [-0.01, -100.0, Double.nan, Double.infinity, -Double.infinity] {
            XCTAssertNil(
                DrivingEnvironmentSnapshot(
                    sessionID: sessionID,
                    accountIdentifier: "account-1",
                    fetchedAt: baseDate,
                    samplingStrategy: .everyFiveKilometers,
                    totalDistanceMeters: invalidDistance,
                    samples: samples
                )
            )
        }
    }

    /// サンプル件数 0 件および 11 件（上限超過）を拒否することを検証します。
    ///
    /// 責務: 1〜10 件の不変条件に反するサンプル数で `nil` が返ることを確かめます。
    func testInitRejectsZeroOrMoreThanTenSamples() throws {
        XCTAssertNil(
            DrivingEnvironmentSnapshot(
                sessionID: sessionID,
                accountIdentifier: "account-1",
                fetchedAt: baseDate,
                samplingStrategy: .everyFiveKilometers,
                totalDistanceMeters: 0.0,
                samples: []
            )
        )

        let elevenSamples = try makeSamples(sequences: Array(0..<11))
        XCTAssertNil(
            DrivingEnvironmentSnapshot(
                sessionID: sessionID,
                accountIdentifier: "account-1",
                fetchedAt: baseDate,
                samplingStrategy: .tenEqualDivisions,
                totalDistanceMeters: 100_000.0,
                samples: elevenSamples
            )
        )
    }

    /// 負の `sequence` や厳密昇順でない `sequence` を拒否することを検証します。
    ///
    /// 責務: `[-1]`・`[0, 0]`・`[0, 2, 1]` の連番違反で `nil` が返ることを確かめます。
    func testInitRejectsNegativeOrNonStrictlyIncreasingSequences() throws {
        for invalidSequences in [[-1], [0, 0], [0, 2, 1], [2, 1]] {
            let samples = try makeSamples(sequences: invalidSequences)
            XCTAssertNil(
                DrivingEnvironmentSnapshot(
                    sessionID: sessionID,
                    accountIdentifier: "account-1",
                    fetchedAt: baseDate,
                    samplingStrategy: .everyFiveKilometers,
                    totalDistanceMeters: 5_000.0,
                    samples: samples
                ),
                "不正な連番 \(invalidSequences) が拒否されませんでした"
            )
        }
    }

    /// `Codable` ラウンドトリップでスナップショットが完全に復元されることを検証します。
    ///
    /// 責務: 符号化・復号後も戦略・総距離・全サンプルが一致することを確かめます。
    func testCodableRoundTripPreservesSnapshot() throws {
        let samples = try makeSamples(sequences: [0, 1, 2])
        let snapshot = try XCTUnwrap(
            DrivingEnvironmentSnapshot(
                sessionID: sessionID,
                accountIdentifier: "account-roundtrip",
                fetchedAt: baseDate,
                samplingStrategy: .everyFiveKilometers,
                totalDistanceMeters: 12_500.0,
                samples: samples
            )
        )

        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(DrivingEnvironmentSnapshot.self, from: data)
        XCTAssertEqual(decoded, snapshot)
    }

    /// デコード時に不変条件を満たさない JSON を拒否することを検証します。
    ///
    /// 責務: 空アカウント・0 件サンプル・非昇順連番の JSON に対して `DecodingError.dataCorrupted` が発生することを確かめます。
    func testDecodeRejectsSnapshotViolatingInvariants() throws {
        let valid = try XCTUnwrap(
            DrivingEnvironmentSnapshot(
                sessionID: sessionID,
                accountIdentifier: "account-1",
                fetchedAt: baseDate,
                samplingStrategy: .everyFiveKilometers,
                totalDistanceMeters: 5_000.0,
                samples: try makeSamples(sequences: [0, 1])
            )
        )
        let validData = try JSONEncoder().encode(valid)
        let baseObject = try XCTUnwrap(try JSONSerialization.jsonObject(with: validData) as? [String: Any])

        var emptyAccount = baseObject
        emptyAccount["accountIdentifier"] = "  "

        var emptySamples = baseObject
        emptySamples["samples"] = []

        var duplicateSequence = baseObject
        if var array = baseObject["samples"] as? [[String: Any]], array.count == 2 {
            array[1]["sequence"] = 0
            duplicateSequence["samples"] = array
        }

        for mutated in [emptyAccount, emptySamples, duplicateSequence] {
            let data = try JSONSerialization.data(withJSONObject: mutated)
            XCTAssertThrowsError(try JSONDecoder().decode(DrivingEnvironmentSnapshot.self, from: data)) { error in
                guard case DecodingError.dataCorrupted = error else {
                    return XCTFail("期待した DecodingError.dataCorrupted ではない: \(error)")
                }
            }
        }
    }
}
