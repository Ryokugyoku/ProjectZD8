import SwiftUI

/// 終了表示（ロック画面・Dynamic Island expanded bottom）下部に、実測レート低下・高負荷時のみ控えめな1行オレンジ注意を描画します。
///
/// `noticeKey` が `nil` または空の場合は何も描画せず、既存終了表示の余白を崩しません。
struct RecordingSessionLiveActivityEndedLoadNoticeView: View {
    /// 表示する注意文言のローカライズキーです。条件未成立時は `nil` です。
    let noticeKey: String?

    /// 条件成立時のみヘアライン区切り線と1行オレンジ注意を描画します。
    ///
    /// 責務: ロック画面・Dynamic Island 共通で、控えめな負荷振り返り注意を1行に収めて表示します。
    var body: some View {
        if let noticeKey, !noticeKey.isEmpty {
            VStack(alignment: .leading, spacing: RecordingSessionLiveActivityMetrics.endedNoticeContentSpacing) {
                Divider()
                HStack(spacing: RecordingSessionLiveActivityMetrics.statusSpacing) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2.weight(.semibold))
                        .accessibilityHidden(true)
                    Text(LocalizedStringKey(noticeKey))
                        .font(.caption2.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .foregroundStyle(RecordingSessionLiveActivityPalette.warning)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("live-activity-ended-polling-load-notice")
        }
    }
}
