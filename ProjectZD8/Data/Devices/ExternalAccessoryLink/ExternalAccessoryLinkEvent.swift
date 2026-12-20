#if os(iOS) || os(macOS)
import Foundation

/// ExternalAccessoryリンク役から届く接続・切断イベントです。
nonisolated enum ExternalAccessoryLinkEvent: Equatable, Sendable {
    /// アクセサリーが接続されました。
    case didConnect(ExternalAccessoryCandidate)

    /// 指定識別子のアクセサリーが切断されました。
    case didDisconnect(systemIdentifier: String)
}
#endif
