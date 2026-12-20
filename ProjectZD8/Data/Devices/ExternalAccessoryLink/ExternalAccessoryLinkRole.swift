#if os(iOS) || os(macOS)
import Foundation

/// ExternalAccessoryの接続監視とセッション生成を具象型なしで表す境界です。テストはこのプロトコルのフェイクを注入します。
@MainActor
protocol ExternalAccessoryLinkRole: AnyObject {
    /// 接続・切断イベントの通知先です。
    var eventHandler: (@MainActor (ExternalAccessoryLinkEvent) -> Void)? { get set }

    /// アクセサリー接続・切断通知の監視を開始します。
    ///
    /// 責務: OSのExternalAccessoryローカル通知購読を開始します。
    func startMonitoring()

    /// アクセサリー接続・切断通知の監視を停止します。
    ///
    /// 責務: OSのExternalAccessoryローカル通知購読を解除します。
    func stopMonitoring()

    /// 現在OSが接続中として報告しているExternalAccessory一覧を返します。
    ///
    /// 責務: 現在接続済みのExternalAccessoryをフレームワーク非依存の候補一覧へ変換して返します。
    /// - Returns: 接続済みアクセサリー候補一覧。
    func connectedAccessories() -> [ExternalAccessoryCandidate]

    /// 指定識別子とプロトコル文字列に対応するセッションを生成します。
    ///
    /// 責務: 対象アクセサリーの接続済み実体とプロトコルから入出力セッションを開設可能なポートを生成します。
    /// - Parameters:
    ///   - systemIdentifier: 接続対象のシステム識別子。
    ///   - protocolString: 使用するExternalAccessoryプロトコル文字列。
    /// - Returns: 生成できたセッションポート。対象不在や生成失敗時は `nil`。
    func openSession(systemIdentifier: String, protocolString: String) -> (any ExternalAccessorySessionPort)?
}
#endif
