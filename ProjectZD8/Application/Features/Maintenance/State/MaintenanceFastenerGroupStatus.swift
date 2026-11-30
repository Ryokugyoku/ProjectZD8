import Foundation

/// 締結グループの進み具合と、分解時との食い違いです。
nonisolated struct MaintenanceFastenerGroupStatus: Equatable, Sendable {
    /// チェックリストの本数です。
    let total: Int
    /// 締め付けを済ませた本数です。
    let checked: Int
    /// 回収した本数が、部位の本数に足りないかを示します。
    let removalShortage: Bool
    /// 回収した本数と組立時の本数が合わないかを示します。
    let countMismatch: Bool
    /// 全部の本数を済ませたかを示します。
    let isComplete: Bool
}
