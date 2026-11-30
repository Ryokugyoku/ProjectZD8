import XCTest
@testable import ProjectZD8

/// §1.4 の5部品(エンジンオイル・タイヤ・ブレーキパッド・バッテリー・クランクシャフト)の項目を検証します。
/// 項目 ID は仕様に名前がないため、項目の種類・単位・選択肢で確かめます。
final class MaintenanceStandardCatalogPartFieldTests: XCTestCase {
    /// 部品の項目を返します。部品がなければ失敗させます。
    private func fields(_ id: String) throws -> [MaintenanceFieldDefinition] {
        try XCTUnwrap(MaintenanceStandardCatalog.testPart(id), "\(id) がない").fields
    }

    /// 単位つきの number 項目の数です。
    private func numberCount(_ fields: [MaintenanceFieldDefinition], unit: String) -> Int {
        fields.filter { $0.kind == .number(unitSymbol: unit) }.count
    }

    /// 種類が一致する項目の数です。
    private func count(_ fields: [MaintenanceFieldDefinition], _ kind: MaintenanceFieldKind) -> Int {
        fields.filter { $0.kind == kind }.count
    }

    /// 選択肢 ID を小文字・英数字のみにそろえた集合にします(`0w_20` と `0W-20` を同一視)。
    private func normalizedOptionIDs(_ kind: MaintenanceFieldKind) -> Set<String> {
        Set((kind.testOptions ?? []).map { $0.id.lowercased().filter { $0.isLetter || $0.isNumber } })
    }

    /// エンジンオイルは 粘度(choice)・規格(text)・量(L の number)・フィルター同時交換(flag)を持ちます。
    ///
    /// 責務: 粘度の選択肢に 0W-16〜15W-50 の両端が含まれることまで確認します。
    func testEngineOilFields() throws {
        let fields = try fields("engine.lubrication.engine_oil")

        XCTAssertEqual(numberCount(fields, unit: "L"), 1)
        XCTAssertGreaterThanOrEqual(count(fields, .text), 1, "規格の text")
        XCTAssertGreaterThanOrEqual(count(fields, .flag), 1, "フィルター同時交換の flag")
        let viscosity = fields.first { field in
            if case .choice = field.kind { return normalizedOptionIDs(field.kind).isSuperset(of: ["0w20", "15w50"]) }
            return false
        }
        XCTAssertNotNil(viscosity, "粘度の単一選択 choice(0W-20 と 15W-50 を含む)がない")
        let ids = viscosity.map { normalizedOptionIDs($0.kind) } ?? []
        XCTAssertTrue(ids.contains("0w16"), "0W-16 がない")
        XCTAssertGreaterThanOrEqual(ids.count, 4, "粘度の選択肢が少なすぎる")
    }

    /// タイヤは 位置(5択の複数選択)・サイズ・製造週・残り溝(mm)・空気圧(kPa)を持ちます。
    ///
    /// 責務: 位置の選択肢が左前・右前・左後・右後・スペアの5つで、数値の単位が揃うことを確認します。
    func testTireFields() throws {
        let fields = try fields("chassis.wheels.tires")

        let positions = fields.filter { field in
            if case .multiChoice(let options) = field.kind { return options.count == 5 }
            return false
        }
        XCTAssertEqual(positions.count, 1, "5択の multiChoice(位置)")
        XCTAssertEqual(numberCount(fields, unit: "mm"), 1, "残り溝")
        XCTAssertEqual(numberCount(fields, unit: "kPa"), 1, "空気圧")
        XCTAssertGreaterThanOrEqual(count(fields, .text), 1, "サイズ")
        XCTAssertGreaterThanOrEqual(fields.count, 5, "位置・サイズ・製造週・残り溝・空気圧")
    }

    /// ブレーキパッドは 前/後(2択)・交換前の残量(mm)・ローター同時交換(flag)を持ちます。
    ///
    /// 責務: 前後の choice、mm の number、flag の存在を確認します。
    func testBrakePadFields() throws {
        let fields = try fields("brakes.friction.brake_pads")

        let axle = fields.filter { field in
            if case .choice(let options) = field.kind { return options.count == 2 }
            return false
        }
        XCTAssertEqual(axle.count, 1, "前/後の2択 choice")
        XCTAssertEqual(numberCount(fields, unit: "mm"), 1, "交換前の残量")
        XCTAssertEqual(count(fields, .flag), 1, "ローター同時交換")
    }

    /// バッテリーは 型式(text)・CCA(A の number)・交換前の電圧(V の number)を持ちます。
    ///
    /// 責務: 型式・CCA・電圧の3項目の種類と単位を確認します。
    func testBatteryFields() throws {
        let fields = try fields("electrical.power.battery")

        XCTAssertGreaterThanOrEqual(count(fields, .text), 1, "型式")
        XCTAssertEqual(numberCount(fields, unit: "A"), 1, "CCA")
        XCTAssertEqual(numberCount(fields, unit: "V"), 1, "交換前の電圧")
    }

    /// クランクシャフトは ジャーナル径・振れ・アンダーサイズ(mm)、研磨の有無(flag)、メタルの選定を持ちます。
    ///
    /// 責務: mm の number が2件以上、flag と text か選択式が1件以上あることを確認します。
    func testCrankshaftFields() throws {
        let fields = try fields("engine.bottom_end.crankshaft")

        XCTAssertGreaterThanOrEqual(numberCount(fields, unit: "mm"), 2, "ジャーナル径と振れ")
        XCTAssertGreaterThanOrEqual(count(fields, .flag), 1, "研磨の有無")
        XCTAssertGreaterThanOrEqual(fields.count, 5, "ジャーナル径・振れ・研磨・アンダーサイズ・メタル")
        let metal = fields.filter { $0.kind == .text || $0.kind.testOptions != nil }
        XCTAssertGreaterThanOrEqual(metal.count, 1, "メタルの選定")
    }
}
