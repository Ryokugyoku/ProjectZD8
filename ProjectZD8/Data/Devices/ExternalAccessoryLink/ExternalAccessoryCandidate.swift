#if os(iOS) || os(macOS)
import Foundation

/// ExternalAccessoryフレームワークに依存せず扱うBluetooth Classicアクセサリー候補です。
nonisolated struct ExternalAccessoryCandidate: Equatable, Sendable {
    /// 非可逆の安定システム識別子です。
    let systemIdentifier: String

    /// 画面表示やログ向けの名称です。
    let displayName: String

    /// アクセサリーが公開しているExternalAccessoryプロトコル文字列です。
    let protocolStrings: [String]

    /// OSが接続済みとして報告しているかどうかです。
    let isConnected: Bool

    /// Bluetooth Classicアクセサリー候補を生成します。
    ///
    /// 責務: フレームワーク非依存のリンク層で参照するアクセサリー候補情報を不変値として保持します。
    /// - Parameters:
    ///   - systemIdentifier: 非可逆の安定システム識別子。
    ///   - displayName: 表示用の名称。
    ///   - protocolStrings: アクセサリーが公開するプロトコル文字列一覧。
    ///   - isConnected: OSが接続済みとして報告しているかどうか。
    init(
        systemIdentifier: String,
        displayName: String,
        protocolStrings: [String],
        isConnected: Bool
    ) {
        self.systemIdentifier = systemIdentifier
        self.displayName = displayName
        self.protocolStrings = protocolStrings
        self.isConnected = isConnected
    }
}
#endif
