import Foundation

/// 物理通信を行わない製品内デモOBDアダプターの予約済みシステム識別子を判定する規則です。
nonisolated public enum DemoOBDAdapterIdentifierPolicy: Sendable {
    /// デモアダプター用システム識別子に共通する予約済みスキーム接頭辞です。
    public static let reservedPrefix = "projectzd8://demo-"

    /// デモUSB終端を識別する予約済みシステム識別子一覧です。
    public static let usbSystemIdentifiers = [
        "projectzd8://demo-usb",
        "projectzd8://demo-usb-2",
        "projectzd8://demo-usb-3"
    ]

    /// デモBluetooth終端を識別する予約済みシステム識別子一覧です。
    public static let bluetoothSystemIdentifiers = [
        "projectzd8://demo-bluetooth",
        "projectzd8://demo-bluetooth-2",
        "projectzd8://demo-bluetooth-3"
    ]

    /// すべての予約済みデモシステム識別子一覧です。
    public static let allSystemIdentifiers = usbSystemIdentifiers + bluetoothSystemIdentifiers

    /// 指定されたシステム識別子が予約済みデモアダプターを表すか判定します。
    ///
    /// 責務: 任意のシステム識別子を正規化し、予約済みデモ識別子接頭辞へ一致するかを判定します。
    /// - Parameter systemIdentifier: 判定対象のシステム識別子。
    /// - Returns: 予約済みデモ識別子に一致する場合は `true`。
    public static func isDemoSystemIdentifier(_ systemIdentifier: String) -> Bool {
        let normalized = systemIdentifier
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return normalized.hasPrefix(reservedPrefix)
    }
}
