import SwiftUI

/// ロック画面(と通知センター)に出す、記録終了後の表示です。余白を詰め、走行時間と各種の最大値を大きく横いっぱいに並べます。
/// [切断]ボタンと動くタイマーは出しません。
struct RecordingSessionLiveActivityEndedView: View {
    /// 見出し領域と走行時間領域の左右バランスを保つためのレイアウト定数です。
    private enum Layout {
        /// 車両名・終了文言領域に最低限確保する幅（pt）です。
        static let titleMinWidth: CGFloat = 96
        /// 走行時間ラベルの最小縮小倍率です。
        static let labelMinimumScaleFactor: CGFloat = 0.75
        /// 右端の走行時間表示に許容する Dynamic Type の上限です。
        static let maximumDynamicTypeSize: DynamicTypeSize = .xxLarge
    }

    /// Live Activityの最新の表示内容です。
    let state: RecordingSessionActivityAttributes.ContentState
    /// 走行時間と最大値です。
    let summary: RecordingSessionActivityAttributes.EndedSummary

    /// 見出し・走行時間・最大値を縦に配置します。
    ///
    /// 責務: 狭幅や Dynamic Type 拡大環境でも左右のタイトル領域と終了走行時間の双方が読み取れるよう配置します。
    var body: some View {
        VStack(spacing: RecordingSessionLiveActivityMetrics.sectionSpacing) {
            HStack(spacing: RecordingSessionLiveActivityMetrics.headerSpacing) {
                RecordingSessionLiveActivityVehiclePhotoView(
                    fileName: state.vehiclePhotoFileName,
                    size: RecordingSessionLiveActivityMetrics.photoSize
                )
                RecordingSessionLiveActivityEndedTitleView(state: state)
                    .frame(minWidth: Layout.titleMinWidth, maxWidth: .infinity, alignment: .leading)
                drivingTime
                    .layoutPriority(1)
                    .frame(minWidth: RecordingSessionLiveActivityMetrics.timerMinWidth, alignment: .trailing)
            }
            RecordingSessionLiveActivityEndedMaximumsRow(summary: summary)
            RecordingSessionLiveActivityEndedLoadNoticeView(noticeKey: summary.pollingLoadNoticeKey)
        }
        .padding(.horizontal, RecordingSessionLiveActivityMetrics.endedHorizontalPadding)
        .padding(.vertical, RecordingSessionLiveActivityMetrics.endedVerticalPadding)
    }

    /// 走行時間の見出しと大きな固定値です。
    private var drivingTime: some View {
        VStack(alignment: .trailing, spacing: RecordingSessionLiveActivityMetrics.endedDurationSpacing) {
            Text(LocalizedStringKey(RecordingSessionActivityAttributes.drivingTimeLabelKey))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(Layout.labelMinimumScaleFactor)
            RecordingSessionLiveActivityEndedDurationText(seconds: summary.drivingSeconds)
                .font(.largeTitle.weight(.bold))
                .minimumScaleFactor(RecordingSessionLiveActivityMetrics.endedMinimumScaleFactor)
        }
        .dynamicTypeSize(...Layout.maximumDynamicTypeSize)
    }
}
