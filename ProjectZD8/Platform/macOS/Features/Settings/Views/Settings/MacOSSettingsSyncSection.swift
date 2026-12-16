#if os(macOS)
import SwiftUI

/// macOS設定画面の「データと同期」セクション（iCloud自動アップロード・交通規制データ管理）を描画します。
struct MacOSSettingsSyncSection: View {
    /// 文言整形に使う現在のロケールです。
    @Environment(\.locale) private var locale

    /// セッション終了時のiCloud自動アップロードが有効かどうかです。
    let isAutomaticUploadEnabled: Bool

    /// 交通規制データの取得状況まとめです。
    let roadRegulationSummary: RoadRegulationSettingsSummary

    /// 自動アップロード設定の変更を通知するクロージャです。
    let changeAutomaticUpload: (Bool) -> Void

    /// 交通規制データ管理画面を開く操作を通知するクロージャです。
    let manageRoadRegulation: () -> Void

    /// 「データと同期」セクションの同期設定と規制データ管理行を提供します。
    ///
    /// 責務: iCloud自動アップロードの切り替えと交通規制データの取得状況・管理導線を描画します。
    var body: some View {
        Section {
            automaticUploadRow
            roadRegulationRow
        } header: {
            Text("settings.section.sync")
        }
    }

    /// iCloud自動アップロードの切り替え行です。
    private var automaticUploadRow: some View {
        Toggle(
            isOn: Binding(
                get: { isAutomaticUploadEnabled },
                set: { changeAutomaticUpload($0) }
            )
        ) {
            VStack(alignment: .leading, spacing: 2) {
                Text("settings.upload.automatic")
                    .font(DesignTypographyTokens.body)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("settings.upload.description")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        .tint(DesignColorTokens.accentCyan)
        .accessibilityIdentifier("macos-settings-automatic-upload")
    }

    /// 交通規制データの取得状況と管理導線行です。
    private var roadRegulationRow: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.md) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text("road_regulation.settings.title")
                    .font(DesignTypographyTokens.body)
                    .foregroundStyle(DesignColorTokens.textPrimary)

                HStack(spacing: DesignSpacingTokens.sm) {
                    if roadRegulationSummary.isImporting {
                        ProgressView()
                            .controlSize(.small)
                            .accessibilityLabel(Text("road_regulation.status.importing"))
                    }
                    Text(verbatim: RoadRegulationSettingsTextFormatter(locale: locale).summaryText(roadRegulationSummary))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityIdentifier("macos-settings-road-regulation-summary")
            }

            Spacer(minLength: DesignSpacingTokens.sm)

            Button("road_regulation.settings.manage", action: manageRoadRegulation)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("macos-settings-road-regulation-manage")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-settings-road-regulation")
    }
}
#endif
