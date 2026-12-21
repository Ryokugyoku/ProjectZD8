import Foundation
import ZD8Domain

/// 接続セッション詳細画面の判定、文字列整形、ローカライズキーの選択を返します。
///
/// iOS と macOS の詳細画面で共通に使う純粋な表示変換です。ローカライズキーは `String` で返し、View 側で `LocalizedStringKey` に包みます。
struct ConnectionSessionDetailTextFormatter {
    /// 走行KPIセクション見出しのローカライズキーです。
    nonisolated static let drivingKPISectionTitleKey = "history.detail.kpi.title"
    /// ローカルRaw未保持かつ未集計時に表示する控えめな注記のローカライズキーです。
    nonisolated static let drivingKPIUnavailableNoteKey = "history.detail.kpi.unavailable_local_raw"

    /// 文言と容量の整形に使うロケールです。
    let locale: Locale

    /// ロケールを固定して生成します。
    ///
    /// 責務: 詳細画面の表示変換に使うロケールを保持します。
    /// - Parameter locale: 文言・容量の整形に使う Locale。既定は自動更新の現在ロケール。
    init(locale: Locale = .autoupdatingCurrent) {
        self.locale = locale
    }

    /// 詳細画面の取得元端末表示を返します。
    ///
    /// 責務: 1件のセッションの取得元端末を、履歴一覧と同じ規則でプラットフォーム付き表示名へ変換します。
    /// - Parameter session: 取得元端末を表示するセッション。
    /// - Returns: `端末名 (プラットフォーム)`、または `history.device.unknown` の文言。
    func acquisitionDeviceText(_ session: ConnectionSession) -> String {
        ConnectionHistorySessionTextFormatter(locale: locale).acquisitionDeviceText(session)
    }

    /// 停止確認カードの本文に使うローカライズキーを返します。
    ///
    /// 責務: 1件のセッションの観測済み終了理由を、車両無応答か接続断の本文キーへ変換します。
    /// - Parameter session: 停止確認を表示するセッション。
    /// - Returns: `history.stop_review.card.no_response` または `history.stop_review.card.connection_lost`。
    func stopReviewMessageKey(_ session: ConnectionSession) -> String {
        session.endReason == .vehicleNoResponse
            ? "history.stop_review.card.no_response"
            : "history.stop_review.card.connection_lost"
    }

    /// バイト数を現在 Locale 向けのファイル容量表現へ変換します。
    ///
    /// 責務: 1件のバイト数を、負の値を0として扱ったファイル容量文字列へ変換します。
    /// - Parameter bytes: Raw Payload の合計バイト数。
    /// - Returns: 指定 Locale へ整形した容量文字列。
    func byteCountText(_ bytes: Int64) -> String {
        let clamped = max(0, bytes)
        if locale == .autoupdatingCurrent || locale == .current {
            return ByteCountFormatter.string(fromByteCount: clamped, countStyle: .file)
        }
        return clamped.formatted(.byteCount(style: .file).locale(locale))
    }

    /// セッションの正式データ判定を短い表示値へ変換します。
    ///
    /// 責務: 1件のセッションの接続状態・停止確認・終了状態から、判定の文言を1つ選びます。
    /// - Parameter session: 判定を表示するセッション。
    /// - Returns: 接続中、要確認、ユーザー承認済み、正式、中断のいずれかの文言。
    func dispositionText(_ session: ConnectionSession) -> String {
        if session.status == .connected { return localizedString("history.status.connected") }
        if session.needsStopReview { return localizedString("history.detail.disposition.review") }
        if session.stopReviewDecision == .userInitiated {
            return localizedString("history.detail.disposition.user_accepted")
        }
        return session.status == .completed
            ? localizedString("history.detail.disposition.regular")
            : localizedString("history.status.interrupted")
    }

    /// アプリが観測した終了理由の表示文字列を返します。
    ///
    /// 責務: 1件のセッションの任意終了理由を、文言または未観測を示す `—` へ変換します。
    /// - Parameter session: 終了理由を表示するセッション。
    /// - Returns: 終了理由の文言。終了理由が無い場合は `—`。
    func observedEndReasonText(_ session: ConnectionSession) -> String {
        guard let reason = session.endReason else { return "—" }
        return localizedString(reason.historyLocalizationKey)
    }

    /// 履歴表示用の現在状態に対応するローカライズキーを返します。
    ///
    /// 責務: 1件のセッションの状態を、接続中・完了・中断のローカライズキーへ変換します。
    /// - Parameter session: 状態を表示するセッション。
    /// - Returns: View 側で `LocalizedStringKey` に包むローカライズキー。
    func sessionStatusKey(_ session: ConnectionSession) -> String {
        switch session.status {
        case .connected: "history.status.connected"
        case .completed: "history.status.completed"
        case .interrupted: "history.status.interrupted"
        }
    }

    /// 保管状態バッジの見出しを現在の Locale で解決した文字列として返します。
    ///
    /// 責務: View 内で `String(localized:)` を呼ばずにローカル/クラウド保管状態の見出しを返します。
    /// - Parameter badge: 変換対象の保管状態バッジ。
    /// - Returns: 指定 Locale 向けの保管状態見出し文字列。
    func storageBadgeTitle(_ badge: ConnectionHistoryRawStatusBadge) -> String {
        localizedString(badge.titleKey)
    }

    /// Mac への永続取り込み受領証の状態文字列を返します。
    ///
    /// 責務: 取り込み完了フラグを検証済みまたは保留中の表示文字列へ変換します。
    /// - Parameter isImported: Mac への取り込みが完了しているか。
    /// - Returns: 指定 Locale 向けの取り込み状態文字列。
    func macImportStatusText(isImported: Bool) -> String {
        localizedString(isImported ? "history.raw.mac.verified" : "history.raw.mac.pending")
    }

    /// iCloud 取得確認アラート用の予定容量付き本文を返します。
    ///
    /// 責務: 予定バイト数を負値保護付きで容量表現へ変換し、確認メッセージ書式へ埋め込みます。
    /// - Parameter byteCount: iCloud から取得する Raw ログの予定バイト数。
    /// - Returns: 指定 Locale 向けの容量を含む確認本文。
    func downloadConfirmationMessage(byteCount: Int64) -> String {
        let format = localizedString("analysis.download.confirm.message")
        return String(format: format, locale: locale, byteCountText(byteCount))
    }

    /// セッションを車両別の学習抽出へ使用できるかを返します。
    ///
    /// 責務: 車両の確定、ローカル Raw の保持、記録件数、Mac への取り込み完了がすべて揃っているかを判定します。
    /// - Parameter session: 判定するセッション。
    /// - Returns: すべての条件を満たす場合は `true`。
    func isTrainingReady(_ session: ConnectionSession) -> Bool {
        session.vehicle != nil
            && session.rawLogSummary.localState == .available
            && session.rawLogSummary.recordCount > 0
            && session.rawLogSummary.isDurablyImportedByMac
    }

    /// 解析カードの補足に使う、解析対象の Raw ログ件数の文字列を返します。
    ///
    /// 責務: 1件のセッションの Raw 記録件数を、現在 Locale で整形した補足文へ変換します。
    /// - Parameter session: 解析対象のセッション。
    /// - Returns: `analysis.card.caption` に件数を埋め込んだ文字列。
    func analysisCardCaption(_ session: ConnectionSession) -> String {
        String(
            format: localizedString("analysis.card.caption"),
            locale: locale,
            session.rawLogSummary.recordCount
        )
    }

    /// 走行KPIのエンジン回転数を現在 Locale 向けの整数表記へ整形します。
    ///
    /// 責務: 有限値の回転数を小数なし・桁区切り付きの文字列へ変換します。
    /// - Parameter rpm: 最高エンジン回転数（rpm）。
    /// - Returns: 指定 Locale に追従した整数文字列。非有限値時は `"—"`。
    func drivingKPIRPMText(_ rpm: Double) -> String {
        Self.formattedDrivingKPIRPM(rpm, locale: locale)
    }

    /// 走行KPIの最高車速を現在 Locale 向けの数値表記（小数0〜1桁）へ整形します。
    ///
    /// 責務: 有限値の車速を指定 Locale の小数表記へ変換します。
    /// - Parameter speedKilometersPerHour: 最高車速（km/h）。
    /// - Returns: 指定 Locale に追従した数値文字列。非有限値時は `"—"`。
    func drivingKPISpeedText(_ speedKilometersPerHour: Double) -> String {
        Self.formattedDrivingKPIDecimalMetric(speedKilometersPerHour, locale: locale)
    }

    /// 走行KPIの温度指標（油温・水温）を現在 Locale 向けの数値表記（小数0〜1桁）へ整形します。
    ///
    /// 責務: 有限値の温度（氷点下の負値を含む）を指定 Locale の小数表記へ変換します。
    /// - Parameter celsius: 最高温度（°C）。
    /// - Returns: 指定 Locale に追従した数値文字列。非有限値時は `"—"`。
    func drivingKPITemperatureText(_ celsius: Double) -> String {
        Self.formattedDrivingKPIDecimalMetric(celsius, locale: locale)
    }

    /// ローカルRawログ未保持かつKPI未集計時に表示する控えめな注記文言を返します。
    ///
    /// 責務: View 内で `String(localized:)` を直呼びせず、現在 Locale 向けの1行案内文を解決します。
    /// - Returns: 解決済みの案内文字列。
    func drivingKPIUnavailableNoteText() -> String {
        localizedString(Self.drivingKPIUnavailableNoteKey)
    }

    /// エンジン回転数を指定 Locale 向けの整数文字列へ整形します。
    ///
    /// 責務: `nonisolated` 文脈からも利用できる純粋な回転数整形を提供します。
    /// - Parameters:
    ///   - rpm: エンジン回転数（rpm）。
    ///   - locale: 適用する Locale。
    /// - Returns: 小数0桁・桁区切り付きの文字列。非有限時は `"—"`。
    nonisolated static func formattedDrivingKPIRPM(_ rpm: Double, locale: Locale) -> String {
        guard rpm.isFinite else { return "—" }
        return rpm.formatted(.number.precision(.fractionLength(0)).locale(locale))
    }

    /// 車速・温度などの小数対応KPI値を指定 Locale 向けの文字列（小数0〜1桁）へ整形します。
    ///
    /// 責務: `nonisolated` 文脈からも利用できる純粋な小数指標整形を提供します。
    /// - Parameters:
    ///   - value: 指標数値。
    ///   - locale: 適用する Locale。
    /// - Returns: 小数0〜1桁のロケール追従文字列。非有限時は `"—"`。
    nonisolated static func formattedDrivingKPIDecimalMetric(_ value: Double, locale: Locale) -> String {
        guard value.isFinite else { return "—" }
        return value.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
    }

    /// 指定 Locale に応じてローカライズ文字列を解決します。
    ///
    /// 責務: システム追従時は `String(localized:)` を、明示 Locale 指定時は専用バンドル解決を使用します。
    private func localizedString(_ key: String) -> String {
        if locale == .autoupdatingCurrent || locale == .current {
            return String(localized: String.LocalizationValue(key))
        }
        return ConnectionHistoryLocalizationBundle.localizedString(key, locale: locale)
    }
}
