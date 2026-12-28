#if os(iOS)
import SwiftUI

/// iOS設定画面の走行ルート記録セクションで、記録の状態・概略の位置の注意・設定アプリへのリンクを描画します。
///
/// 何を出すかの判定は `RouteRecordingSettingsSection` が持ち、この型は `DesignStatusNoticeBox` による描画と設定アプリを開く操作だけを行います。
struct IOSSettingsRouteRecordingStatusNotice: View {
    /// URLを開くシステムの操作です。
    @Environment(\.openURL) private var openURL

    /// 保存済みの設定と記録の状態です。
    let section: RouteRecordingSettingsSection

    /// 状態の文言と、必要な時だけ注意とリンクを並べた案内を提供します。
    ///
    /// 責務: 状態を常に示し、警告ならアイコンだけを警告オレンジで強調し、注意とリンクは区画の判定どおりに出します。
    var body: some View {
        DesignStatusNoticeBox(
            statusKey: section.status.localizationKey,
            isWarning: section.isWarning,
            statusAccessibilityIdentifier: "ios-settings-route-recording-status",
            secondaryWarningKey: secondaryWarningKey,
            actionButtonKey: actionButtonKey,
            onAction: openSystemSettingsAction
        )
    }

    /// 概略の位置のみが許可されている場合に表示する補助警告キーです。
    private var secondaryWarningKey: String? {
        section.showsReducedAccuracyNotice ? RouteRecordingSettingsSection.reducedAccuracyNoticeKey : nil
    }

    /// システムの設定アプリを開くボタンを表示する場合のラベルキーです。
    private var actionButtonKey: String? {
        section.showsSystemSettingsLink ? RouteRecordingSettingsSection.openSystemSettingsKey : nil
    }

    /// 設定アプリを開くボタン押下時に実行するアクションです。
    private var openSystemSettingsAction: (@MainActor () -> Void)? {
        if section.showsSystemSettingsLink {
            return { openSystemSettings() }
        }
        return nil
    }

    /// システムの設定アプリでこのアプリの設定を開きます。
    ///
    /// 責務: 設定アプリのURLを作り、システムのURLを開く操作へ渡します。
    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}
#endif
