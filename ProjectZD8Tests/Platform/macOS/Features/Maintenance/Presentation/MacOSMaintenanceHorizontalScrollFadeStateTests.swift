#if os(macOS)
import CoreGraphics
import XCTest
@testable import ProjectZD8

/// `MacOSMaintenanceHorizontalScrollFadeState` のフェード判定・境界値・異常値フォールバック・ストップ不変条件を検証します。
final class MacOSMaintenanceHorizontalScrollFadeStateTests: XCTestCase {
    /// 仕様定数（`defaultTolerance` / `maxFadeRatio` / `.none`）の実体が期待仕様値と一致することを検証します。
    ///
    /// 責務: 定数自己参照に頼らず、許容誤差 `1`・最大比率 `0.45`・`.none` の全不透明 2 ストップ構成を保証します。
    func testStaticConstantsAndNoneStateMatchSpecification() {
        XCTAssertEqual(MacOSMaintenanceHorizontalScrollFadeState.defaultTolerance, 1, accuracy: 0.0001)
        XCTAssertEqual(MacOSMaintenanceHorizontalScrollFadeState.maxFadeRatio, 0.45, accuracy: 0.0001)
        assertNoneState(.none)
    }

    /// コンテンツ幅が可視幅以下の場合や許容誤差境界では、バウンス時を含め左右ともフェードしないことを検証します。
    ///
    /// 責務: 収まるケース・同値・許容誤差内・バウンス負値/正値・境界直上の遷移を確認します。
    func testResolveReturnsNoneWhenContentFitsWithinVisibleWidthAndTolerance() {
        let fittingCases: [(CGFloat, CGFloat, CGFloat)] = [
            (0, 200, 160),
            (-12, 200, 160),
            (12, 200, 160),
            (0, 200, 200),
            (12, 200, 200),
            (0, 200, 201),
            (-12, 200, 201),
            (12, 200, 201)
        ]

        for (offsetX, visibleWidth, contentWidth) in fittingCases {
            let state = MacOSMaintenanceHorizontalScrollFadeState.resolve(
                offsetX: offsetX,
                visibleWidth: visibleWidth,
                contentWidth: contentWidth,
                fadeWidth: 24
            )
            assertNoneState(state)
        }

        let justOverTolerance = MacOSMaintenanceHorizontalScrollFadeState.resolve(
            offsetX: 0,
            visibleWidth: 200,
            contentWidth: 201.5,
            fadeWidth: 24
        )
        let expectedRatio: CGFloat = 24.0 / 200.0
        XCTAssertFalse(justOverTolerance.showsLeadingFade)
        XCTAssertTrue(justOverTolerance.showsTrailingFade)
        assertStopsEqual(justOverTolerance.stops, [
            .init(location: 0, opacity: 1),
            .init(location: 1 - expectedRatio, opacity: 1),
            .init(location: 1, opacity: 0)
        ])
        assertValidStopInvariants(justOverTolerance.stops)
    }

    /// 左端位置・負バウンス・許容誤差内オフセットでは右端のみフェードすることを検証します。
    ///
    /// 責務: 左端境界（`0` / `-12` / 仕様許容誤差 `1`）での右端単独フェードと `stops` 値を確認します。
    func testResolveAtLeadingEdgeShowsTrailingFadeOnly() {
        let expectedRatio: CGFloat = 24.0 / 200.0
        let expectedStops: [MacOSMaintenanceHorizontalScrollFadeState.StopSpec] = [
            .init(location: 0, opacity: 1),
            .init(location: 1 - expectedRatio, opacity: 1),
            .init(location: 1, opacity: 0)
        ]

        for offsetX in [CGFloat(0), CGFloat(-12), CGFloat(1)] {
            let state = MacOSMaintenanceHorizontalScrollFadeState.resolve(
                offsetX: offsetX,
                visibleWidth: 200,
                contentWidth: 400,
                fadeWidth: 24
            )
            XCTAssertFalse(state.showsLeadingFade)
            XCTAssertTrue(state.showsTrailingFade)
            assertStopsEqual(state.stops, expectedStops)
            assertValidStopInvariants(state.stops)
        }
    }

    /// 中間スクロール位置および両端許容誤差直上では左右両端ともフェードすることを検証します。
    ///
    /// 責務: 左端許容誤差超過・中央位置・右端許容誤差手前の 3 点で両端フェードと 4 ストップ構成を確認します。
    func testResolveAtMiddleOffsetShowsBothFades() {
        let expectedRatio: CGFloat = 20.0 / 200.0
        let expectedStops: [MacOSMaintenanceHorizontalScrollFadeState.StopSpec] = [
            .init(location: 0, opacity: 0),
            .init(location: expectedRatio, opacity: 1),
            .init(location: 1 - expectedRatio, opacity: 1),
            .init(location: 1, opacity: 0)
        ]

        for offsetX in [CGFloat(1.1), CGFloat(100), CGFloat(198.9)] {
            let state = MacOSMaintenanceHorizontalScrollFadeState.resolve(
                offsetX: offsetX,
                visibleWidth: 200,
                contentWidth: 400,
                fadeWidth: 20
            )
            XCTAssertTrue(state.showsLeadingFade)
            XCTAssertTrue(state.showsTrailingFade)
            assertStopsEqual(state.stops, expectedStops)
            assertValidStopInvariants(state.stops)
        }
    }

    /// 右端到達・オーバーバウンス・許容誤差内では左端のみフェードすることを検証します。
    ///
    /// 責務: 最大オフセット・右端超過バウンス・右端許容誤差境界での左端単独フェードと `stops` 値を確認します。
    func testResolveAtTrailingEdgeShowsLeadingFadeOnly() {
        let expectedRatio: CGFloat = 24.0 / 200.0
        let expectedStops: [MacOSMaintenanceHorizontalScrollFadeState.StopSpec] = [
            .init(location: 0, opacity: 0),
            .init(location: expectedRatio, opacity: 1),
            .init(location: 1, opacity: 1)
        ]

        for offsetX in [CGFloat(199), CGFloat(200), CGFloat(216)] {
            let state = MacOSMaintenanceHorizontalScrollFadeState.resolve(
                offsetX: offsetX,
                visibleWidth: 200,
                contentWidth: 400,
                fadeWidth: 24
            )
            XCTAssertTrue(state.showsLeadingFade)
            XCTAssertFalse(state.showsTrailingFade)
            assertStopsEqual(state.stops, expectedStops)
            assertValidStopInvariants(state.stops)
        }
    }

    /// 超過幅が僅少で左右どちらも許容誤差内に収まる場合にフェードなしへフォールバックすることを検証します。
    ///
    /// 責務: `contentWidth > visibleWidth + tolerance` を通過しても両端フェード不要な場合と `tolerance == 0` の境界を確認します。
    func testResolveReturnsNoneWhenBothEdgesFallInsideToleranceAndSupportsZeroTolerance() {
        let bothInsideTolerance = MacOSMaintenanceHorizontalScrollFadeState.resolve(
            offsetX: 0.6,
            visibleWidth: 100,
            contentWidth: 101.5,
            fadeWidth: 16,
            tolerance: 1
        )
        assertNoneState(bothInsideTolerance)

        let zeroToleranceMiddle = MacOSMaintenanceHorizontalScrollFadeState.resolve(
            offsetX: 0.5,
            visibleWidth: 100,
            contentWidth: 101,
            fadeWidth: 10,
            tolerance: 0
        )
        let expectedRatio: CGFloat = 10.0 / 100.0
        XCTAssertTrue(zeroToleranceMiddle.showsLeadingFade)
        XCTAssertTrue(zeroToleranceMiddle.showsTrailingFade)
        assertStopsEqual(zeroToleranceMiddle.stops, [
            .init(location: 0, opacity: 0),
            .init(location: expectedRatio, opacity: 1),
            .init(location: 1 - expectedRatio, opacity: 1),
            .init(location: 1, opacity: 0)
        ])
        assertValidStopInvariants(zeroToleranceMiddle.stops)
    }

    /// 極小可視幅に対してフェード比率が仕様上限 `0.45` にクランプされ、未満・境界・超過で切り替わることを検証します。
    ///
    /// 責務: `ratio == 0.40`（非クランプ）・`0.45`（境界）・`0.50` / `0.90`（クランプ）で上限 `0.45` と単調性を確認します。
    func testResolveClampsFadeRatioOnNarrowVisibleWidth() {
        let unclamped = MacOSMaintenanceHorizontalScrollFadeState.resolve(
            offsetX: 30,
            visibleWidth: 20,
            contentWidth: 120,
            fadeWidth: 8
        )
        assertStopsEqual(unclamped.stops, [
            .init(location: 0, opacity: 0),
            .init(location: 0.4, opacity: 1),
            .init(location: 0.6, opacity: 1),
            .init(location: 1, opacity: 0)
        ])
        assertValidStopInvariants(unclamped.stops)

        let clampedExpectedStops: [MacOSMaintenanceHorizontalScrollFadeState.StopSpec] = [
            .init(location: 0, opacity: 0),
            .init(location: 0.45, opacity: 1),
            .init(location: 0.55, opacity: 1),
            .init(location: 1, opacity: 0)
        ]

        for fadeWidth in [CGFloat(9), CGFloat(10), CGFloat(18)] {
            let state = MacOSMaintenanceHorizontalScrollFadeState.resolve(
                offsetX: 30,
                visibleWidth: 20,
                contentWidth: 120,
                fadeWidth: fadeWidth
            )
            XCTAssertTrue(state.showsLeadingFade)
            XCTAssertTrue(state.showsTrailingFade)
            assertStopsEqual(state.stops, clampedExpectedStops)
            assertValidStopInvariants(state.stops)
        }
    }

    /// 非有限値および非正のサイズ・負の許容誤差に対して安全にフェードなし状態を返すことを検証します。
    ///
    /// 責務: `NaN`・正負の無限大（`tolerance` 含む）・ゼロ幅・負値パラメータすべてで不正状態にならないことを確認します。
    func testResolveFallsBackToNoneForInvalidOrNonFiniteInputs() {
        let invalidCases: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (.nan, 200, 400, 24, 1),
            (10, .nan, 400, 24, 1),
            (10, 200, .nan, 24, 1),
            (10, 200, 400, .nan, 1),
            (10, 200, 400, 24, .nan),
            (.infinity, 200, 400, 24, 1),
            (-.infinity, 200, 400, 24, 1),
            (10, .infinity, 400, 24, 1),
            (10, 200, .infinity, 24, 1),
            (10, 200, 400, .infinity, 1),
            (10, 200, 400, 24, .infinity),
            (10, 200, 400, 24, -.infinity),
            (10, 0, 400, 24, 1),
            (10, -200, 400, 24, 1),
            (10, 200, 0, 24, 1),
            (10, 200, -400, 24, 1),
            (10, 200, 400, 0, 1),
            (10, 200, 400, -24, 1),
            (10, 200, 400, 24, -0.5)
        ]

        for (offsetX, visibleWidth, contentWidth, fadeWidth, tolerance) in invalidCases {
            let state = MacOSMaintenanceHorizontalScrollFadeState.resolve(
                offsetX: offsetX,
                visibleWidth: visibleWidth,
                contentWidth: contentWidth,
                fadeWidth: fadeWidth,
                tolerance: tolerance
            )
            assertNoneState(state)
        }
    }

    /// フェードなし状態（左右とも非表示・全不透明 2 ストップ）であることを直接検証します。
    ///
    /// 責務: `.none` の自己参照比較に頼らず各プロパティおよびストップ値の厳密一致を保証します。
    private func assertNoneState(
        _ state: MacOSMaintenanceHorizontalScrollFadeState,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertFalse(state.showsLeadingFade, file: file, line: line)
        XCTAssertFalse(state.showsTrailingFade, file: file, line: line)
        assertStopsEqual(
            state.stops,
            [
                .init(location: 0, opacity: 1),
                .init(location: 1, opacity: 1)
            ],
            file: file,
            line: line
        )
        assertValidStopInvariants(state.stops, file: file, line: line)
    }

    /// ストップ配列の `location` が `0.0...1.0` の範囲内で単調非減少かつ `opacity` が `0.0...1.0` であることを検証します。
    ///
    /// 責務: `LinearGradient` へ渡す全ストップの正規化不変条件を保証します。
    private func assertValidStopInvariants(
        _ stops: [MacOSMaintenanceHorizontalScrollFadeState.StopSpec],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertGreaterThanOrEqual(stops.count, 2, file: file, line: line)
        for stop in stops {
            XCTAssertTrue(stop.location.isFinite, file: file, line: line)
            XCTAssertGreaterThanOrEqual(stop.location, 0, file: file, line: line)
            XCTAssertLessThanOrEqual(stop.location, 1, file: file, line: line)
            XCTAssertGreaterThanOrEqual(stop.opacity, 0, file: file, line: line)
            XCTAssertLessThanOrEqual(stop.opacity, 1, file: file, line: line)
        }
        for (previous, current) in zip(stops, stops.dropFirst()) {
            XCTAssertLessThanOrEqual(previous.location, current.location, file: file, line: line)
        }
    }

    /// 期待ストップ配列と実際のストップ配列が位置・不透明度ともに精度誤差内で一致することを検証します。
    ///
    /// 責務: 浮動小数点演算の丸め誤差を考慮しつつ各ストップ要素の厳密な一致を保証します。
    private func assertStopsEqual(
        _ actual: [MacOSMaintenanceHorizontalScrollFadeState.StopSpec],
        _ expected: [MacOSMaintenanceHorizontalScrollFadeState.StopSpec],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(actual.count, expected.count, file: file, line: line)
        for (actualStop, expectedStop) in zip(actual, expected) {
            XCTAssertEqual(actualStop.location, expectedStop.location, accuracy: 0.0001, file: file, line: line)
            XCTAssertEqual(actualStop.opacity, expectedStop.opacity, accuracy: 0.0001, file: file, line: line)
        }
    }
}
#endif
