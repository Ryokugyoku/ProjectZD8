import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SessionPIDTrendCursorResolver` の二分探索による最近傍観測点解決と境界値を検証します。
@MainActor
final class SessionPIDTrendCursorResolverTests: XCTestCase {
    private let resolver = SessionPIDTrendCursorResolver()

    /// 選択時刻が `nil` または観測点が空のときは `nil` を返すことを検証します。
    ///
    /// 責務: 無効入力（未選択・空系列）に対する境界条件を確認します。
    func testNilDateOrEmptySeriesReturnsNil() {
        let emptySeries = makeSeries(points: [])
        let nonEmptySeries = makeSeries(points: [(1, 10, 100)])

        XCTAssertNil(resolver.resolve(at: nil, in: nonEmptySeries))
        XCTAssertNil(resolver.resolve(at: date(10), in: emptySeries))
        XCTAssertNil(resolver.nearestPoint(to: nil, in: nonEmptySeries.points))
        XCTAssertNil(resolver.nearestPoint(to: date(10), in: []))
    }

    /// 1 点のみの系列では範囲外時刻でもその観測点が返り、`Cursor` の計算プロパティが一致することを検証します。
    ///
    /// 責務: 単一点系列の前方・後方範囲外時刻と `observedAt` / `value` 参照を確認します。
    func testSinglePointSeriesResolvesForBeforeExactAndAfterDates() throws {
        let series = makeSeries(points: [(7, 50, 2_450)])

        for queryOffset in [0.0, 50.0, 100.0] {
            let cursor = try XCTUnwrap(resolver.resolve(at: date(queryOffset), in: series))
            XCTAssertEqual(cursor.point.id, 7)
            XCTAssertEqual(cursor.observedAt, date(50))
            XCTAssertEqual(cursor.value, 2_450)
        }
    }

    /// 複数観測点に対する境界時刻（先頭前・末尾後・完全一致・前後最近傍・等距離）を検証します。
    ///
    /// 責務: 二分探索が端の境界を正しくクランプし、等距離時は先の観測点を優先することを確認します。
    func testMultiPointNearestLookupAndEquidistantTieBreaking() {
        let series = makeSeries(points: [
            (1, 10, 1_000),
            (2, 20, 2_000),
            (3, 30, 3_000),
            (4, 50, 5_000)
        ])

        XCTAssertEqual(resolver.resolve(at: date(0), in: series)?.point.id, 1)
        XCTAssertEqual(resolver.resolve(at: date(10), in: series)?.point.id, 1)
        XCTAssertEqual(resolver.resolve(at: date(14.9), in: series)?.point.id, 1)
        XCTAssertEqual(resolver.resolve(at: date(15.0), in: series)?.point.id, 1)
        XCTAssertEqual(resolver.resolve(at: date(15.1), in: series)?.point.id, 2)
        XCTAssertEqual(resolver.resolve(at: date(20), in: series)?.point.id, 2)
        XCTAssertEqual(resolver.resolve(at: date(39.9), in: series)?.point.id, 3)
        XCTAssertEqual(resolver.resolve(at: date(40.0), in: series)?.point.id, 3)
        XCTAssertEqual(resolver.resolve(at: date(40.1), in: series)?.point.id, 4)
        XCTAssertEqual(resolver.resolve(at: date(100), in: series)?.point.id, 4)
    }

    private func makeSeries(points: [(Int64, TimeInterval, Double)]) -> SessionPIDSeries {
        let converted = points.map {
            SessionPIDSeries.Point(id: $0.0, observedAt: date($0.1), value: $0.2)
        }
        let values = converted.map(\.value)
        return SessionPIDSeries(
            id: OBDPIDRequest(service: 0x01, pid: 0x0C),
            nameKey: nil,
            unit: "rpm",
            vehicleModelCode: nil,
            totalPointCount: converted.count,
            minimumValue: values.min() ?? 0,
            averageValue: values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count),
            maximumValue: values.max() ?? 0,
            latestValue: values.last ?? 0,
            interpretationKey: "analysis.trend.guide.rpm",
            points: converted
        )
    }

    private func date(_ offset: TimeInterval) -> Date {
        Date(timeIntervalSince1970: 1_000 + offset)
    }
}
