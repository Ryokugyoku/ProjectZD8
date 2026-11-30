import Foundation

/// 標準カタログで共通または複数部品で使う入力項目と、項目を作る補助です。
nonisolated enum MaintenanceStandardFields {
    /// 全部品に共通の項目です。
    static let commonFields: [MaintenanceFieldDefinition] = [
        text(MaintenanceFieldID.manufacturer.rawValue),
        text(MaintenanceFieldID.productName.rawValue),
        text(MaintenanceFieldID.partNumber.rawValue)
    ]

    /// 前/後の選択です。
    static let frontRear = choice("front_rear", ["front", "rear"])
    /// 量(L)です。
    static let amountLiters = number("amount_liters", unit: "L")
    /// 油脂の規格です。
    static let oilGrade = text("oil_grade")
    /// フルードの規格です。
    static let fluidGrade = text("fluid_grade")
    /// 振れ(mm)です。
    static let runoutMM = number("runout_mm", unit: "mm")
    /// 交換前の残量(mm)です。
    static let remainingBeforeMM = number("remaining_before_mm", unit: "mm")

    /// 文字列の項目を作ります。
    ///
    /// 責務: 任意の自由入力項目を、ローカライズキー規則つきで生成します。
    /// - Parameter id: 項目ID。
    /// - Returns: 項目定義。
    static func text(_ id: String) -> MaintenanceFieldDefinition {
        field(id, .text)
    }

    /// 数値の項目を作ります。
    ///
    /// 責務: 単位つきの任意の数値項目を生成します。
    /// - Parameters:
    ///   - id: 項目ID。
    ///   - unit: 単位記号。
    /// - Returns: 項目定義。
    static func number(_ id: String, unit: String?) -> MaintenanceFieldDefinition {
        field(id, .number(unitSymbol: unit))
    }

    /// 単一選択の項目を作ります。
    ///
    /// 責務: 選択肢IDからローカライズキーを決めて単一選択項目を生成します。
    /// - Parameters:
    ///   - id: 項目ID。
    ///   - options: 選択肢ID。
    /// - Returns: 項目定義。
    static func choice(_ id: String, _ options: [String]) -> MaintenanceFieldDefinition {
        field(id, .choice(makeOptions(id, options)))
    }

    /// 複数選択の項目を作ります。
    ///
    /// 責務: 選択肢IDからローカライズキーを決めて複数選択項目を生成します。
    /// - Parameters:
    ///   - id: 項目ID。
    ///   - options: 選択肢ID。
    /// - Returns: 項目定義。
    static func multiChoice(_ id: String, _ options: [String]) -> MaintenanceFieldDefinition {
        field(id, .multiChoice(makeOptions(id, options)))
    }

    /// オン/オフの項目を作ります。
    ///
    /// 責務: 任意のオン/オフ項目を生成します。
    /// - Parameter id: 項目ID。
    /// - Returns: 項目定義。
    static func flag(_ id: String) -> MaintenanceFieldDefinition {
        field(id, .flag)
    }

    /// 項目定義を作ります。
    ///
    /// 責務: 項目IDからローカライズキーを決め、必須でない項目として生成します。
    /// - Parameters:
    ///   - id: 項目ID。
    ///   - kind: 入力形式。
    /// - Returns: 項目定義。
    private static func field(_ id: String, _ kind: MaintenanceFieldKind) -> MaintenanceFieldDefinition {
        MaintenanceFieldDefinition(
            id: MaintenanceFieldID(rawValue: id),
            localizationKey: "maintenance.catalog.field.\(id)",
            kind: kind,
            isRequired: false
        )
    }

    /// 選択肢を作ります。
    ///
    /// 責務: 項目IDと選択肢IDからローカライズキーを決めて選択肢を生成します。
    /// - Parameters:
    ///   - fieldID: 項目ID。
    ///   - ids: 選択肢ID。
    /// - Returns: 選択肢の配列。
    private static func makeOptions(_ fieldID: String, _ ids: [String]) -> [MaintenanceFieldOption] {
        ids.map { MaintenanceFieldOption(id: $0, localizationKey: "maintenance.catalog.option.\(fieldID).\($0)") }
    }
}
