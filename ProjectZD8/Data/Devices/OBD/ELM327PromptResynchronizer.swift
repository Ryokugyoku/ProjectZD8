import Foundation

/// 応答境界を見失ったELM/STN接続で、次のプロンプトまで読み捨てて境界を合わせ直します。
///
/// 空の復帰文字は直前のコマンドを再実行させるため使いません。代わりに読取専用の識別要求 `ATI` を送り、
/// 識別文字列を含む応答のプロンプトまで読みます。期限切れ後に遅れて届いた応答や空プロンプトが先に読める場合があるため、
/// 読取は最大3回(遅れ応答・残プロンプトと `ATI` の応答)に限ります。各読取はトランスポートのタイムアウトで返ります。
nonisolated struct ELM327PromptResynchronizer: Sendable {
    /// 1回の再同期で読むプロンプト区切りの応答の上限です。
    static let maximumReads = 3
    /// 識別文字列として受け入れる大文字化キーワードです。
    private static let identityKeywords = ["ELM", "STN", "OBDLINK"]

    /// 状態を持たない再同期手順を生成します。
    ///
    /// 責務: プロンプト再同期の手順を構築します。
    init() {}

    /// 識別要求を送り、その応答のプロンプトまでを読み捨てます。
    ///
    /// 責務: 開いているトランスポートの応答境界を `ATI` の応答の直後へ合わせます。
    /// - Parameter transport: 開いているELM/STNバイトストリーム。
    /// - Throws: 上限回数内に識別文字列を含む応答が無い場合は `LiveTelemetryLinkRecoveryError.timedOut`、
    ///   送受信の失敗はトランスポートのエラー。
    func resync(_ transport: any OBDCommandTransport) async throws {
        try await transport.write(ELM327Command.adapterIdentity.encodedData)
        for _ in 0..<Self.maximumReads {
            let data = try await transport.readUntilPrompt()
            let text = String(decoding: data, as: UTF8.self)
            if Self.isIdentityResponse(text) { return }
        }
        throw LiveTelemetryLinkRecoveryError.timedOut
    }

    /// 受信応答が空でなく、アダプター識別文字列を含んでいるかどうかを判定します。
    ///
    /// 責務: 空プロンプトや遅れた `NO DATA`・`OK`・数値応答を弾き、`ATI` 由来の識別行だけを同期完了とみなします。
    /// - Parameter response: プロンプトまでの加工前応答文字列。
    /// - Returns: 識別キーワードを含む有効行があれば `true`。
    static func isIdentityResponse(_ response: String) -> Bool {
        let lines = ELM327ResponseLines.normalizedLines(of: response)
            .filter { $0 != ELM327Command.adapterIdentity.rawValue }
        guard !lines.isEmpty else { return false }
        return lines.contains { line in
            identityKeywords.contains(where: line.contains)
        }
    }
}
