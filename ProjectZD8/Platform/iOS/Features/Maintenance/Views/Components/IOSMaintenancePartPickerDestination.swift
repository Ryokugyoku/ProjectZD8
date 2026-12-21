import ZD8Domain
#if os(iOS)
/// 部品の選択で、領域から先へ進む遷移先です。
enum IOSMaintenancePartPickerDestination: Hashable {
    /// 領域の中の部位と部品の一覧です。
    case area(String)
    /// 部品に使える作業の型の一覧です。
    case part(MaintenanceCatalogPartID)
}
#endif
