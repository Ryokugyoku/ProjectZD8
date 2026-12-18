import XCTest
@testable import ProjectZD8

/// `DrivingEnvironmentWindProjectionPolicy` と `DrivingEnvironmentWindProjection` の投影計算と境界条件を検証します。
final class DrivingEnvironmentWindProjectionPolicyTests: XCTestCase {
    private let policy = DrivingEnvironmentWindProjectionPolicy()

    /// 真向かい風（風向と進行方位が一致）の投影成分が正しく算出されることを検証します。
    ///
    /// 責務: `headwind == windSpeed`、`tailwind == -windSpeed`、`crosswind == 0`、`relativeAngle == 0` を確かめます。
    func testHeadwindWhenWindDirectionMatchesHeading() throws {
        let projection = try XCTUnwrap(
            policy.project(
                headingDegrees: 90.0,
                windSpeedMetersPerSecond: 10.0,
                windDirectionDegrees: 90.0
            )
        )

        XCTAssertEqual(projection.headwindMetersPerSecond, 10.0, accuracy: 1e-9)
        XCTAssertEqual(projection.tailwindMetersPerSecond, -10.0, accuracy: 1e-9)
        XCTAssertEqual(projection.crosswindMetersPerSecond, 0.0, accuracy: 1e-9)
        XCTAssertEqual(projection.crosswindMagnitudeMetersPerSecond, 0.0, accuracy: 1e-9)
        XCTAssertEqual(projection.relativeAngleDegrees, 0.0, accuracy: 1e-9)
    }

    /// 追い風（風向と進行方位が 180 度差）の投影成分が負の向かい風になることを検証します。
    ///
    /// 責務: `headwind == -windSpeed`、`tailwind == windSpeed`、`crosswind == 0`、`relativeAngle == 180` を確かめます。
    func testTailwindWhenWindDirectionIsOppositeToHeading() throws {
        let projection = try XCTUnwrap(
            policy.project(
                headingDegrees: 45.0,
                windSpeedMetersPerSecond: 12.0,
                windDirectionDegrees: 225.0
            )
        )

        XCTAssertEqual(projection.headwindMetersPerSecond, -12.0, accuracy: 1e-9)
        XCTAssertEqual(projection.tailwindMetersPerSecond, 12.0, accuracy: 1e-9)
        XCTAssertEqual(projection.crosswindMetersPerSecond, 0.0, accuracy: 1e-9)
        XCTAssertEqual(projection.crosswindMagnitudeMetersPerSecond, 0.0, accuracy: 1e-9)
        XCTAssertEqual(projection.relativeAngleDegrees, 180.0, accuracy: 1e-9)
    }

    /// 右横風（進行方位 +90 度）の投影成分が正の横風になることを検証します。
    ///
    /// 責務: `headwind == 0`、`crosswind == +windSpeed`、`crosswindMagnitude == windSpeed`、`relativeAngle == 90` を確かめます。
    func testRightCrosswindWhenWindComesFromPlus90Degrees() throws {
        let projection = try XCTUnwrap(
            policy.project(
                headingDegrees: 0.0,
                windSpeedMetersPerSecond: 8.5,
                windDirectionDegrees: 90.0
            )
        )

        XCTAssertEqual(projection.headwindMetersPerSecond, 0.0, accuracy: 1e-9)
        XCTAssertEqual(projection.tailwindMetersPerSecond, 0.0, accuracy: 1e-9)
        XCTAssertEqual(projection.crosswindMetersPerSecond, 8.5, accuracy: 1e-9)
        XCTAssertEqual(projection.crosswindMagnitudeMetersPerSecond, 8.5, accuracy: 1e-9)
        XCTAssertEqual(projection.relativeAngleDegrees, 90.0, accuracy: 1e-9)
    }

    /// 左横風（進行方位 -90 度 / 270 度）の投影成分が負の横風になることを検証します。
    ///
    /// 責務: 符号付き横風が負値となり、絶対値 `crosswindMagnitudeMetersPerSecond` は正になることを確かめます。
    func testLeftCrosswindWhenWindComesFromMinus90Degrees() throws {
        let projectionFromNorth = try XCTUnwrap(
            policy.project(
                headingDegrees: 0.0,
                windSpeedMetersPerSecond: 8.5,
                windDirectionDegrees: 270.0
            )
        )
        XCTAssertEqual(projectionFromNorth.headwindMetersPerSecond, 0.0, accuracy: 1e-9)
        XCTAssertEqual(projectionFromNorth.crosswindMetersPerSecond, -8.5, accuracy: 1e-9)
        XCTAssertEqual(projectionFromNorth.crosswindMagnitudeMetersPerSecond, 8.5, accuracy: 1e-9)
        XCTAssertEqual(projectionFromNorth.relativeAngleDegrees, 90.0, accuracy: 1e-9)

        let projectionFromEast = try XCTUnwrap(
            policy.project(
                headingDegrees: 30.0,
                windSpeedMetersPerSecond: 6.0,
                windDirectionDegrees: 300.0
            )
        )
        XCTAssertEqual(projectionFromEast.headwindMetersPerSecond, 0.0, accuracy: 1e-9)
        XCTAssertEqual(projectionFromEast.crosswindMetersPerSecond, -6.0, accuracy: 1e-9)
        XCTAssertEqual(projectionFromEast.crosswindMagnitudeMetersPerSecond, 6.0, accuracy: 1e-9)
        XCTAssertEqual(projectionFromEast.relativeAngleDegrees, 90.0, accuracy: 1e-9)
    }

    /// 斜め 45 度の風が向かい風成分と横風成分に cos / sin で分解されることを検証します。
    ///
    /// 責務: 右斜め前（+45°）と左斜め前（-45°）の符号と大きさを確かめます。
    func testDiagonal45DegreeWindSplitsIntoCosAndSinComponents() throws {
        let speed = 10.0
        let expectedComponent = speed / 2.0.squareRoot()

        let rightDiagonal = try XCTUnwrap(
            policy.project(headingDegrees: 10.0, windSpeedMetersPerSecond: speed, windDirectionDegrees: 55.0)
        )
        XCTAssertEqual(rightDiagonal.headwindMetersPerSecond, expectedComponent, accuracy: 1e-9)
        XCTAssertEqual(rightDiagonal.tailwindMetersPerSecond, -expectedComponent, accuracy: 1e-9)
        XCTAssertEqual(rightDiagonal.crosswindMetersPerSecond, expectedComponent, accuracy: 1e-9)
        XCTAssertEqual(rightDiagonal.crosswindMagnitudeMetersPerSecond, expectedComponent, accuracy: 1e-9)
        XCTAssertEqual(rightDiagonal.relativeAngleDegrees, 45.0, accuracy: 1e-9)

        let leftDiagonal = try XCTUnwrap(
            policy.project(headingDegrees: 0.0, windSpeedMetersPerSecond: speed, windDirectionDegrees: 315.0)
        )
        XCTAssertEqual(leftDiagonal.headwindMetersPerSecond, expectedComponent, accuracy: 1e-9)
        XCTAssertEqual(leftDiagonal.crosswindMetersPerSecond, -expectedComponent, accuracy: 1e-9)
        XCTAssertEqual(leftDiagonal.crosswindMagnitudeMetersPerSecond, expectedComponent, accuracy: 1e-9)
        XCTAssertEqual(leftDiagonal.relativeAngleDegrees, 45.0, accuracy: 1e-9)
    }

    /// 360 度境界をまたぐ進行方位と風向でも連続した投影結果が得られることを検証します。
    ///
    /// 責務: 355° と 5° の組み合わせおよび 0°・359.9° 境界で最短角 10° として投影されることを確かめます。
    func testWrapAround360DegreeBoundary() throws {
        let speed = 10.0
        let expectedHeadwind = speed * cos(10.0 * Double.pi / 180.0)
        let expectedCrosswind = speed * sin(10.0 * Double.pi / 180.0)

        let rightWrap = try XCTUnwrap(
            policy.project(headingDegrees: 355.0, windSpeedMetersPerSecond: speed, windDirectionDegrees: 5.0)
        )
        XCTAssertEqual(rightWrap.headwindMetersPerSecond, expectedHeadwind, accuracy: 1e-9)
        XCTAssertEqual(rightWrap.crosswindMetersPerSecond, expectedCrosswind, accuracy: 1e-9)
        XCTAssertEqual(rightWrap.relativeAngleDegrees, 10.0, accuracy: 1e-9)

        let leftWrap = try XCTUnwrap(
            policy.project(headingDegrees: 5.0, windSpeedMetersPerSecond: speed, windDirectionDegrees: 355.0)
        )
        XCTAssertEqual(leftWrap.headwindMetersPerSecond, expectedHeadwind, accuracy: 1e-9)
        XCTAssertEqual(leftWrap.crosswindMetersPerSecond, -expectedCrosswind, accuracy: 1e-9)
        XCTAssertEqual(leftWrap.relativeAngleDegrees, 10.0, accuracy: 1e-9)

        let upperEdge = try XCTUnwrap(
            policy.project(headingDegrees: 359.9, windSpeedMetersPerSecond: 5.0, windDirectionDegrees: 0.0)
        )
        XCTAssertEqual(upperEdge.relativeAngleDegrees, 0.1, accuracy: 1e-9)
    }

    /// 風速 0 m/s の場合に有効なゼロ投影成分を返すことを検証します。
    ///
    /// 責務: 無風状態（0.0 m/s）が欠損扱いにならず各成分 0 で返ることを確かめます。
    func testZeroWindSpeedReturnsZeroComponents() throws {
        let projection = try XCTUnwrap(
            policy.project(
                headingDegrees: 120.0,
                windSpeedMetersPerSecond: 0.0,
                windDirectionDegrees: 210.0
            )
        )

        XCTAssertEqual(projection.headwindMetersPerSecond, 0.0, accuracy: 1e-9)
        XCTAssertEqual(projection.tailwindMetersPerSecond, 0.0, accuracy: 1e-9)
        XCTAssertEqual(projection.crosswindMetersPerSecond, 0.0, accuracy: 1e-9)
        XCTAssertEqual(projection.crosswindMagnitudeMetersPerSecond, 0.0, accuracy: 1e-9)
        XCTAssertEqual(projection.relativeAngleDegrees, 90.0, accuracy: 1e-9)
    }

    /// 進行方位・風速・風向のいずれかが `nil` の場合に `nil` を返すことを検証します。
    ///
    /// 責務: 入力不足を 0 に丸めず `nil` として扱うことを確かめます。
    func testReturnsNilWhenAnyRequiredInputIsNil() {
        XCTAssertNil(policy.project(headingDegrees: nil, windSpeedMetersPerSecond: 5.0, windDirectionDegrees: 90.0))
        XCTAssertNil(policy.project(headingDegrees: 90.0, windSpeedMetersPerSecond: nil, windDirectionDegrees: 90.0))
        XCTAssertNil(policy.project(headingDegrees: 90.0, windSpeedMetersPerSecond: 5.0, windDirectionDegrees: nil))
    }

    /// 負の風速および非有限値（NaN / 無限大）で `nil` を返すことを検証します。
    ///
    /// 責務: 風速の定義域外入力をすべて拒否することを確かめます。
    func testReturnsNilWhenWindSpeedIsNegativeOrNonFinite() {
        let invalidSpeeds = [-0.0001, -5.0, Double.nan, Double.infinity, -Double.infinity]
        for invalidSpeed in invalidSpeeds {
            XCTAssertNil(
                policy.project(headingDegrees: 90.0, windSpeedMetersPerSecond: invalidSpeed, windDirectionDegrees: 90.0),
                "不正な風速 \(invalidSpeed) が拒否されませんでした"
            )
        }
    }

    /// 範囲外（0 未満または 360 以上）や非有限の角度で `nil` を返すことを検証します。
    ///
    /// 責務: 進行方位・風向の半開区間 `0..<360` 制約を確かめます。
    func testReturnsNilWhenHeadingOrWindDirectionIsOutOfRangeOrNonFinite() {
        let invalidAngles = [-0.001, 360.0, 361.0, Double.nan, Double.infinity, -Double.infinity]
        for invalidAngle in invalidAngles {
            XCTAssertNil(
                policy.project(headingDegrees: invalidAngle, windSpeedMetersPerSecond: 5.0, windDirectionDegrees: 90.0),
                "不正な進行方位 \(invalidAngle) が拒否されませんでした"
            )
            XCTAssertNil(
                policy.project(headingDegrees: 90.0, windSpeedMetersPerSecond: 5.0, windDirectionDegrees: invalidAngle),
                "不正な風向 \(invalidAngle) が拒否されませんでした"
            )
        }
    }

    /// `DrivingEnvironmentWindProjection` の `Codable` ラウンドトリップと等値性を検証します。
    ///
    /// 責務: 符号化・復号後も向かい風・横風・相対角度が一致することを確かめます。
    func testWindProjectionCodableRoundTrip() throws {
        let original = DrivingEnvironmentWindProjection(
            headwindMetersPerSecond: 3.25,
            crosswindMetersPerSecond: -4.5,
            relativeAngleDegrees: 54.2
        )
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(DrivingEnvironmentWindProjection.self, from: data)
        XCTAssertEqual(decoded, original)
        XCTAssertEqual(decoded.tailwindMetersPerSecond, -3.25, accuracy: 1e-9)
        XCTAssertEqual(decoded.crosswindMagnitudeMetersPerSecond, 4.5, accuracy: 1e-9)
    }
}
