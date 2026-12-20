#if os(iOS) || os(macOS)
import Foundation

/// ExternalAccessoryセッションから届くストリームイベントです。
nonisolated enum ExternalAccessorySessionEvent: Equatable, Sendable {
    /// 入出力ストリームの双方が開通し、送受信できるようになりました。
    case opened

    /// 入力ストリームからバイト列を受信しました。
    case bytesReceived(Data)

    /// 出力ストリームに書き込み余地が生じました。
    case spaceAvailable

    /// ストリームでエラーが発生しました。
    case failed(errorDescription: String?)

    /// ストリームが終端へ達しました。
    case ended
}
#endif
