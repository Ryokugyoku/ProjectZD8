import Foundation
import ZD8Domain

/// CloudKit private database の Raw Payload および概要における `payloadFormatVersion` v2/v3 互換規則を判定します。
nonisolated enum ConnectionSessionTransferFormatPolicy {
    /// 標準 PID（8bit PID・送信ヘッダーなし）のみを含む従来セッション形式です。
    static let legacyPayloadFormatVersion: Int64 = 2
    /// 拡張 PID（16bit DID・送信ヘッダー・Service 0x22）を含む拡張セッション形式です。
    static let extendedPayloadFormatVersion: Int64 = 3

    /// Raw ログ列が v3 拡張転送形式を必要とするかを判定します。
    ///
    /// 責務: 16bit PID・送信ヘッダー・Service `0x22` のいずれかを含む場合に `true` を返します。
    /// - Parameter entries: 転送対象の未デコード Raw ログ一覧。
    /// - Returns: 拡張形式 v3 が必要であれば `true`。
    static func requiresExtendedPIDFormat(entries: [ConnectionSessionRawLogEntry]) -> Bool {
        entries.contains { $0.pid > 255 || $0.header != nil || $0.service == 0x22 }
    }

    /// Raw 転送パッケージに書き込むべき `payloadFormatVersion` を決定します。
    ///
    /// 責務: 拡張 PID を含む場合は `3`、標準 PID のみの場合は `2` を返します。
    /// - Parameter package: アップロード対象の Raw 転送パッケージ。
    /// - Returns: CloudKit レコードへ保存する `payloadFormatVersion`。
    static func payloadFormatVersion(for package: ConnectionSessionTransferPackage) -> Int64 {
        requiresExtendedPIDFormat(entries: package.entries)
            ? extendedPayloadFormatVersion
            : legacyPayloadFormatVersion
    }

    /// メタデータ公開時に `v3 → v2` ダウングレードを防止した `payloadFormatVersion` を決定します。
    ///
    /// 責務: セッションが `requiresExtendedPIDFormat == true` を保持していれば Raw 非保持再公開でも `3` を維持します。
    /// - Parameter session: 公開対象の接続セッション概要。
    /// - Returns: CloudKit メタデータレコードへ保存する `payloadFormatVersion`。
    static func payloadFormatVersion(for session: ConnectionSession) -> Int64 {
        session.requiresExtendedPIDFormat
            ? extendedPayloadFormatVersion
            : legacyPayloadFormatVersion
    }

    /// CloudKit から読み込んだ `payloadFormatVersion` が現行アプリで受理可能な形式かを判定します。
    ///
    /// 責務: `v2` および `v3` のみを受理し、欠落値や未対応バージョン（`v4` 以降等）を除外します。
    /// - Parameter rawVersion: CloudKit レコードから取得した `payloadFormatVersion`。
    /// - Returns: 受理可能であれば `true`。
    static func isSupportedPayloadFormatVersion(_ rawVersion: Int64?) -> Bool {
        rawVersion == legacyPayloadFormatVersion || rawVersion == extendedPayloadFormatVersion
    }
}
