#if os(iOS)
import SwiftUI

/// 接続中のホーム上端で、車両名・state 裏付け付き接続ステータス・記録状態を示すバナーです。
struct IOSHomeSessionHeader: View {
    /// 表示するセッション見出しの内容です。
    let content: HomeSessionHeaderContent

    /// 車両アイコン、車両名・接続ステータス行・記録状態を配置します。
    ///
    /// 責務: 1件のセッション見出し内容を `DesignSurfaceStyle.contentCard` の車両＆接続バナーへ描画します。
    var body: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.md) {
            vehicleBadge
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                vehicleName
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("ios-home-vehicle-name")
                connectionStatusRow
                recordingStatus
            }
            Spacer(minLength: 0)
        }
        .padding(IOSHomeMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: IOSHomeMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-home-session-header")
    }

    /// 車両を示すシアン薄背景のアイコンバッジです。
    private var vehicleBadge: some View {
        let shape = DesignRadiusTokens.shape(IOSHomeMetrics.sessionVehicleBadgeCornerRadius)
        return ZStack {
            shape.fill(DesignColorTokens.accentCyan.opacity(0.12))
            Image(systemName: "car.side.fill")
                .font(.title3.weight(.semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
        }
        .frame(width: IOSHomeMetrics.sessionVehicleBadgeSize, height: IOSHomeMetrics.sessionVehicleBadgeSize)
        .accessibilityHidden(true)
    }

    /// 登録名はそのまま、未登録・名称未設定は文言で出す車両名です。
    private var vehicleName: Text {
        switch content.vehicle {
        case let .named(name):
            Text(verbatim: name)
        case .unregistered, .unnamed:
            Text(LocalizedStringKey(content.vehicle.localizationKey ?? ""))
        }
    }

    /// state 裏付けに基づく接続ステータス行です。
    private var connectionStatusRow: some View {
        let status = content.connectionStatus
        return HStack(spacing: DesignSpacingTokens.xs) {
            Circle()
                .fill(status.tone.color)
                .frame(width: IOSHomeMetrics.statusDotSize, height: IOSHomeMetrics.statusDotSize)
                .accessibilityHidden(true)
            statusDescription(status)
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(status.isVerifiedConnected ? DesignColorTokens.textSecondary : status.tone.color)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    /// アダプター名と状態文言を組み合わせたテキストを返します。
    ///
    /// 責務: アダプター名が取得できている場合は状態文言の前に添えて 1 テキストへ統合します。
    /// - Parameter status: 統一接続ステータス。
    /// - Returns: アダプター名と状態文言の `Text`。
    private func statusDescription(_ status: HomeConnectionStatus) -> Text {
        if let adapterName = content.adapterName {
            Text(verbatim: adapterName) + Text(verbatim: " ") + Text(LocalizedStringKey(status.statusKey))
        } else {
            Text(LocalizedStringKey(status.statusKey))
        }
    }

    /// 記録中なら印と経過時間、記録していなければその旨を出します。
    @ViewBuilder
    private var recordingStatus: some View {
        switch content.recording {
        case let .recording(startedAt):
            IOSHomeSessionHeaderRecordingLabel(startedAt: startedAt)
        case .notRecording:
            Label {
                Text(LocalizedStringKey(HomeRecordingStatus.notRecordingKey))
                    .foregroundStyle(DesignColorTokens.textSecondary)
            } icon: {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(DesignColorTokens.warningPeakOrange)
            }
            .font(DesignTypographyTokens.subheadline.weight(.semibold))
            .accessibilityIdentifier("ios-home-recording-status")
        }
    }
}
#endif
