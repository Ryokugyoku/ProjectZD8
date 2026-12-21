#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS AppShell専用の標準サイドバーナビゲーションを描画します。
struct MacOSSidebarView: View {
    /// 選択中の遷移先をmacOS AppShellと共有します。
    @Binding var selection: MacOSSidebarDestination

    /// 正常終了しなかった接続履歴の件数です。
    let interruptedHistoryCount: Int

    /// サイドバー下部に表示する車両セレクターの純粋状態です。
    let vehicleSelectorState: MacOSSidebarVehicleSelectorState

    /// 車両セレクターで車両を選択したときのコールバックです。
    let onSelectVehicle: (VehicleID) -> Void

    /// 「ガレージを開く…」または車両未登録時の遷移コールバックです。
    let onOpenGarage: () -> Void

    /// 車両一覧の読込失敗時に再読込を要求するコールバックです。
    let onRetryVehicleLoad: () -> Void

    /// ポインターが重なっている遷移先を一時的に保持します。
    @State private var hoveredDestination: MacOSSidebarDestination?

    /// ブランド表示、標準サイドバーリスト、車両セレクターを持つサイドバーを提供します。
    ///
    /// 責務: macOS標準のサイドバーリストと下部車両セレクターを描画し、選択操作を反映します。
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brandHeader
                .padding(.horizontal, DesignSpacingTokens.lg)
                .padding(.top, DesignSpacingTokens.md)
                .padding(.bottom, DesignSpacingTokens.sm)

            List(selection: $selection) {
                ForEach(MacOSSidebarDestination.allCases) { destination in
                    MacOSSidebarDestinationRow(
                        destination: destination,
                        isSelected: selection == destination,
                        isHovered: hoveredDestination == destination,
                        interruptedHistoryCount: interruptedHistoryCount,
                        onSelect: { selection = destination }
                    )
                    .tag(destination)
                    .onHover { isInside in
                        hoveredDestination = isInside ? destination : nil
                    }
                }
            }
            .listStyle(.sidebar)

            MacOSSidebarVehicleSelector(
                state: vehicleSelectorState,
                onSelectVehicle: onSelectVehicle,
                onOpenGarage: onOpenGarage,
                onRetryLoad: onRetryVehicleLoad
            )
        }
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-sidebar")
    }

    /// 製品名とアプリアイコンをまとめたブランド表示です。
    private var brandHeader: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            ZStack {
                DesignRadiusTokens.shape(DesignRadiusTokens.md)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.015, green: 0.075, blue: 0.14),
                                Color(red: 0.025, green: 0.15, blue: 0.23)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                Image(systemName: "gauge.with.dots.needle.50percent")
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.accentCyan)

                Circle()
                    .fill(DesignColorTokens.warningPeakOrange)
                    .frame(width: 5, height: 5)
                    .offset(x: 10, y: -9)
            }
            .frame(width: 40, height: 40)
            .overlay {
                DesignRadiusTokens.shape(DesignRadiusTokens.md)
                    .stroke(DesignColorTokens.accentCyan.opacity(0.32), lineWidth: 1)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("RevTorque Insight")
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text("sidebar.brand.tagline")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }
}
#endif
