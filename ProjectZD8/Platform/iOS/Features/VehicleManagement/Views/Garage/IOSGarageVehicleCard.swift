#if os(iOS)
import SwiftUI
import ZD8Domain

/// 右上集約メニュー仕様に準拠した iOS 用の車両カードです。写真・識別・ログ実績および右上の操作メニューを配置します。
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

    /// 車両概要および右上の集約操作メニューを 1 枚の `contentCard` へ描画します。
    ///
    /// 責務: 1 台の車両情報・実績および解析・PID 設定・編集・削除メニューを Apple HIG 準拠カードとして提示します。
    var body: some View {
        headerSection
            .padding(DesignSpacingTokens.lg)
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
            .accessibilityIdentifier(IOSGarageVehicleCardPresentation.cardAccessibilityIdentifier(for: vehicle.id))
    }

    /// 写真サムネイル、車両名称、接続中バッジ、右上操作メニュー、スペック、実績、法定検査期限をまとめたカード本体領域です。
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
                topHeaderRow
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
        .accessibilityIdentifier(IOSGarageVehicleCardPresentation.modelCodeAccessibilityIdentifier(for: vehicle.id))
    }

    /// 車両名・バッジ群と右上操作メニューを横並びで配置する先頭行です。
    private var topHeaderRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            titleAndBadgesSection
                .frame(maxWidth: .infinity, alignment: .leading)
            actionsMenu
        }
    }

    /// 車両名、接続状態バッジ、車種専用型式バッジをメニュー領域と干渉せず配置する見出し領域です。
    private var titleAndBadgesSection: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            titleText
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if activity.isConnected || specialModelCode != nil {
                titleBadges
            }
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

    /// 右上に常時配置する車両操作のネイティブメニューです。
    private var actionsMenu: some View {
        Menu {
            ForEach(IOSGarageVehicleCardPresentation.menuSections(for: vehicle.id)) { section in
                Section {
                    ForEach(section.items) { item in
                        Button(role: item.isDestructive ? .destructive : nil) {
                            handleMenuAction(item.id)
                        } label: {
                            Label(LocalizedStringKey(item.titleKey), systemImage: item.systemImage)
                        }
                        .accessibilityIdentifier(item.accessibilityIdentifier)
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.accentCyan)
                .frame(
                    minWidth: IOSGarageMetrics.actionMenuMinTapSize,
                    minHeight: IOSGarageMetrics.actionMenuMinTapSize
                )
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(LocalizedStringKey(IOSGarageVehicleCardPresentation.menuAccessibilityLabelKey)))
        .accessibilityIdentifier(IOSGarageVehicleCardPresentation.menuAccessibilityIdentifier(for: vehicle.id))
    }

    /// 車両操作メニューで選択された種別に応じて対応アクションを実行します。
    ///
    /// 責務: メニュー種別を解析ハブ遷移・PID 収集設定・編集・削除の各ハンドラへ振り分けます。
    /// - Parameter kind: 選択された操作種別。
    private func handleMenuAction(_ kind: IOSGarageVehicleCardPresentation.ActionKind) {
        switch kind {
        case .openAnalysisHub:
            onOpenAnalysisHub(vehicle)
        case .pidSettings:
            send(.pidSettingsRequested(vehicle.id))
        case .edit:
            send(.editRequested(vehicle.id))
        case .delete:
            onDelete(vehicle)
        }
    }
}
#endif
