#if os(iOS)
import SwiftUI

/// 自動記録開始方法の選択シート内で、`DeviceConnection` と `Logging` を仲介し走行ルート（GPS）記録カードを描画する AppShell 合成ビューです。
///
/// Feature 間の直接依存を避けるため、`RouteRecordingSettingsSection` と `RouteRecordingSettingsAction` の接続を AppShell 層で引き受けます。
struct IOSAppShellAutomaticRecordingRouteSection: View {
    /// URL を開くシステムの操作です。
    @Environment(\.openURL) private var openURL

    /// 走行ルート記録設定の現在状態です。
    let routeRecordingSection: RouteRecordingSettingsSection

    /// 走行ルート記録設定の操作を送出するクロージャです。
    let sendRouteRecordingAction: (RouteRecordingSettingsAction) -> Void

    /// 走行ルート記録の切り替えトグルと状態通知ボックスを1枚のカードとして描画します。
    ///
    /// 責務: GPS ルート記録のオン／オフ操作と位置情報権限の案内、必要時のシステム設定アプリ遷移を提供します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSAutomaticRecordingChoiceMetrics.routeCardSpacing) {
            routeToggle
            statusNoticeBox
        }
        .padding(IOSAutomaticRecordingChoiceMetrics.routeCardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: IOSAutomaticRecordingChoiceMetrics.routeCardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-automatic-recording-choice-route-section")
    }

    /// 走行ルート記録のオン／オフを切り替えるトグル行です。
    private var routeToggle: some View {
        Toggle(
            isOn: Binding(
                get: { routeRecordingSection.isEnabled },
                set: { sendRouteRecordingAction(.toggled(isEnabled: $0)) }
            )
        ) {
            HStack(alignment: .top, spacing: IOSAutomaticRecordingChoiceMetrics.routeCardSpacing) {
                routeIconBadge

                VStack(alignment: .leading, spacing: IOSAutomaticRecordingChoiceMetrics.routeTextSpacing) {
                    Text(LocalizedStringKey(RouteRecordingSettingsSection.toggleKey))
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(LocalizedStringKey(RouteRecordingSettingsSection.descriptionKey))
                        .font(DesignTypographyTokens.footnote)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(DesignColorTokens.connectedGreen)
        .accessibilityIdentifier("ios-automatic-recording-choice-route-toggle")
    }

    /// 走行ルート記録行のシアン系アイコンバッジです。
    private var routeIconBadge: some View {
        Image(systemName: "location.fill")
            .font(.system(size: IOSAutomaticRecordingChoiceMetrics.routeIconFontSize, weight: .semibold))
            .foregroundStyle(DesignColorTokens.accentCyan)
            .frame(
                width: IOSAutomaticRecordingChoiceMetrics.routeIconSize,
                height: IOSAutomaticRecordingChoiceMetrics.routeIconSize
            )
            .background(
                DesignColorTokens.accentCyan.opacity(IOSAutomaticRecordingChoiceMetrics.routeIconFillOpacity),
                in: DesignRadiusTokens.shape(IOSAutomaticRecordingChoiceMetrics.routeIconCornerRadius)
            )
            .accessibilityHidden(true)
    }

    /// 現在の記録状態・概略位置注意・設定アプリリンクを表示する案内ボックスです。
    private var statusNoticeBox: some View {
        DesignStatusNoticeBox(
            statusKey: routeRecordingSection.status.localizationKey,
            isWarning: routeRecordingSection.isWarning,
            statusAccessibilityIdentifier: "ios-automatic-recording-choice-route-status",
            secondaryWarningKey: secondaryWarningKey,
            actionButtonKey: actionButtonKey,
            onAction: openSystemSettingsAction
        )
    }

    /// 概略の位置のみが許可されている場合に表示する補助警告キーです。
    private var secondaryWarningKey: String? {
        routeRecordingSection.showsReducedAccuracyNotice ? RouteRecordingSettingsSection.reducedAccuracyNoticeKey : nil
    }

    /// システムの設定アプリを開くボタンを表示する場合のラベルキーです。
    private var actionButtonKey: String? {
        routeRecordingSection.showsSystemSettingsLink ? RouteRecordingSettingsSection.openSystemSettingsKey : nil
    }

    /// 設定アプリを開くボタン押下時に実行するアクションです。
    private var openSystemSettingsAction: (@MainActor () -> Void)? {
        if routeRecordingSection.showsSystemSettingsLink {
            return { openSystemSettings() }
        }
        return nil
    }

    /// システムの設定アプリでこのアプリの設定画面を開きます。
    ///
    /// 責務: `UIApplication.openSettingsURLString` から設定 URL を生成し、`openURL` 環境操作を呼び出します。
    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}
#endif
