import CryptoKit
import Foundation

/// Apple アカウント識別子を平文で保存しないための指紋です。
nonisolated enum CloudKitAccountFingerprint {
    /// アカウント識別子の SHA-256 を小文字16進で返します。
    ///
    /// 責務: 1件の Apple 識別子を、元に戻せない小文字16進の値へ変換します。
    /// - Parameter accountIdentifier: アプリ固有の Apple アカウント識別子。
    /// - Returns: 小文字16進64文字の SHA-256。
    static func value(for accountIdentifier: String) -> String {
        SHA256.hash(data: Data(accountIdentifier.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}
