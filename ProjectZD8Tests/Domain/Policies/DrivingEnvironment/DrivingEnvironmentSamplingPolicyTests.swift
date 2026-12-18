import XCTest
@testable import ProjectZD8

/// `DrivingEnvironmentSamplingPolicy` の距離ベースサンプリング・精度フィルタ・方位補完を検証します。
final class DrivingEnvironmentSamplingPolicyTests: XCTestCase {
    private let policy = DrivingEnvironmentSamplingPolicy()
    private let distanceCalculator = GeoDistanceCalculator()
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    /// `LocationFix` のテストデータを組み立てます。
    ///
    /// 責務: テストごとに変化する座標・精度・方位・時刻だけを指定して有効な `LocationFix` を生成します。
    private func makeFix(
        latitude: Double,
        longitude: Double,
        accuracy: Double = 10.0,
        courseDegrees: Double? = nil,
        secondsOffset: TimeInterval = 0,
        monotonicNanoseconds: UInt64 = 0
    ) throws -> LocationFix {
        try XCTUnwrap(
            LocationFix(
                latitude: latitude,
                longitude: longitude,
                altitudeMeters: nil,
                horizontalAccuracyMeters: accuracy,
                verticalAccuracyMeters: nil,
                speedMetersPerSecond: nil,
                courseDegrees: courseDegrees,
                observedAt: baseDate.addingTimeInterval(secondsOffset),
                monotonicNanoseconds: monotonicNanoseconds
            )
        )
    }

    /// 開始座標から真北へ指定メートル進んだ座標を返します。
    ///
    /// 責務: `GeoDistanceCalculator` の正距円筒近似と整合するテスト座標を生成します。
    private func northCoordinate(from origin: GeoCoordinate, meters: Double) throws -> GeoCoordinate {
        let deltaLatitude = meters / GeoBoundingBox.metersPerDegree
        return try XCTUnwrap(GeoCoordinate(latitude: origin.latitude + deltaLatitude, longitude: origin.longitude))
    }

    /// 空配列の入力に対して `nil` を返すことを検証します。
    ///
    /// 責務: サンプル 0 件時にフォールバック地点を作らず `nil` とすることを確かめます。
    func testEmptyFixesReturnsNil() {
        XCTAssertNil(policy.makePlan(from: [LocationFix]()))
        XCTAssertNil(policy.makePlan(from: [ConnectionSessionLocationSample]()))
    }

    /// 水平精度 100 m を超える位置サンプルが除外されることを検証します。
    ///
    /// 責務: 100.1 m のみの場合は `nil`、100.0 m 境界と混在時は 100.0 m のみ採用されることを確かめます。
    func testFiltersOutFixesExceedingMaximumHorizontalAccuracy() throws {
        let tooInaccurate = try makeFix(latitude: 35.0, longitude: 139.0, accuracy: 100.1, monotonicNanoseconds: 1)
        XCTAssertNil(policy.makePlan(from: [tooInaccurate]))

        let start = try makeFix(latitude: 35.0, longitude: 139.0, accuracy: 100.0, secondsOffset: 0, monotonicNanoseconds: 10)
        let ignoredMiddle = try makeFix(
            latitude: 35.5,
            longitude: 139.0,
            accuracy: 100.01,
            secondsOffset: 100,
            monotonicNanoseconds: 20
        )
        let validEndCoord = try northCoordinate(from: GeoCoordinate(latitude: 35.0, longitude: 139.0)!, meters: 6_000.0)
        let end = try makeFix(
            latitude: validEndCoord.latitude,
            longitude: validEndCoord.longitude,
            accuracy: 25.0,
            secondsOffset: 200,
            monotonicNanoseconds: 30
        )

        let plan = try XCTUnwrap(policy.makePlan(from: [start, ignoredMiddle, end]))
        XCTAssertEqual(plan.strategy, .everyFiveKilometers)
        XCTAssertEqual(plan.totalDistanceMeters, 6_000.0, accuracy: 1e-3)
        XCTAssertEqual(plan.points.count, 2)
        XCTAssertEqual(plan.points.map(\.distanceFromStartMeters), [0.0, 5_000.0])
    }

    /// 有効点が 1 点のみの場合に距離 0 m の 1 点計画を返すことを検証します。
    ///
    /// 責務: 単一点で戦略 `.everyFiveKilometers`・総距離 0・`sequence == 0` となることを確かめます。
    func testSingleFixReturnsSingleZeroDistancePoint() throws {
        let fix = try makeFix(latitude: 35.1, longitude: 139.2, courseDegrees: 120.0, monotonicNanoseconds: 1)
        let plan = try XCTUnwrap(policy.makePlan(from: [fix]))

        XCTAssertEqual(plan.strategy, .everyFiveKilometers)
        XCTAssertEqual(plan.totalDistanceMeters, 0.0, accuracy: 1e-9)
        XCTAssertEqual(plan.points.count, 1)
        XCTAssertEqual(plan.points[0].sequence, 0)
        XCTAssertEqual(plan.points[0].distanceFromStartMeters, 0.0, accuracy: 1e-9)
        XCTAssertEqual(plan.points[0].headingDegrees, 120.0)
    }

    /// 同地点での長時間停車で時間経過によってサンプル数が増えないことを検証します。
    ///
    /// 責務: 2 時間分の同一点を投入しても距離ベースで 1 点のみとなり方位は `nil` になることを確かめます。
    func testStationaryLongDurationDoesNotIncreaseSampleCount() throws {
        let fixes = try (0..<120).map { minute in
            try makeFix(
                latitude: 35.6812,
                longitude: 139.7671,
                secondsOffset: TimeInterval(minute * 60),
                monotonicNanoseconds: UInt64(minute + 1) * 1_000_000_000
            )
        }

        let plan = try XCTUnwrap(policy.makePlan(from: fixes))
        XCTAssertEqual(plan.strategy, .everyFiveKilometers)
        XCTAssertEqual(plan.totalDistanceMeters, 0.0, accuracy: 1e-9)
        XCTAssertEqual(plan.points.count, 1)
        XCTAssertNil(plan.points[0].headingDegrees)
    }

    /// 12 km 走行時に 0 / 5 / 10 km の 3 点と補間座標・補間時刻が得られることを検証します。
    ///
    /// 責務: 50 km 以下戦略で 5 km 刻み点の数・距離・座標および時刻の線形補間が正確であることを確かめます。
    func testTwelveKilometersProducesThreeSamplesWithInterpolatedLocationAndTime() throws {
        let origin = try XCTUnwrap(GeoCoordinate(latitude: 35.0, longitude: 139.0))
        let end = try northCoordinate(from: origin, meters: 12_000.0)
        let fixes = [
            try makeFix(latitude: origin.latitude, longitude: origin.longitude, secondsOffset: 0, monotonicNanoseconds: 1),
            try makeFix(latitude: end.latitude, longitude: end.longitude, secondsOffset: 1_200, monotonicNanoseconds: 2)
        ]

        let plan = try XCTUnwrap(policy.makePlan(from: fixes))
        XCTAssertEqual(plan.strategy, .everyFiveKilometers)
        XCTAssertEqual(plan.totalDistanceMeters, 12_000.0, accuracy: 1e-3)
        XCTAssertEqual(plan.points.count, 3)
        XCTAssertEqual(plan.points.map(\.sequence), [0, 1, 2])
        XCTAssertEqual(plan.points.map(\.distanceFromStartMeters), [0.0, 5_000.0, 10_000.0])

        XCTAssertEqual(plan.points[0].observedAt, baseDate)
        XCTAssertEqual(plan.points[1].observedAt.timeIntervalSince(baseDate), 500.0, accuracy: 1e-3)
        XCTAssertEqual(plan.points[2].observedAt.timeIntervalSince(baseDate), 1_000.0, accuracy: 1e-3)

        let expectedFiveKmLat = origin.latitude + (5_000.0 / GeoBoundingBox.metersPerDegree)
        XCTAssertEqual(plan.points[1].coordinate.latitude, expectedFiveKmLat, accuracy: 1e-7)
        XCTAssertEqual(plan.points[1].coordinate.longitude, origin.longitude, accuracy: 1e-7)
    }

    /// 50 km ちょうど（以下）では 5 km 刻み 10 点となり、50 km 超過で均等 10 分割へ切り替わることを検証します。
    ///
    /// 責務: `distanceThresholdMeters`（50,000 m）境界での戦略切替と上限 10 点を確かめます。
    func testFiftyKilometersThresholdSwitchesStrategyAtBoundary() throws {
        let origin = try XCTUnwrap(GeoCoordinate(latitude: 35.0, longitude: 139.0))
        let atThreshold = try northCoordinate(from: origin, meters: 50_000.0)
        let thresholdPlan = try XCTUnwrap(
            policy.makePlan(from: [
                try makeFix(latitude: origin.latitude, longitude: origin.longitude, secondsOffset: 0, monotonicNanoseconds: 1),
                try makeFix(latitude: atThreshold.latitude, longitude: atThreshold.longitude, secondsOffset: 2_500, monotonicNanoseconds: 2)
            ])
        )
        XCTAssertLessThanOrEqual(thresholdPlan.totalDistanceMeters, DrivingEnvironmentSamplingPolicy.distanceThresholdMeters)
        XCTAssertEqual(thresholdPlan.strategy, .everyFiveKilometers)
        XCTAssertEqual(thresholdPlan.points.count, 10)
        XCTAssertEqual(thresholdPlan.points.map(\.distanceFromStartMeters), stride(from: 0.0, through: 45_000.0, by: 5_000.0).map { $0 })

        let justOver = try northCoordinate(from: origin, meters: 50_001.0)
        let overPlan = try XCTUnwrap(
            policy.makePlan(from: [
                try makeFix(latitude: origin.latitude, longitude: origin.longitude, secondsOffset: 0, monotonicNanoseconds: 1),
                try makeFix(latitude: justOver.latitude, longitude: justOver.longitude, secondsOffset: 2_501, monotonicNanoseconds: 2)
            ])
        )
        XCTAssertGreaterThan(overPlan.totalDistanceMeters, DrivingEnvironmentSamplingPolicy.distanceThresholdMeters)
        XCTAssertEqual(overPlan.strategy, .tenEqualDivisions)
        XCTAssertEqual(overPlan.points.count, 10)
        XCTAssertEqual(overPlan.points.last?.distanceFromStartMeters ?? -1, overPlan.totalDistanceMeters, accuracy: 1e-9)
    }

    /// 100 km 走行時に出発点から終点まで均等 10 分割・終点含む 10 点が生成されることを検証します。
    ///
    /// 責務: 50 km 超で `.tenEqualDivisions`・連番 0...9・各区間 100/9 km・終点一致を確認します。
    func testOneHundredKilometersUsesTenEqualDivisionsIncludingEndpoint() throws {
        let origin = try XCTUnwrap(GeoCoordinate(latitude: 35.0, longitude: 139.0))
        let end = try northCoordinate(from: origin, meters: 100_000.0)
        let plan = try XCTUnwrap(
            policy.makePlan(from: [
                try makeFix(latitude: origin.latitude, longitude: origin.longitude, secondsOffset: 0, monotonicNanoseconds: 1),
                try makeFix(latitude: end.latitude, longitude: end.longitude, secondsOffset: 3_600, monotonicNanoseconds: 2)
            ])
        )

        XCTAssertEqual(plan.strategy, .tenEqualDivisions)
        XCTAssertEqual(plan.points.count, 10)
        XCTAssertEqual(plan.points.map(\.sequence), Array(0..<10))
        XCTAssertEqual(plan.points[0].distanceFromStartMeters, 0.0, accuracy: 1e-9)
        XCTAssertEqual(plan.points[9].distanceFromStartMeters, plan.totalDistanceMeters, accuracy: 1e-9)
        XCTAssertEqual(plan.points[9].observedAt, baseDate.addingTimeInterval(3_600))

        let step = plan.totalDistanceMeters / 9.0
        for index in 0..<10 {
            XCTAssertEqual(plan.points[index].distanceFromStartMeters, step * Double(index), accuracy: 1e-6)
        }
    }

    /// `courseDegrees` 欠損時に座標差分から進行方位を補完し、静止点のみでは `nil` になることを検証します。
    ///
    /// 責務: 真東走行（方位 90°）で同一点跨ぎを含んでも `GeoDistanceCalculator.bearingDegrees` 相当の方位が補完されることを確かめます。
    func testMissingCourseUsesBearingComplementAcrossStationaryAnchor() throws {
        let startCoord = try XCTUnwrap(GeoCoordinate(latitude: 35.0, longitude: 139.0))
        let midCoord = try XCTUnwrap(GeoCoordinate(latitude: 35.0, longitude: 139.04))
        let endCoord = try XCTUnwrap(GeoCoordinate(latitude: 35.0, longitude: 139.08))
        let expectedBearing = try XCTUnwrap(distanceCalculator.bearingDegrees(from: startCoord, to: endCoord))

        let fixes = [
            try makeFix(latitude: startCoord.latitude, longitude: startCoord.longitude, courseDegrees: nil, secondsOffset: 0, monotonicNanoseconds: 1),
            try makeFix(latitude: startCoord.latitude, longitude: startCoord.longitude, courseDegrees: nil, secondsOffset: 5, monotonicNanoseconds: 2),
            try makeFix(latitude: midCoord.latitude, longitude: midCoord.longitude, courseDegrees: nil, secondsOffset: 200, monotonicNanoseconds: 3),
            try makeFix(latitude: endCoord.latitude, longitude: endCoord.longitude, courseDegrees: nil, secondsOffset: 400, monotonicNanoseconds: 4)
        ]

        let plan = try XCTUnwrap(policy.makePlan(from: fixes))
        XCTAssertGreaterThanOrEqual(plan.points.count, 2)
        for point in plan.points {
            let heading = try XCTUnwrap(point.headingDegrees)
            XCTAssertEqual(heading, expectedBearing, accuracy: 0.1)
        }
    }

    /// 逆順入力された位置観測が単調時計・観測時刻で整列されて距離計算されることを検証します。
    ///
    /// 責務: 入力配列の並び順に依存せず時系列順で累積距離が計算されることを確かめます。
    func testSortsOutOfOrderFixesBeforeSampling() throws {
        let origin = try XCTUnwrap(GeoCoordinate(latitude: 35.0, longitude: 139.0))
        let mid = try northCoordinate(from: origin, meters: 3_000.0)
        let end = try northCoordinate(from: origin, meters: 6_000.0)

        let fixes = [
            try makeFix(latitude: end.latitude, longitude: end.longitude, courseDegrees: 0.0, secondsOffset: 600, monotonicNanoseconds: 30),
            try makeFix(latitude: origin.latitude, longitude: origin.longitude, courseDegrees: 0.0, secondsOffset: 0, monotonicNanoseconds: 10),
            try makeFix(latitude: mid.latitude, longitude: mid.longitude, courseDegrees: 0.0, secondsOffset: 300, monotonicNanoseconds: 20)
        ]

        let plan = try XCTUnwrap(policy.makePlan(from: fixes))
        XCTAssertEqual(plan.totalDistanceMeters, 6_000.0, accuracy: 1e-3)
        XCTAssertEqual(plan.points.count, 2)
        XCTAssertEqual(plan.points[0].coordinate.latitude, origin.latitude, accuracy: 1e-9)
        XCTAssertEqual(plan.points[1].observedAt.timeIntervalSince(baseDate), 500.0, accuracy: 1e-3)
    }

    /// `ConnectionSessionLocationSample` 版の `makePlan(from:)` が同一単調時刻・同一観測時刻時に連番順で整列することを検証します。
    ///
    /// 責務: `monotonicNanoseconds` と `observedAt` が同一のサンプル群を `sequence` 昇順のみで並べて計画生成することを確かめます。
    func testMakePlanFromConnectionSessionSamplesSortsByMonotonicAndSequence() throws {
        let origin = try XCTUnwrap(GeoCoordinate(latitude: 35.0, longitude: 139.0))
        let mid = try northCoordinate(from: origin, meters: 3_000.0)
        let end = try northCoordinate(from: origin, meters: 6_000.0)

        let samples = [
            ConnectionSessionLocationSample(
                sequence: 3,
                fix: try makeFix(latitude: end.latitude, longitude: end.longitude, secondsOffset: 0, monotonicNanoseconds: 100)
            ),
            ConnectionSessionLocationSample(
                sequence: 1,
                fix: try makeFix(latitude: origin.latitude, longitude: origin.longitude, secondsOffset: 0, monotonicNanoseconds: 100)
            ),
            ConnectionSessionLocationSample(
                sequence: 2,
                fix: try makeFix(latitude: mid.latitude, longitude: mid.longitude, secondsOffset: 0, monotonicNanoseconds: 100)
            )
        ]

        let plan = try XCTUnwrap(policy.makePlan(from: samples))
        let expectedFiveKmLat = origin.latitude + (5_000.0 / GeoBoundingBox.metersPerDegree)
        XCTAssertEqual(plan.totalDistanceMeters, 6_000.0, accuracy: 1e-3)
        XCTAssertEqual(plan.points.count, 2)
        XCTAssertEqual(plan.points[0].coordinate.latitude, origin.latitude, accuracy: 1e-9)
        XCTAssertEqual(plan.points[1].distanceFromStartMeters, 5_000.0, accuracy: 1e-9)
        XCTAssertEqual(plan.points[1].coordinate.latitude, expectedFiveKmLat, accuracy: 1e-7)
    }

    /// 終点で `courseDegrees` が欠損している場合に座標差分で進行方位を補完することを検証します。
    ///
    /// 責務: 10 km を超える終端座標（10,050 m）で 3 点（0 / 5 / 10 km）を生成し真北 0° の方位が補完されること、
    /// および 50 km 超の終端静止ノードでも後方探索により 0° が補完されることを確かめます。
    func testEndpointWithoutCourseUsesBackwardBearing() throws {
        let origin = try XCTUnwrap(GeoCoordinate(latitude: 35.0, longitude: 139.0))
        let end = try northCoordinate(from: origin, meters: 10_050.0)
        let fixes = [
            try makeFix(latitude: origin.latitude, longitude: origin.longitude, courseDegrees: nil, secondsOffset: 0, monotonicNanoseconds: 1),
            try makeFix(latitude: end.latitude, longitude: end.longitude, courseDegrees: nil, secondsOffset: 500, monotonicNanoseconds: 2),
            try makeFix(latitude: end.latitude, longitude: end.longitude, courseDegrees: nil, secondsOffset: 600, monotonicNanoseconds: 3)
        ]

        let plan = try XCTUnwrap(policy.makePlan(from: fixes))
        XCTAssertEqual(plan.points.count, 3)
        XCTAssertEqual(plan.points.map(\.distanceFromStartMeters), [0.0, 5_000.0, 10_000.0])
        let endHeading = try XCTUnwrap(plan.points[2].headingDegrees)
        XCTAssertEqual(endHeading, 0.0, accuracy: 1e-6)

        // 50 km 超戦略では末尾点が総距離ノード（前方に有意移動のない終端静止点）に一致し、後方探索で補完されます。
        let longEnd = try northCoordinate(from: origin, meters: 60_000.0)
        let longPlan = try XCTUnwrap(
            policy.makePlan(from: [
                try makeFix(latitude: origin.latitude, longitude: origin.longitude, courseDegrees: nil, secondsOffset: 0, monotonicNanoseconds: 1),
                try makeFix(latitude: longEnd.latitude, longitude: longEnd.longitude, courseDegrees: nil, secondsOffset: 2_000, monotonicNanoseconds: 2),
                try makeFix(latitude: longEnd.latitude, longitude: longEnd.longitude, courseDegrees: nil, secondsOffset: 2_100, monotonicNanoseconds: 3)
            ])
        )
        XCTAssertEqual(longPlan.strategy, .tenEqualDivisions)
        XCTAssertEqual(longPlan.points.count, 10)
        let longEndHeading = try XCTUnwrap(longPlan.points.last?.headingDegrees)
        XCTAssertEqual(longEndHeading, 0.0, accuracy: 1e-6)
    }
}
