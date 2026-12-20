#if os(iOS) || os(macOS)
import Foundation

/// Bluetooth Classic（ExternalAccessory）用システム識別子の妥当性を検証する純粋型です。
nonisolated struct ExternalAccessoryLinkIdentifierPolicy: Sendable {
    /// ExternalAccessoryシステム識別子に必須の接頭辞です。
    static let requiredPrefix = "external-accessory:"

    /// システム識別子が有効なExternalAccessory形式かを判定します。
    ///
    /// 責務: 非空かつ `external-accessory:` 接頭辞を持ち、接頭辞の後に1文字以上あることを検証します。
    /// - Parameter systemIdentifier: 検証対象のシステム識別子。
    /// - Returns: 妥当な識別子であれば `true`。
    func isValid(_ systemIdentifier: String) -> Bool {
        validatedIdentifier(from: systemIdentifier) != nil
    }

    /// 妥当なExternalAccessoryシステム識別子を正規化して返します。
    ///
    /// 責務: 前後空白を除いた上で `external-accessory:` 接頭辞と後続1文字以上を検証し、妥当な値だけを返します。
    /// - Parameter systemIdentifier: 検証対象のシステム識別子。
    /// - Returns: 妥当な場合は正規化済み識別子、不正な場合は `nil`。
    func validatedIdentifier(from systemIdentifier: String) -> String? {
        let trimmed = systemIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.hasPrefix(Self.requiredPrefix) else {
            return nil
        }
        let suffix = trimmed.dropFirst(Self.requiredPrefix.count)
        guard !suffix.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return trimmed
    }
}
#endif
