import Foundation

/// 車両横断比較へ投入する接続セッションメタ情報と単一セッション観察結果の組です。
nonisolated public struct VehicleTelemetrySessionEntry: Equatable, Sendable {
    /// 接続セッションのメタ情報です。
    public let session: ConnectionSession
    /// セッションに対して算出された単一セッション観察結果です。
    public let observation: SessionTelemetryObservation

    /// セッションと観察結果を組にして生成します。
    ///
    /// 責務: 比較対象のセッション状態・保管状態と決定論的観察結果を対応付けます。
    /// - Parameters:
    ///   - session: 接続セッション。
    ///   - observation: 単一セッションの観察結果。
    public init(session: ConnectionSession, observation: SessionTelemetryObservation) {
        self.session = session
        self.observation = observation
    }
}
