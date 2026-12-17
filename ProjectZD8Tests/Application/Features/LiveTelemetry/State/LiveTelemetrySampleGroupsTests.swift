import XCTest
@testable import ProjectZD8

/// 優先6項目(0C→0D→05→5C→11→42)を先に置き、残りを取得順で補って最大6件にする主要KPIの規則を検証します。
@MainActor
final class LiveTelemetrySampleGroupsTests: XCTestCase {
    private typealias Fixture = LiveTelemetryPanelTestFixture

    private let rpm = Fixture.sample(pid: 0x0C)
    private let speed = Fixture.sample(pid: 0x0D)
    private let coolant = Fixture.sample(pid: 0x05)
    private let oilTemp = Fixture.sample(pid: 0x5C)
    private let throttle = Fixture.sample(pid: 0x11)
    private let voltage = Fixture.sample(pid: 0x42)
    private let intake = Fixture.sample(pid: 0x0F)
    private let maf = Fixture.sample(pid: 0x10)
    private let load = Fixture.sample(pid: 0x04)

    /// サンプルが無ければ主要KPIも空です。
    ///
    /// 責務: 空入力の境界を確かめます。
    func testPrimarySamplesAreEmptyWithoutSamples() {
        XCTAssertEqual(LiveTelemetrySampleGroups(samples: []).primarySamples, [])
    }

    /// 1件だけなら、それが回転数でも非優先項目でも重複させず1件のままです。
    ///
    /// 責務: 1件の入力で重複挿入しないことを確かめます。
    func testPrimarySamplesWithSingleSampleHasOneItem() {
        XCTAssertEqual(LiveTelemetrySampleGroups(samples: [rpm]).primarySamples, [rpm])
        XCTAssertEqual(LiveTelemetrySampleGroups(samples: [intake]).primarySamples, [intake])
    }

    /// 優先6項目のうち一部だけがある時は、定義順で先頭に置き残りを取得順で補います。
    ///
    /// 責務: 6件未満の時に優先項目が先頭に並び、非優先項目が取得順で続くことを確かめます。
    func testPrimarySamplesPlacePartialPreferredFirstThenFillInOrder() {
        let groups = LiveTelemetrySampleGroups(samples: [intake, coolant, maf, rpm])

        XCTAssertEqual(groups.primarySamples, [rpm, coolant, intake, maf])
    }

    /// 優先6項目が取得順と逆順で含まれても、回転数→車速→水温→油温→スロットル→電圧の順で先頭6件になります。
    ///
    /// 責務: 優先順序が取得順に依存せず、7件目以降の余剰サンプルを切り詰めることを確かめます。
    func testPrimarySamplesOrderAllSixPreferredAndTruncateExtras() {
        let shuffled = [intake, voltage, throttle, oilTemp, maf, coolant, speed, rpm, load]
        let groups = LiveTelemetrySampleGroups(samples: shuffled)

        XCTAssertEqual(groups.primarySamples, [rpm, speed, coolant, oilTemp, throttle, voltage])
    }

    /// 優先項目が6件未満で合計7件以上ある時は、優先項目に続けて非優先項目を取得順で6件まで補います。
    ///
    /// 責務: 補完時の上限6件切り詰めと取得順保持を確かめます。
    func testPrimarySamplesFillUpToSixFromNonPreferredInAcquisitionOrder() {
        let timing = Fixture.sample(pid: 0x0E)
        let fuelPressure = Fixture.sample(pid: 0x0A)
        let groups = LiveTelemetrySampleGroups(samples: [intake, maf, speed, load, timing, coolant, fuelPressure])

        XCTAssertEqual(groups.primarySamples, [speed, coolant, intake, maf, load, timing])
    }

    /// 優先項目が1件も無い時は取得順の先頭6件を重複なく選びます。
    ///
    /// 責務: 非優先サンプルのみ7件以上ある場合の上限6件切り詰めを確かめます。
    func testPrimarySamplesWithoutPreferredUseFirstSix() {
        let timing = Fixture.sample(pid: 0x0E)
        let fuelPressure = Fixture.sample(pid: 0x0A)
        let baro = Fixture.sample(pid: 0x33)
        let ambient = Fixture.sample(pid: 0x46)
        let groups = LiveTelemetrySampleGroups(samples: [maf, intake, load, timing, fuelPressure, baro, ambient])

        XCTAssertEqual(groups.primarySamples, [maf, intake, load, timing, fuelPressure, baro])
    }

    /// 同じ PID 要求が複数回含まれても、先頭の1件のみ残して重複排除します。
    ///
    /// 責務: 優先 PID および非優先 PID 双方の重複排除防御を確かめます。
    func testPrimarySamplesDeduplicateRepeatedRequests() {
        let rpmSecond = Fixture.sample(pid: 0x0C, value: 3_000)
        let intakeSecond = Fixture.sample(pid: 0x0F, value: 40)
        let groups = LiveTelemetrySampleGroups(samples: [intake, rpm, intakeSecond, rpmSecond, maf])

        XCTAssertEqual(groups.primarySamples, [rpm, intake, maf])
    }

    /// サービス 01 以外の同一 PID 番号は主要KPIとして優先しません。
    ///
    /// 責務: 優先判定が Service `0x01` に一致した時だけ働くことを確かめます。
    func testPrimarySamplesRequireServiceOne() {
        let otherServiceRPM = Fixture.sample(pid: 0x0C, service: 0x22)
        let otherServiceCoolant = Fixture.sample(pid: 0x05, service: 0x22)
        let groups = LiveTelemetrySampleGroups(samples: [intake, otherServiceRPM, otherServiceCoolant, speed, coolant])

        XCTAssertEqual(groups.primarySamples, [speed, coolant, intake, otherServiceRPM, otherServiceCoolant])
    }
}
