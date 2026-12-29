import Foundation

/// Raw件数とバイト数を含む alert 本文を表示文字列へ変換します。
///
/// ローカライズ解決、バイト数表記、書式ロケールを注入でき、既定値は従来の View と同じ挙動です。
struct ConnectionHistoryRawSummaryMessageFormatter {
    /// ローカライズキーを書式文字列へ解決します。
    let localizedFormat: (String) -> String
    /// 非負のバイト数を表示用の容量文字列へ変換します。
    let byteCountText: (Int64) -> String
    /// 件数と容量を書式へ埋め込む時のロケールです。
    let locale: Locale

    /// ローカライズ解決、容量表記、ロケールを固定して生成します。
    ///
    /// 責務: Raw集計本文の整形に使うロケール依存の処理を1組にまとめます。
    /// - Parameters:
    ///   - localizedFormat: ローカライズキーを書式文字列へ解決する処理。既定は String Catalog の参照。
    ///   - byteCountText: バイト数を容量文字列へ変換する処理。既定は `ByteCountFormatter` の `.file` 表記。
    ///   - locale: 書式へ値を埋め込む時のロケール。既定は自動更新の現在ロケール。
    init(
        localizedFormat: @escaping (String) -> String = { String(localized: String.LocalizationValue($0)) },
        byteCountText: @escaping (Int64) -> String = { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) },
        locale: Locale = .autoupdatingCurrent
    ) {
        self.localizedFormat = localizedFormat
        self.byteCountText = byteCountText
        self.locale = locale
    }

    /// 指定された Locale に追従する整形器を生成します。
    ///
    /// 責務: バンドル解決・容量整形・数値書式をすべて指定 Locale へ揃えたインスタンスを返します。
    /// - Parameter locale: 追従対象の Locale。
    /// - Returns: 指定 Locale 向けの Raw 集計メッセージ整形器。
    static func localized(_ locale: Locale) -> ConnectionHistoryRawSummaryMessageFormatter {
        let detailFormatter = ConnectionSessionDetailTextFormatter(locale: locale)
        return ConnectionHistoryRawSummaryMessageFormatter(
            localizedFormat: { key in
                if locale == .autoupdatingCurrent || locale == .current {
                    return String(localized: String.LocalizationValue(key))
                }
                return ConnectionHistoryLocalizationBundle.localizedString(key, locale: locale)
            },
            byteCountText: { detailFormatter.byteCountText($0) },
            locale: locale
        )
    }

    /// Raw件数と容量を書式付き文言へ埋め込みます。
    ///
    /// 責務: 1件の書式キー、件数、バイト数を、負のバイト数を0とした警告本文へ変換します。
    /// - Parameters:
    ///   - formatKey: `%lld` と `%@` を含む書式のローカライズキー。
    ///   - recordCount: 本文へ埋め込むRaw件数。
    ///   - byteCount: 本文へ埋め込むRaw合計バイト数。負値は0として扱います。
    /// - Returns: 件数と容量を含むユーザー向け本文。
    func text(formatKey: String, recordCount: Int64, byteCount: Int64) -> String {
        let format = localizedFormat(formatKey)
        let bytes = byteCountText(max(0, byteCount))
        return String(format: format, locale: locale, recordCount, bytes)
    }

    /// 接続履歴 alert 本文を現在ロケール向けの表示文字列へ変換します。
    ///
    /// 責務: Raw集計文言および一括操作確認文言の書式解決と数値・容量埋め込みをiOS/macOS共通で提供します。
    /// - Parameter message: Applicationが準備した alert 本文。
    /// - Returns: 整形済みの表示文字列。
    func text(for message: ConnectionHistoryAlertMessage) -> String {
        switch message {
        case let .localized(key):
            localizedFormat(key)
        case let .rawSummary(formatKey, recordCount, byteCount):
            text(formatKey: formatKey, recordCount: recordCount, byteCount: byteCount)
        case let .batchDeletion(sessionCount, recordCount, byteCount):
            batchDeletionText(sessionCount: sessionCount, recordCount: recordCount, byteCount: byteCount)
        case let .batchRawRemoval(safeCount, warningCount, recordCount, byteCount):
            batchRawRemovalText(
                safeCount: safeCount,
                warningCount: warningCount,
                recordCount: recordCount,
                byteCount: byteCount
            )
        case let .batchStopReview(sessionCount):
            batchStopReviewText(sessionCount: sessionCount)
        }
    }

    /// まとめて削除確認の本文を整形します。
    ///
    /// 責務: 削除対象セッション件数・Raw合計件数・合計容量を書式文字列へ埋め込みます。
    private func batchDeletionText(sessionCount: Int, recordCount: Int64, byteCount: Int64) -> String {
        let format = localizedFormat("history.batch.confirm.delete.message")
        let bytes = byteCountText(max(0, byteCount))
        return String(
            format: format,
            locale: locale,
            Int64(max(0, sessionCount)),
            max(0, recordCount),
            bytes
        )
    }

    /// まとめて容量解放確認の本文を整形します。
    ///
    /// 責務: iCloud保管確認済み件数・未確認件数（警告あり時）・Raw合計件数・合計容量を書式文字列へ埋め込みます。
    private func batchRawRemovalText(
        safeCount: Int,
        warningCount: Int,
        recordCount: Int64,
        byteCount: Int64
    ) -> String {
        let bytes = byteCountText(max(0, byteCount))
        if warningCount <= 0 {
            let format = localizedFormat("history.batch.confirm.release_raw.safe.message")
            return String(
                format: format,
                locale: locale,
                Int64(max(0, safeCount)),
                max(0, recordCount),
                bytes
            )
        }
        let format = localizedFormat("history.batch.confirm.release_raw.warning.message")
        return String(
            format: format,
            locale: locale,
            Int64(max(0, safeCount)),
            Int64(max(0, warningCount)),
            max(0, recordCount),
            bytes
        )
    }

    /// まとめて正式データ扱い（停止確認）の本文を整形します。
    ///
    /// 責務: 確認対象セッション件数を停止確認メッセージへ埋め込みます。
    private func batchStopReviewText(sessionCount: Int) -> String {
        let format = localizedFormat("history.batch.confirm.stop_review.message")
        return String(format: format, locale: locale, Int64(max(0, sessionCount)))
    }
}
