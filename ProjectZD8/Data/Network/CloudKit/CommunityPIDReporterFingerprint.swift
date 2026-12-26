import CryptoKit
import Foundation

/// コミュニティPID投稿・信頼性報告で使用するドメイン分離済み匿名識別子を生成します。
///
/// Private DB 用の `CloudKitAccountFingerprint` とは異なる接頭辞を付与し、公開DBと私的DB間の横断名寄せを防ぎます。
nonisolated enum CommunityPIDReporterFingerprint {
    /// 公開コミュニティPID機能専用のドメイン分離接頭辞です。
    private static let domainPrefix = "community-pid-reporter-v1:"

    /// アカウント識別子からドメイン分離済みの SHA-256 指紋を小文字16進で返します。
    ///
    /// 責務: `community-pid-reporter-v1:` 接頭辞付き UTF-8 バイト列を不可逆な匿名報告者識別子へ変換します。
    /// - Parameter accountIdentifier: アプリ固有の Apple アカウント識別子。
    /// - Returns: 小文字16進64文字のドメイン分離済み SHA-256 指紋。
    static func value(for accountIdentifier: String) -> String {
        let payload = Data((domainPrefix + accountIdentifier).utf8)
        return SHA256.hash(data: payload)
            .map { String(format: "%02x", $0) }
            .joined()
    }
}
