#if os(iOS) || os(macOS)
import Foundation
@testable import ProjectZD8

/// `ExternalAccessoryLinkRole` のテスト用フェイクです。
@MainActor
final class ExternalAccessoryLinkRoleFake: ExternalAccessoryLinkRole {
    /// ロール呼び出しの記録です。
    enum Call: Equatable {
        /// 監視開始です。
        case startMonitoring
        /// 監視停止です。
        case stopMonitoring
        /// セッション生成要求です。
        case openSession(systemIdentifier: String, protocolString: String)
    }

    /// 接続・切断イベントの通知先です。
    var eventHandler: (@MainActor (ExternalAccessoryLinkEvent) -> Void)?

    /// ロールの呼び出し履歴です。
    private(set) var calls: [Call] = []

    /// `connectedAccessories()` が返す候補一覧です。
    var connectedCandidates: [ExternalAccessoryCandidate] = []

    /// `openSession` 呼び出し時に返すセッション生成クロージャです。
    var sessionFactory: (@MainActor (String, String) -> (any ExternalAccessorySessionPort)?)?

    /// 既定生成されたセッション一覧です。
    private(set) var openedSessions: [ExternalAccessorySessionPortFake] = []

    /// アクセサリー監視の開始を記録します。
    ///
    /// 責務: `startMonitoring()` の呼び出し履歴を追加します。
    func startMonitoring() {
        calls.append(.startMonitoring)
    }

    /// アクセサリー監視の停止を記録します。
    ///
    /// 責務: `stopMonitoring()` の呼び出し履歴を追加します。
    func stopMonitoring() {
        calls.append(.stopMonitoring)
    }

    /// 現在接続済みとして設定された候補一覧を返します。
    ///
    /// 責務: テストが設定した候補一覧をそのまま返します。
    /// - Returns: 接続済み候補一覧。
    func connectedAccessories() -> [ExternalAccessoryCandidate] {
        connectedCandidates
    }

    /// 指定識別子とプロトコルに対するセッションを生成します。
    ///
    /// 責務: 呼び出し履歴を記録し、注入ファクトリまたは既定のフェイクセッションを返します。
    /// - Parameters:
    ///   - systemIdentifier: 対象識別子。
    ///   - protocolString: 使用プロトコル文字列。
    /// - Returns: 生成されたセッションポート。
    func openSession(systemIdentifier: String, protocolString: String) -> (any ExternalAccessorySessionPort)? {
        calls.append(.openSession(systemIdentifier: systemIdentifier, protocolString: protocolString))
        if let sessionFactory {
            return sessionFactory(systemIdentifier, protocolString)
        }
        let session = ExternalAccessorySessionPortFake()
        openedSessions.append(session)
        return session
    }

    /// テストから接続・切断イベントを送信します。
    ///
    /// 責務: 設定された `eventHandler` へイベントを届けます。
    /// - Parameter event: 送信するイベント。
    func emit(_ event: ExternalAccessoryLinkEvent) {
        eventHandler?(event)
    }
}
#endif
