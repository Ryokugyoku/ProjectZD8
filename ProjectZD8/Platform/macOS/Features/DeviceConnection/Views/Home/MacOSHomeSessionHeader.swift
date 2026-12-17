#if os(macOS)
import SwiftUI

/// 接続中の macOS ホーム上端で、車両名、記録状態と経過時間、接続ステータスを示す見出しです。
///
/// 切断アクション（`macos-home-disconnect`）は統合ツールバー側 1 箇所へ集約し、本見出しは表示に専念します。
struct MacOSHomeSessionHeader: View {
    /// 車両アイコン枠の寸法（pt）です。
    private static let iconFrameSize: CGFloat = 48

    /// 表示するセッション見出しの内容です。
    let content: HomeSessionHeaderContent

    /// 車両名・記録状態を左に、統一接続ステータスチップを右に並べます。狭い時は縦に並べます。
    ///
    /// 責務: 1件のセッション見出し内容をシステム背景カードへ描画します。
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: DesignSpacingTokens.lg) {
                identity
                Spacer(minLength: DesignSpacingTokens.md)
                MacOSHomeConnectionStatusChip(status: content.connectionStatus)
            }
            VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                identity
                MacOSHomeConnectionStatusChip(status: content.connectionStatus)
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-home-session-header")
    }

    /// 車の記号、車両名、記録状態です。
    private var identity: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.lg) {
            Image(systemName: "car.side.fill")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.accentCyan)
                .frame(width: Self.iconFrameSize, height: Self.iconFrameSize)
                .background(
                    DesignColorTokens.accentCyan.opacity(0.12),
                    in: DesignRadiusTokens.shape(DesignRadiusTokens.md)
                )
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                vehicleName
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("macos-home-vehicle-name")
                recordingStatus
            }
        }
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

    /// 記録中なら印と経過時間、記録していなければその旨を出します。
    @ViewBuilder
    private var recordingStatus: some View {
        switch content.recording {
        case let .recording(startedAt):
            MacOSHomeSessionHeaderRecordingLabel(startedAt: startedAt)
        case .notRecording:
            Label {
                Text(LocalizedStringKey(HomeRecordingStatus.notRecordingKey))
                    .foregroundStyle(DesignColorTokens.textSecondary)
            } icon: {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(DesignColorTokens.warningPeakOrange)
            }
            .font(DesignTypographyTokens.footnote.weight(.semibold))
            .accessibilityIdentifier("macos-home-recording-status")
        }
    }
}
#endif
