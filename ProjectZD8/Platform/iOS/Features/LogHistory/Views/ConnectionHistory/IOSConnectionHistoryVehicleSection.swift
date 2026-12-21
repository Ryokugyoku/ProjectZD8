#if os(iOS)
import SwiftUI
import ZD8Domain

/// 1台の車両ごとに終了済みセッション行と絞り込み一覧への導線をまとめたセクションです。
struct IOSConnectionHistoryVehicleSection: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 表示する車両別履歴グループです。
    let group: ConnectionHistoryVehicleGroup
    /// 検索クエリが入力中かどうかを示します。
    let isSearching: Bool
    /// 登録車両のコンディション・性能総括画面を開くコールバックです。
    let onOpenVehicleCondition: (VehicleID) -> Void

    /// 車両名とグループ識別子を整形します。
    private var textFormatter: ConnectionHistorySessionTextFormatter {
        ConnectionHistorySessionTextFormatter(locale: locale)
    }

    /// 非検索時は直近3件、検索時は一致全件をセッション行として表示し、末尾に絞り込み一覧導線を置きます。
    ///
    /// 責務: 車両別 `.insetGrouped` セクションを描画し、詳細および車両別絞り込み画面へ `IOSConnectionHistoryRoute` で遷移させます。
    var body: some View {
        Section {
            ForEach(displayedSessions) { session in
                NavigationLink(value: IOSConnectionHistoryRoute.sessionDetail(session.id)) {
                    IOSConnectionHistorySessionRow(session: session)
                }
                .accessibilityIdentifier("ios-history-session-\(session.id.rawValue.uuidString)")
            }
            NavigationLink(value: IOSConnectionHistoryRoute.vehicleSessions(group.id)) {
                allSessionsRow
            }
            .accessibilityIdentifier("ios-history-vehicle-\(textFormatter.groupIdentifier(group.id))")
        } header: {
            sectionHeader
        }
    }

    /// セクション内で直接表示するセッション配列です。
    private var displayedSessions: [ConnectionSession] {
        isSearching ? group.sessions : Array(group.sessions.prefix(3))
    }

    /// 車両名・識別子・中断件数バッジを並べたセクション見出しです。
    private var sectionHeader: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(textFormatter.vehicleGroupName(group.vehicle))
                    .font(DesignTypographyTokens.footnote.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                if let identifier = textFormatter.vehicleIdentifier(group.vehicle) {
                    Text(identifier)
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textTertiary)
                }
            }
            Spacer(minLength: 0)
            if group.interruptedCount > 0 {
                IOSConnectionHistoryWarningBadge(count: group.interruptedCount)
            }
            if case let .registered(vehicleID) = group.id {
                Button {
                    onOpenVehicleCondition(vehicleID)
                } label: {
                    Label("analysis.condition.entry.button", systemImage: "chart.xyaxis.line")
                        .font(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.accentCyan)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityIdentifier("ios-history-vehicle-condition-\(vehicleID.rawValue.uuidString)")
            }
        }
        .textCase(nil)
    }

    /// 車両別絞り込み一覧へ進む行の表示です。
    private var allSessionsRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Label("history.vehicle.all_sessions", systemImage: "line.3.horizontal.decrease.circle")
                .font(DesignTypographyTokens.subheadline.weight(.medium))
                .foregroundStyle(DesignColorTokens.accentCyan)
            Spacer(minLength: 0)
            Text(group.sessionCount, format: .number)
                .designNumericFont(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }
}
#endif
