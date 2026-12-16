#if os(macOS)
import SwiftUI

/// macOS AppShell専用の標準サイドバーナビゲーションを描画します。
struct MacOSSidebarView: View {
    /// 選択中の遷移先をmacOS AppShellと共有します。
    @Binding var selection: MacOSSidebarDestination

    /// 正常終了しなかった接続履歴の件数です。
    let interruptedHistoryCount: Int

    /// ポインターが重なっている遷移先を一時的に保持します。
    @State private var hoveredDestination: MacOSSidebarDestination?

    /// ブランド表示、標準サイドバーリスト、フッターを持つサイドバーを提供します。
    ///
    /// 責務: macOS標準のサイドバーリストを描画し、選択操作をバインディングへ反映します。
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brandHeader
                .padding(.horizontal, DesignSpacingTokens.lg)
                .padding(.top, DesignSpacingTokens.md)
                .padding(.bottom, DesignSpacingTokens.sm)

            List(selection: $selection) {
                Section {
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
                } header: {
                    Text("sidebar.section.navigation")
                        .font(DesignTypographyTokens.caption.weight(.bold))
                        .tracking(1.4)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
            .listStyle(.sidebar)

            footer
                .padding(.horizontal, DesignSpacingTokens.md)
                .padding(.vertical, DesignSpacingTokens.md)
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

                Text("sidebar.brand.tagline")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .tracking(0.8)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
    }

    /// サイドバー下端にアプリの表示コンテキストを示すフッターカードです。
    private var footer: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: "sparkles")
                .font(DesignTypographyTokens.callout.weight(.semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
                .frame(width: 28, height: 28)
                .background(DesignColorTokens.accentCyan.opacity(0.12), in: Circle())

            Text("sidebar.footer.caption")
                .font(DesignTypographyTokens.footnote.weight(.medium))
                .foregroundStyle(DesignColorTokens.textSecondary)

            Spacer(minLength: 0)
        }
        .padding(DesignSpacingTokens.sm)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
    }
}
#endif
