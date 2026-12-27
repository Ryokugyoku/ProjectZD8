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

    /// アカウント削除進行中などによりサイドバー遷移操作がロックされているかを示します。
    var isNavigationLocked: Bool = false

    /// ポインターが重なっている遷移先を一時的に保持します。
    @State private var hoveredDestination: MacOSSidebarDestination?

    /// ブランド表示、標準サイドバーリスト、車両セレクターを持つサイドバーを提供します。
    ///
    /// 責務: macOS標準のサイドバーリストと下部車両セレクターを描画し、選択操作を反映します。
    var body: some View {
        let guardedSelection = Binding(
            get: { selection },
            set: { newValue in
                guard !isNavigationLocked else { return }
                selection = newValue
            }
        )
        VStack(alignment: .leading, spacing: 0) {
            brandHeader
                .padding(.horizontal, DesignSpacingTokens.lg)
                .padding(.top, DesignSpacingTokens.md)
                .padding(.bottom, DesignSpacingTokens.sm)

            List(selection: guardedSelection) {
                ForEach(MacOSSidebarDestination.allCases) { destination in
                    MacOSSidebarDestinationRow(
                        destination: destination,
                        isSelected: selection == destination,
                        isHovered: !isNavigationLocked && hoveredDestination == destination,
                        interruptedHistoryCount: interruptedHistoryCount,
                        onSelect: {
                            guard !isNavigationLocked else { return }
                            selection = destination
                        }
                    )
                    .tag(destination)
                    .onHover { isInside in
                        hoveredDestination = isInside && !isNavigationLocked ? destination : nil
                    }
                }
            }
            .listStyle(.sidebar)
            .disabled(isNavigationLocked)

            MacOSSidebarVehicleSelector(
                state: vehicleSelectorState,
                onSelectVehicle: onSelectVehicle,
                onOpenGarage: {
                    guard !isNavigationLocked else { return }
                    onOpenGarage()
                },
                onRetryLoad: onRetryVehicleLoad
            )
            .disabled(isNavigationLocked)
        }
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-sidebar")
    }

    /// サイドバー固有のブランド表示寸法定数です。
    private enum Layout {
        /// ブランドマークタイルの表示寸法です。
        static let brandMarkSize: CGFloat = 40
    }

    /// 製品名とアプリアイコンをまとめたブランド表示です。
    private var brandHeader: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            RevTorqueBrandMark(size: Layout.brandMarkSize, showsShadow: false)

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
