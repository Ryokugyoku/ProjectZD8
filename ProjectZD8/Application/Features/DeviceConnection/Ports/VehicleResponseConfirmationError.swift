/// 車両の応答確認を完了できず、アダプターの再初期化やリンク確認が必要になった理由です。
nonisolated enum VehicleResponseConfirmationError: Error, Equatable, Sendable {
    /// `0100` の応答期限切れ後、同一占有権内でのプロンプト再同期および `ATZ` 再初期化でも境界を回復できませんでした。
    case needsReinitialization
}
