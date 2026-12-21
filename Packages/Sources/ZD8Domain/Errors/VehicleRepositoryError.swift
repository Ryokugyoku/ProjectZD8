/// 車両の端末内保存または削除要求を処理できない状態です。
nonisolated public enum VehicleRepositoryError: Error, Equatable, Sendable {
    /// 製品データベースを準備できませんでした。
    case unavailable
    /// 指定した車両が対象アカウントの保存先に見つかりませんでした。
    case notFound
}
