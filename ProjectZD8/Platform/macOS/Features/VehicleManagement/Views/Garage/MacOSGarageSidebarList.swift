#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS Garage の左ペイン（270pt）で検索フィールドと登録車両一覧を表示します。
struct MacOSGarageSidebarList: View {
    /// 検索フィルタリング済みの車両一覧です。
    let vehicles: [VehicleProfile]
    /// 登録済みの全車両台数です。
    let totalVehicleCount: Int
    /// 集計済みのサマリー数値です。
    let summaryMetrics: GaragePresentationContent.SummaryMetrics
    /// 車両 ID ごとの接続・ログ集計です。
    let activityByVehicleID: [VehicleID: VehicleActivitySummary]
    /// 現在詳細ペインに表示している車両 ID です。
    let selectedVehicleID: VehicleID?
    /// 検索クエリのバインディングです。
    @Binding var searchQuery: String
    /// 車両選択時の通知コールバックです。
    let onSelect: (VehicleID) -> Void
    /// セッション数単位の解決に追従する環境のロケールです。
    @Environment(\.locale) private var locale
    /// 法定検査期限の当日判定に追従する環境のカレンダーです。
    @Environment(\.calendar) private var calendar

    /// 検索バー、全体サマリー、車両行リストを縦に並べて左ペインを構築します。
    ///
    /// 責務: 複数車両の検索絞り込みと詳細閲覧対象の切り替えを提供します。
    var body: some View {
        VStack(spacing: 0) {
            searchHeader
            hairlineDivider
            listBody
        }
        .frame(width: 270)
        .frame(maxHeight: .infinity)
        .background(DesignColorTokens.backgroundElevated)
    }

    /// 検索フィールドとコンパクト集計を示す上部ヘッダーです。
    private var searchHeader: some View {
        let fieldShape = DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Image(systemName: "magnifyingglass")
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                TextField("garage.search.placeholder", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(DesignTypographyTokens.subheadline)
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(DesignColorTokens.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, DesignSpacingTokens.sm)
            .padding(.vertical, 6)
            .background(DesignColorTokens.backgroundSecondary, in: fieldShape)
            .overlay {
                fieldShape.strokeBorder(DesignColorTokens.separatorSubtle, lineWidth: 1)
            }

            HStack(spacing: DesignSpacingTokens.sm) {
                Text("garage.summary.vehicles")
                Text("\(summaryMetrics.vehicleCount)")
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("•")
                Text("garage.summary.sessions")
                Text("\(summaryMetrics.totalSessionCount)")
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
            }
            .font(DesignTypographyTokens.caption)
            .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .padding(DesignSpacingTokens.md)
    }

    /// 車両行一覧または空状態表示です。
    @ViewBuilder
    private var listBody: some View {
        if vehicles.isEmpty {
            ContentUnavailableView(
                totalVehicleCount == 0 ? "garage.empty.title" : "garage.search.empty",
                systemImage: totalVehicleCount == 0 ? "car.side" : "magnifyingglass"
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(DesignSpacingTokens.md)
        } else {
            ScrollView {
                LazyVStack(spacing: DesignSpacingTokens.xs) {
                    ForEach(vehicles) { vehicle in
                        vehicleRow(vehicle)
                    }
                }
                .padding(DesignSpacingTokens.sm)
            }
        }
    }

    /// 左ペイン内の 1 台分の車両選択行を構築します。
    ///
    /// 責務: 選択状態・接続状態・車両名・副題を 1 行の選択ボタンとして描画します。
    /// - Parameter vehicle: 表示対象の車両プロフィール。
    /// - Returns: 車両選択行ボタンビュー。
    private func vehicleRow(_ vehicle: VehicleProfile) -> some View {
        let isSelected = vehicle.id == selectedVehicleID
        let activity = activityByVehicleID[vehicle.id] ?? VehicleActivitySummary()
        let inspectionPresentation = sidebarInspectionPresentation(for: vehicle)
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        return Button {
            onSelect(vehicle.id)
        } label: {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                HStack(spacing: DesignSpacingTokens.xs) {
                    if activity.isConnected {
                        Circle()
                            .fill(DesignColorTokens.connectedGreen)
                            .frame(width: 8, height: 8)
                    }
                    rowTitle(for: vehicle)
                        .font(DesignTypographyTokens.callout.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: DesignSpacingTokens.xs)
                    if isSelected {
                        Text("garage.detail.selected_badge")
                            .font(DesignTypographyTokens.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, DesignSpacingTokens.sm)
                            .padding(.vertical, 2)
                            .background(
                                DesignColorTokens.accentCyan,
                                in: Capsule(style: DesignRadiusTokens.cornerStyle)
                            )
                    }
                }
                Text(MacOSGarageSidebarPresentation.rowSubtitle(for: vehicle, activity: activity, locale: locale))
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineLimit(1)
                if let inspectionPresentation {
                    MacOSVehicleInspectionBadge(presentation: inspectionPresentation, showsDate: false)
                }
            }
            .padding(.horizontal, DesignSpacingTokens.md)
            .padding(.vertical, DesignSpacingTokens.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? DesignColorTokens.accentCyan.opacity(0.14) : Color.clear,
                in: shape
            )
            .overlay {
                if isSelected {
                    shape.strokeBorder(DesignColorTokens.accentCyan.opacity(0.35), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("macos-garage-vehicle-\(vehicle.id.rawValue.uuidString)")
    }

    /// 60 日以内または期限超過の場合のみ左ペイン一覧に表示する検査期限情報を返します。
    ///
    /// 責務: 一覧行を煩雑にせず、注意・警告・超過の対象車両だけをサイドバーから視認できるようにします。
    private func sidebarInspectionPresentation(
        for vehicle: VehicleProfile
    ) -> GaragePresentationContent.InspectionDeadlinePresentation? {
        guard let presentation = GaragePresentationContent.inspectionDeadlinePresentation(
            for: vehicle,
            calendar: calendar,
            locale: locale
        ) else {
            return nil
        }
        if case .scheduled = presentation.status {
            return nil
        }
        return presentation
    }

    /// 車両表示名を `Text` として解決します。
    ///
    /// 責務: 車両名が空の場合の識別子・ローカライズキーへのフォールバックを適用します。
    /// - Parameter vehicle: 表示対象の車両プロフィール。
    /// - Returns: タイトル `Text`。
    private func rowTitle(for vehicle: VehicleProfile) -> Text {
        switch GaragePresentationContent.displayTitle(for: vehicle) {
        case let .verbatim(text):
            Text(verbatim: text)
        case let .localizedKey(key):
            Text(LocalizedStringKey(key))
        }
    }

    /// 1pt の境界線です。
    private var hairlineDivider: some View {
        Rectangle()
            .fill(DesignColorTokens.separator)
            .frame(height: 1)
    }
}
#endif
