#if os(iOS)
/// iOS ホーム・ガレージ上部スロットへ表示する警告カード群の表示可否を判定する純粋型です。
struct IOSDestinationWarningPresentation: Equatable, Sendable {
    /// 未登録車両（VIN）警告を表示する場合は `true` です。
    let showsVINWarning: Bool
    /// 車両不明セッション警告を表示する場合は `true` です。
    let showsUnknownSessionWarning: Bool

    /// 警告カードを1件以上表示する場合は `true` です。
    var hasAnyWarning: Bool {
        showsVINWarning || showsUnknownSessionWarning
    }

    /// 現在の警告状態と車両管理フェーズから各警告の表示可否を導出します。
    ///
    /// 責務: 未登録 VIN 警告と車両不明セッション警告について、車両管理の識別・登録・編集フェーズ中の抑止条件を含めて表示可否を解決します。
    /// - Parameters:
    ///   - unassignedVINWarning: 現在の未登録車両の警告状態。
    ///   - vehicleUnknownSessionWarning: 現在の車両不明ログの警告状態。
    ///   - vehiclePhase: 現在の車両管理フェーズ。
    init(
        unassignedVINWarning: UnassignedObservedVINWarning,
        vehicleUnknownSessionWarning: VehicleUnknownSessionWarning,
        vehiclePhase: VehicleManagementState.Phase
    ) {
        self.showsVINWarning = IOSUnassignedObservedVINWarningVisibility.isVisible(
            warning: unassignedVINWarning,
            vehiclePhase: vehiclePhase
        )
        self.showsUnknownSessionWarning = IOSVehicleUnknownSessionWarningVisibility.isVisible(
            warning: vehicleUnknownSessionWarning,
            vehiclePhase: vehiclePhase
        )
    }
}
#endif
