#if os(iOS)
import SwiftUI
import ZD8Domain

/// Stitch モックに準拠した iOS 用の車両カードです。上段に写真・識別・ログ実績、下段に標準リスト操作行を配置します。
struct IOSGarageVehicleCard: View {
    /// 表示対象の登録車両です。
    let vehicle: VehicleProfile
    /// 車両の接続・ログ集計です。
    let activity: VehicleActivitySummary
    /// 車種専用 PID の登録済み型式コードです。
    let specialModelCode: String?
    /// 車両管理操作の通知先です。
    let send: (VehicleManagementAction) -> Void
    /// 削除確認の要求コールバックです。
    let onDelete: (VehicleProfile) -> Void
    /// 指定車両の全体解析ハブを開くコールバックです。
    let onOpenAnalysisHub: (VehicleProfile) -> Void
    /// 表示書式・時間表記に追従する環境のロケールです。
    @Environment(\.locale) private var locale
    /// 法定検査期限の当日判定に追従する環境のカレンダーです。
    @Environment(\.calendar) private var calendar

    /// 上段の車両概要と 1pt 区切り線以下の標準操作リストを 1 枚の `contentCard` へ描画します。
    ///
    /// 責務: 1 台の車両情報・実績・PID 設定・編集・削除操作を Apple HIG 準拠カードとして提示します。
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection
                .padding(DesignSpacingTokens.lg)
            hairlineDivider
            actionRowsSection
        }
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        .accessibilityIdentifier("ios-garage-vehicle-\(vehicle.id.rawValue.uuidString)")
    }

    /// 写真サムネイル、車両名称、接続中バッジ、スペック、実績、法定検査期限をまとめた上段領域です。
    private var headerSection: some View {
        let modelCode = GaragePresentationContent.displayModelCode(for: vehicle)
        let inspectionPresentation = GaragePresentationContent.inspectionDeadlinePresentation(
            for: vehicle,
            calendar: calendar,
            locale: locale
        )
        return HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
            IOSGarageVehicleThumbnail(photoData: vehicle.photoData)
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                titleRow
                if let subtitle = GaragePresentationContent.subtitleText(for: vehicle) {
                    Text(subtitle)
                        .font(DesignTypographyTokens.footnote)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let modelCode {
                    modelCodeBadge(modelCode)
                }
                identifierRow
                activityRow
                extraActivityRow
                if let inspectionPresentation {
                    IOSVehicleInspectionBadge(presentation: inspectionPresentation)
                        .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// 車両型式コードを等幅テキストで控えめに表示するバッジです。
    private func modelCodeBadge(_ modelCode: String) -> some View {
        DesignFlowLayout(horizontalSpacing: DesignSpacingTokens.xs, verticalSpacing: 2) {
            Text("garage.field.model_code")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: modelCode)
                .designNumericFont(DesignTypographyTokens.caption.monospaced().weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, DesignSpacingTokens.sm)
        .padding(.vertical, 2)
        .background(DesignColorTokens.backgroundSecondary, in: Capsule(style: DesignRadiusTokens.cornerStyle))
        .accessibilityIdentifier("ios-garage-model-code-\(vehicle.id.rawValue.uuidString)")
    }

    /// 車両名、接続状態バッジ、車種専用型式バッジを配置する見出し行です。
    @ViewBuilder
    private var titleRow: some View {
        if activity.isConnected || specialModelCode != nil {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: DesignSpacingTokens.sm) {
                    titleText
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    titleBadges
                }
                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    titleText
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    titleBadges
                }
            }
        } else {
            titleText
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// 見出し行に添える接続中バッジと車種専用型式バッジ群です。
    private var titleBadges: some View {
        DesignFlowLayout(horizontalSpacing: DesignSpacingTokens.sm, verticalSpacing: DesignSpacingTokens.xs) {
            if activity.isConnected {
                connectedBadge
            }
            if let specialModelCode {
                VehicleModelBadge(modelCode: specialModelCode, size: 28)
            }
        }
    }

    /// 車両表示名の解決結果を `Text` へ変換します。
    private var titleText: Text {
        switch GaragePresentationContent.displayTitle(for: vehicle) {
        case let .verbatim(text):
            Text(verbatim: text)
        case let .localizedKey(key):
            Text(LocalizedStringKey(key))
        }
    }

    /// 接続中車両のみに表示するシステムグリーンの状態バッジです。
    private var connectedBadge: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Circle()
                .fill(.white)
                .frame(width: 6, height: 6)
            Text("garage.connection.active")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, DesignSpacingTokens.sm)
        .padding(.vertical, DesignSpacingTokens.xs)
        .background(DesignColorTokens.connectedGreen, in: Capsule(style: DesignRadiusTokens.cornerStyle))
    }

    /// VIN等の識別子を単独行で折り返し可能に表示する行です。
    private var identifierRow: some View {
        Text(GaragePresentationContent.displayIdentifierText(for: vehicle))
            .designNumericFont(DesignTypographyTokens.caption.monospaced())
            .foregroundStyle(DesignColorTokens.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// ログ件数・累積時間のメタ情報行です。
    private var activityRow: some View {
        DesignFlowLayout(horizontalSpacing: DesignSpacingTokens.md, verticalSpacing: DesignSpacingTokens.xs) {
            Text("garage.activity.session_count_unit \(activity.sessionCount)")
                .designNumericFont(DesignTypographyTokens.caption.weight(.medium))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if activity.totalRecordedDuration > 0 {
                Text(GaragePresentationContent.durationText(activity.totalRecordedDuration, locale: locale))
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// オドメータまたは最終ログ日時の補足実績行です。
    @ViewBuilder
    private var extraActivityRow: some View {
        if activity.latestOdometerKilometers != nil || activity.lastLoggedAt != nil {
            DesignFlowLayout(horizontalSpacing: DesignSpacingTokens.md, verticalSpacing: DesignSpacingTokens.xs) {
                if let odometer = activity.latestOdometerKilometers {
                    HStack(spacing: DesignSpacingTokens.xs) {
                        Image(systemName: "gauge.with.dots.needle.67percent")
                            .foregroundStyle(DesignColorTokens.accentCyan)
                        Text(odometer, format: .number.precision(.fractionLength(0...1)).locale(locale))
                            .designNumericFont(DesignTypographyTokens.caption.weight(.medium))
                            .fixedSize(horizontal: false, vertical: true)
                        Text("km")
                            .font(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                    }
                }
                if let lastLoggedAt = activity.lastLoggedAt {
                    HStack(spacing: DesignSpacingTokens.xs) {
                        Image(systemName: "clock")
                            .foregroundStyle(DesignColorTokens.textSecondary)
                        Text(lastLoggedAt, format: .dateTime.month().day().hour().minute().locale(locale))
                            .designNumericFont(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .font(DesignTypographyTokens.caption)
            .padding(.top, 2)
        }
    }

    /// 1pt の標準リスト区切り線です。
    private var hairlineDivider: some View {
        Rectangle()
            .fill(DesignColorTokens.separator)
            .frame(height: 1)
    }

    /// カード下段の標準リスト操作行（コンディション総括・PID 設定・車両編集・削除）です。
    private var actionRowsSection: some View {
        VStack(spacing: 0) {
            listActionRow(
                titleKey: "analysis.hub.entry.button",
                systemImage: "chart.xyaxis.line",
                tint: DesignColorTokens.textPrimary,
                showsChevron: true
            ) {
                onOpenAnalysisHub(vehicle)
            }
            .accessibilityIdentifier("ios-garage-analysis-hub-\(vehicle.id.rawValue.uuidString)")
            hairlineDivider.padding(.leading, DesignSpacingTokens.lg)
            listActionRow(
                titleKey: "garage.pid_settings.open",
                systemImage: "waveform.path.ecg",
                tint: DesignColorTokens.textPrimary,
                showsChevron: true
            ) {
                send(.pidSettingsRequested(vehicle.id))
            }
            hairlineDivider.padding(.leading, DesignSpacingTokens.lg)
            listActionRow(
                titleKey: "garage.edit",
                systemImage: "slider.horizontal.3",
                tint: DesignColorTokens.textPrimary,
                showsChevron: true
            ) {
                send(.editRequested(vehicle.id))
            }
            hairlineDivider.padding(.leading, DesignSpacingTokens.lg)
            listActionRow(
                titleKey: "garage.delete.action",
                systemImage: "trash",
                tint: DesignColorTokens.destructiveRed,
                showsChevron: false
            ) {
                onDelete(vehicle)
            }
            .accessibilityIdentifier("ios-garage-delete-\(vehicle.id.rawValue.uuidString)")
        }
    }

    /// カード下段の 1 行分の操作ボタンを構築します。
    ///
    /// 責務: 標準リスト行の余白・タップ領域・右端シェブロンを統一します。
    /// - Parameters:
    ///   - titleKey: 操作名称のローカライズキー。
    ///   - systemImage: 先頭アイコンの SF Symbol 名。
    ///   - tint: 文字とアイコンの色。
    ///   - showsChevron: 右端のシェブロン表示有無。
    ///   - action: タップ時に実行するクロージャ。
    /// - Returns: リスト行ボタンビュー。
    private func listActionRow(
        titleKey: LocalizedStringKey,
        systemImage: String,
        tint: Color,
        showsChevron: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: DesignSpacingTokens.md) {
                Image(systemName: systemImage)
                    .font(DesignTypographyTokens.body)
                    .foregroundStyle(tint == DesignColorTokens.destructiveRed ? tint : DesignColorTokens.accentCyan)
                    .frame(width: 22)
                Text(titleKey)
                    .font(DesignTypographyTokens.body)
                    .foregroundStyle(tint)
                Spacer(minLength: 0)
                if showsChevron {
                    Image(systemName: "chevron.right")
                        .font(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textTertiary)
                }
            }
            .padding(.horizontal, DesignSpacingTokens.lg)
            .padding(.vertical, DesignSpacingTokens.md)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
#endif
