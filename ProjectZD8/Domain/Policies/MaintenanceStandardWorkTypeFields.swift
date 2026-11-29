import Foundation

/// 標準カタログで作業の型ごとに足す入力項目です。
nonisolated enum MaintenanceStandardWorkTypeFields {
    /// 作業の型ごとの項目です。
    static let table: [MaintenanceWorkType: [MaintenanceFieldDefinition]] = [
        .partReplacement: [replacementReason, partSource, removedPartDisposition],
        .unitSwap: [
            partSource,
            MaintenanceStandardFields.text("unit_model_code"),
            MaintenanceStandardFields.text("serial_number"),
            MaintenanceStandardFields.number("unit_mileage", unit: "km"),
            MaintenanceStandardFields.flag("core_returned"),
            MaintenanceStandardFields.text("transplanted_parts"),
            MaintenanceStandardFields.number("break_in_distance", unit: "km")
        ],
        .inspection: [MaintenanceStandardFields.choice("inspection_verdict", ["good", "caution", "replace"])],
        .installation: [
            MaintenanceStandardFields.text("mount_position"),
            MaintenanceStandardFields.text("settings"),
            MaintenanceStandardFields.text("original_part_note")
        ],
        .troubleshooting: [
            MaintenanceStandardFields.text("symptom"),
            MaintenanceStandardFields.text("occurrence_condition"),
            MaintenanceStandardFields.text("suspected_cause")
        ]
    ]

    /// 交換の理由です。
    private static let replacementReason = MaintenanceStandardFields.choice(
        "replacement_reason", ["failure", "preventive", "upgrade"]
    )
    /// 部品の出どころです。
    private static let partSource = MaintenanceStandardFields.choice(
        "part_source", ["genuine_new", "aftermarket_new", "rebuilt", "used", "handmade"]
    )
    /// 外した部品の扱いです。
    private static let removedPartDisposition = MaintenanceStandardFields.choice(
        "removed_part_disposition", ["discarded", "kept", "sold", "core_returned"]
    )
}
