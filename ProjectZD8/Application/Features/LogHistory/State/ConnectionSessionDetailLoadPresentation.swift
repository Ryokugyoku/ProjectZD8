import Foundation
import ZD8Domain

/// セッション詳細画面の「取得負荷と実測レート振り返り」カード向けの表示モデルです。
///
/// `ConnectionSession.acquisitionLoadSummary` が `nil`（未計測・旧セッション・別端末同期）の場合は生成されず、
/// カード自体を非表示にして `0` や「正常」への誤誘導を防ぎます。
nonisolated struct ConnectionSessionDetailLoadPresentation: Equatable, Sendable {
    /// セクション見出しのローカライズキーです。
    let sectionTitleKey: String
    /// 状態バッジのローカライズキーです。
    let statusBadgeKey: String
    /// 実測高頻度レート（Hz）の数値文字列です。`.high` 対象0件または未算出時は `"—"` です。
    let highRateValueText: String
    /// 実測高頻度レートの単位文字列です。未算出時は空文字です。
    let highRateUnitText: String
    /// 1周回あたりの平均所要時間（秒）の数値文字列です。未算出時は `"—"` です。
    let averageRoundValueText: String
    /// 平均周回時間の単位文字列です。未算出時は空文字です。
    let averageRoundUnitText: String
    /// 有効計測経過時間の整形済み文字列です。
    let validElapsedText: String
    /// 完了バッチ件数の整形済み数値文字列です。
    let completedBatchCountText: String
    /// 完了バッチ件数の単位ローカライズキーです。
    let completedBatchCountUnitKey: String
    /// 誤報防止4条件がすべて成立し、レート低下・高負荷の注意表示を出すかどうかです。
    let isRateDegradedOrHighLoad: Bool
    /// 注意ボックスの見出しローカライズキーです。条件未成立時は `nil` です。
    let noticeTitleKey: String?
    /// 注意ボックスの本文ローカライズキーです。条件未成立時は `nil` です。
    let noticeBodyKey: String?
    /// 「車両 PID 設定を見直す」導線の対象車両IDです。条件未成立または車両未紐付け時は `nil` です。
    let reviewPIDSettingsVehicleID: VehicleID?
    /// 「車両 PID 設定を見直す」ボタンのローカライズキーです。導線非表示時は `nil` です。
    let reviewPIDSettingsActionKey: String?
    /// Rawログから遅延推定された要約であるかを示します。実測保存済みまたは同期値では `false` です。
    let isEstimatedFromRawLogs: Bool
    /// Rawログ推定時に表示する補足注記のローカライズキーです。実測値では `nil` です。
    let estimationFootnoteKey: String?

    /// セッションの取得負荷要約から表示用モデルを構築します。
    ///
    /// 責務: `acquisitionLoadSummary == nil` 時は `nil` を返し、`effectiveStandardHighRateHz == nil` 時は `—` へ変換し、
    /// 4条件ガード成立かつ車両紐付け時のみ PID 設定見直し導線を有効化します。
    /// - Parameters:
    ///   - session: 表示対象の接続セッション。
    ///   - locale: 数値・時間の整形に使うロケール。
    /// - Returns: 負荷振り返りカード用の表示モデル。負荷要約未記録時は `nil`。
    static func make(
        from session: ConnectionSession,
        locale: Locale = .autoupdatingCurrent
    ) -> ConnectionSessionDetailLoadPresentation? {
        guard let summary = session.acquisitionLoadSummary else { return nil }
        let highRate = formattedDecimal(summary.effectiveStandardHighRateHz, fractionDigits: 1, unit: "Hz", locale: locale)
        let avgRound = formattedDecimal(summary.averageRoundDurationSeconds, fractionDigits: 2, unit: "s", locale: locale)
        let isDegraded = summary.isRateDegradedOrHighLoad
        let guidance = makeGuidance(isDegraded: isDegraded, vehicleID: session.vehicle?.id)
        let isEstimated = summary.isEstimatedFromRawLogs

        return ConnectionSessionDetailLoadPresentation(
            sectionTitleKey: "history.detail.load.title",
            statusBadgeKey: guidance.statusBadgeKey,
            highRateValueText: highRate.value,
            highRateUnitText: highRate.unit,
            averageRoundValueText: avgRound.value,
            averageRoundUnitText: avgRound.unit,
            validElapsedText: formattedElapsed(summary.validElapsedSeconds, locale: locale),
            completedBatchCountText: max(0, summary.completedBatchCount).formatted(.number.locale(locale)),
            completedBatchCountUnitKey: "history.detail.load.batches_unit",
            isRateDegradedOrHighLoad: isDegraded,
            noticeTitleKey: guidance.noticeTitleKey,
            noticeBodyKey: guidance.noticeBodyKey,
            reviewPIDSettingsVehicleID: guidance.reviewVehicleID,
            reviewPIDSettingsActionKey: guidance.reviewActionKey,
            isEstimatedFromRawLogs: isEstimated,
            estimationFootnoteKey: isEstimated ? "history.detail.load.estimated_note" : nil
        )
    }

    /// 負荷状態と車両紐付けの有無からバッジ・注意文言・PID設定見直し導線のキーを組み立てます。
    ///
    /// 責務: 4条件ガード成立時のみ警告表示を返し、さらに車両紐付け時だけPID設定見直し導線を有効化します。
    private static func makeGuidance(
        isDegraded: Bool,
        vehicleID: VehicleID?
    ) -> (
        statusBadgeKey: String,
        noticeTitleKey: String?,
        noticeBodyKey: String?,
        reviewVehicleID: VehicleID?,
        reviewActionKey: String?
    ) {
        guard isDegraded else {
            return ("history.detail.load.status.measured", nil, nil, nil, nil)
        }
        return (
            "history.detail.load.status.degraded",
            "history.detail.load.notice.title",
            "history.detail.load.notice.body",
            vehicleID,
            vehicleID == nil ? nil : "history.detail.load.action.review_pid_settings"
        )
    }

    /// 有限かつ非負の小数値と単位を整形し、`nil` または非有限値は `"—"` へ変換します。
    ///
    /// 責務: 未計測の `nil` 値を `0.0` に潰さず `"—"` と空単位で返します。
    private static func formattedDecimal(
        _ value: Double?,
        fractionDigits: Int,
        unit: String,
        locale: Locale
    ) -> (value: String, unit: String) {
        guard let value, value.isFinite, value >= 0 else {
            return ("—", "")
        }
        let formatted = value.formatted(
            .number.precision(.fractionLength(fractionDigits)).locale(locale)
        )
        return (formatted, unit)
    }

    /// 有効計測経過時間（秒）を指定ロケール向けの短縮表記へ整形します。
    ///
    /// 責務: 1分未満は秒表記、1分以上は時・分・秒の短縮表記へ変換します。
    private static func formattedElapsed(_ seconds: Double, locale: Locale) -> String {
        let clamped = seconds.isFinite ? max(0.0, seconds) : 0.0
        var calendar = Calendar.autoupdatingCurrent
        calendar.locale = locale
        let formatter = DateComponentsFormatter()
        formatter.calendar = calendar
        formatter.unitsStyle = .abbreviated
        if clamped < 60.0 {
            formatter.allowedUnits = [.second]
            formatter.zeroFormattingBehavior = .default
            return formatter.string(from: clamped.rounded()) ?? "\(Int(clamped.rounded()))s"
        }
        formatter.allowedUnits = [.hour, .minute, .second]
        formatter.zeroFormattingBehavior = .dropLeading
        return formatter.string(from: clamped.rounded()) ?? "\(Int(clamped.rounded()))s"
    }
}
