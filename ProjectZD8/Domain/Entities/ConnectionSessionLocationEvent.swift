import Foundation

/// 位置記録の状態変化です。軌跡が無い理由や途中からの記録を表します。
nonisolated public struct ConnectionSessionLocationEvent: Equatable, Sendable {
    /// セッション内の番号(昇順)。
    public let ordinal: Int
    /// 状態が変化した実時間。
    public let occurredAt: Date
    /// 状態の種類。
    public let kind: ConnectionSessionLocationEventKind

    /// 各項目を指定して `ConnectionSessionLocationEvent` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        ordinal: Int,
        occurredAt: Date,
        kind: ConnectionSessionLocationEventKind
    ) {
        self.ordinal = ordinal
        self.occurredAt = occurredAt
        self.kind = kind
    }
}
