import Foundation
import ZD8Domain

/// 入力欄と明細の項目値の間の変換規則です。
nonisolated enum MaintenanceFieldValueEditing {
    /// 文字列の値を読みます。
    ///
    /// 責務: text 以外と値なしを空文字にします。
    static func text(_ value: MaintenanceFieldValue?) -> String {
        if case let .text(text) = value { return text }
        return ""
    }

    /// 数値の値を読みます。
    ///
    /// 責務: number 以外と値なしを nil にします。
    static func number(_ value: MaintenanceFieldValue?) -> Double? {
        if case let .number(number) = value { return number }
        return nil
    }

    /// 単一選択の値を読みます。
    ///
    /// 責務: choice 以外と値なしを nil にします。
    static func choice(_ value: MaintenanceFieldValue?) -> String? {
        if case let .choice(id) = value { return id }
        return nil
    }

    /// 複数選択の値を読みます。
    ///
    /// 責務: choices 以外と値なしを空配列にします。
    static func choices(_ value: MaintenanceFieldValue?) -> [String] {
        if case let .choices(ids) = value { return ids }
        return []
    }

    /// オン/オフの値を読みます。
    ///
    /// 責務: flag 以外と値なしを false にします。
    static func flag(_ value: MaintenanceFieldValue?) -> Bool {
        if case let .flag(flag) = value { return flag }
        return false
    }

    /// 入力文字列を保存する値へ変えます。
    ///
    /// 責務: 空白だけなら nil、それ以外は入力のまま text にします。
    static func textValue(_ text: String) -> MaintenanceFieldValue? {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : .text(text)
    }

    /// 入力数値を保存する値へ変えます。
    ///
    /// 責務: nil は値なし、それ以外は number にします。
    static func numberValue(_ number: Double?) -> MaintenanceFieldValue? {
        number.map { .number($0) }
    }

    /// 選択した ID を保存する値へ変えます。
    ///
    /// 責務: nil は値なし、それ以外は choice にします。
    static func choiceValue(_ id: String?) -> MaintenanceFieldValue? {
        id.map { .choice($0) }
    }

    /// 選択した ID の列を保存する値へ変えます。
    ///
    /// 責務: 空は値なし、それ以外は渡された順の choices にします。
    static func choicesValue(_ ids: [String]) -> MaintenanceFieldValue? {
        ids.isEmpty ? nil : .choices(ids)
    }

    /// オン/オフを保存する値へ変えます。
    ///
    /// 責務: false は値なし、true は flag にします。
    static func flagValue(_ flag: Bool) -> MaintenanceFieldValue? {
        flag ? .flag(true) : nil
    }

    /// 明細の1項目を置き換えるか消した明細を返します。
    ///
    /// 責務: value が nil なら項目を消し、それ以外は書き込みます。
    /// - Parameters:
    ///   - item: 元の明細。
    ///   - field: 対象の項目ID。
    ///   - value: 新しい値。nil で削除。
    /// - Returns: 更新後の明細。
    static func updating(
        _ item: MaintenanceWorkItem,
        field: MaintenanceFieldID,
        value: MaintenanceFieldValue?
    ) -> MaintenanceWorkItem {
        var updated = item
        updated.fieldValues[field] = value
        return updated
    }
}
