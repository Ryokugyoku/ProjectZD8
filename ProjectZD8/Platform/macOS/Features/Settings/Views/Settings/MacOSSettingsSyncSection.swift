#if os(macOS)
import SwiftUI

/// macOS設定画面の「データと同期」セクション（iCloud自動アップロード・交通規制データ管理）を描画します。
struct MacOSSettingsSyncSection: View {
    /// 文言整形に使う現在のロケールです。
    @Environment(\.locale) private var locale

    /// セッション終了時のiCloud自動アップロードが有効かどうかです。
    let isAutomaticUploadEnabled: Bool

    /// 走行終了後の気象データ自動取得が有効かどうかです。
    let isAutomaticWeatherFetchEnabled: Bool

    /// 未校正（実験的／検証用）PIDを参考表示するかどうかです。
    let showsExperimentalPIDs: Bool

    /// 交通規制データの取得状況まとめです。
    let roadRegulationSummary: RoadRegulationSettingsSummary

    /// 自動アップロード設定の変更を通知するクロージャです。
    let changeAutomaticUpload: (Bool) -> Void

    /// 気象データ自動取得設定の変更を通知するクロージャです。
    let changeAutomaticWeatherFetch: (Bool) -> Void

    /// 未校正（実験的／検証用）PIDの表示設定変更を通知するクロージャです。
    let changeShowsExperimentalPIDs: (Bool) -> Void

    /// 交通規制データ管理画面を開く操作を通知するクロージャです。
    let manageRoadRegulation: () -> Void

    /// 「データと同期」セクションの同期設定・気象取得設定・実験的PID表示設定・規制データ管理行を提供します。
    ///
    /// 責務: iCloud自動アップロード・走行後気象自動取得・実験的PID表示の切り替え・交通規制データの取得状況と管理導線・Apple Weather 出典を描画します。
    var body: some View {
        Section {
            automaticUploadRow
            automaticWeatherFetchRow
            experimentalPIDsRow
            roadRegulationRow
        } header: {
            Text("settings.section.sync")
        } footer: {
            weatherAttributionFooter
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

    /// 走行終了後の気象データ自動取得（WeatherKit）の切り替え行です。
    private var automaticWeatherFetchRow: some View {
        Toggle(
            isOn: Binding(
                get: { isAutomaticWeatherFetchEnabled },
                set: { changeAutomaticWeatherFetch($0) }
            )
        ) {
            VStack(alignment: .leading, spacing: 2) {
                Text("settings.weather.automatic")
                    .font(DesignTypographyTokens.body)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("settings.weather.description")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        .tint(DesignColorTokens.accentCyan)
        .accessibilityIdentifier("macos-settings-automatic-weather-fetch")
    }

    /// 未校正（実験的／検証用）PIDの表示切り替え行です。
    private var experimentalPIDsRow: some View {
        Toggle(
            isOn: Binding(
                get: { showsExperimentalPIDs },
                set: { changeShowsExperimentalPIDs($0) }
            )
        ) {
            VStack(alignment: .leading, spacing: 2) {
                Text("settings.experimental_pids.title")
                    .font(DesignTypographyTokens.body)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("settings.experimental_pids.description")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        .tint(DesignColorTokens.accentCyan)
        .accessibilityIdentifier("macos-settings-experimental-pids")
    }

    /// Apple Weather 法的帰属表示ページの URL です。
    private static let weatherAttributionURL = URL(string: "https://weatherkit.apple.com/legal-attribution.html")

    /// Apple Weather 出典と法的帰属ページへの常時表示フッターです。
    private var weatherAttributionFooter: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text(verbatim: " Weather")
                .font(DesignTypographyTokens.footnote.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            Spacer(minLength: 0)
            if let legalURL = Self.weatherAttributionURL {
                Link(destination: legalURL) {
                    Text("settings.weather.attribution.legal")
                }
                .font(DesignTypographyTokens.footnote)
                .tint(DesignColorTokens.accentCyan)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-settings-weather-attribution")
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
