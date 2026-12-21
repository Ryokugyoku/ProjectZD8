#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS サイドバー下部に常駐し、登録車両の表示と切り替えを担うセレクター View です。
struct MacOSSidebarVehicleSelector: View {
    /// 表示フェーズ・選択中車両・メニュー項目を含む純粋状態です。
    let state: MacOSSidebarVehicleSelectorState

    /// メニューから車両が選択されたときに AppShell へ通知するクロージャです。
    let onSelectVehicle: (VehicleID) -> Void

    /// 「ガレージを開く…」または車両未登録時の遷移操作を通知するクロージャです。
    let onOpenGarage: () -> Void

    /// 車両一覧の読込失敗時に再読込を要求するクロージャです。
    let onRetryLoad: () -> Void

    /// 上部区切り線と状態に応じた車両セレクターカードを描画します。
    ///
    /// 責務: 1 行固定省略とツールチップ、5 状態に応じた操作性（Menu / Garage 遷移 / 再読込 / 非活性）を提供します。
    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(DesignColorTokens.separator)
                .frame(height: 1)

            selectorBody
                .padding(DesignSpacingTokens.md)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-sidebar-vehicle-selector")
    }

    /// 現在のフェーズに応じたセレクター本体です。
    @ViewBuilder
    private var selectorBody: some View {
        switch state.phase {
        case .selectable:
            selectableMenu
        case .loading:
            loadingCard
        case .empty:
            emptyButton
        case .unavailable:
            unavailableButton
        case .disabledEmpty:
            disabledEmptyCard
        }
    }

    /// 登録車両の切り替えとガレージ遷移を提供するメニューです。
    @ViewBuilder
    private var selectableMenu: some View {
        if let selected = state.selectedVehicle {
            let labelText = displayText(for: selected.title)
            Menu {
                ForEach(state.menuItems) { item in
                    Button {
                        onSelectVehicle(item.id)
                    } label: {
                        menuItemLabel(for: item)
                    }
                }
                Divider()
                Button(action: onOpenGarage) {
                    Label("sidebar.vehicle_selector.open_garage", systemImage: "car.2")
                }
            } label: {
                selectorCard {
                    Image(systemName: "car.fill")
                        .font(DesignTypographyTokens.callout.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.accentCyan)
                        .fixedSize()

                    labelText
                        .font(DesignTypographyTokens.subheadline.weight(.medium))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if selected.isConnected {
                        Circle()
                            .fill(DesignColorTokens.connectedGreen)
                            .frame(width: 6, height: 6)
                            .fixedSize()
                    }

                    Image(systemName: "chevron.up.chevron.down")
                        .font(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize()
                }
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .help(labelText)
            .accessibilityLabel(Text("sidebar.vehicle_selector.accessibility_label"))
            .accessibilityValue(labelText)
        }
    }

    /// 初回読込中の非活性カードです。
    private var loadingCard: some View {
        selectorCard {
            ProgressView()
                .controlSize(.small)
                .fixedSize()

            Text("sidebar.vehicle_selector.loading")
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .disabled(true)
        .help(Text("sidebar.vehicle_selector.loading"))
    }

    /// 車両 0 台時にガレージへ遷移するボタンです。
    private var emptyButton: some View {
        Button(action: onOpenGarage) {
            selectorCard {
                Image(systemName: "car.badge.plus")
                    .font(DesignTypographyTokens.callout)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize()

                Text("sidebar.vehicle_selector.empty")
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textTertiary)
                    .fixedSize()
            }
        }
        .buttonStyle(.plain)
        .help(Text("sidebar.vehicle_selector.open_garage"))
        .accessibilityLabel(Text("sidebar.vehicle_selector.empty"))
        .accessibilityHint(Text("sidebar.vehicle_selector.open_garage"))
    }

    /// 一覧読込失敗時に再読込を行うボタンです。
    private var unavailableButton: some View {
        Button(action: onRetryLoad) {
            selectorCard {
                Image(systemName: "exclamationmark.triangle")
                    .font(DesignTypographyTokens.callout)
                    .foregroundStyle(DesignColorTokens.warningPeakOrange)
                    .fixedSize()

                Text("sidebar.vehicle_selector.unavailable")
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "arrow.clockwise")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize()
            }
        }
        .buttonStyle(.plain)
        .help(Text("sidebar.vehicle_selector.unavailable"))
        .accessibilityLabel(Text("sidebar.vehicle_selector.unavailable"))
    }

    /// アカウント削除中または状態未確定時の非活性カードです。
    private var disabledEmptyCard: some View {
        selectorCard {
            Image(systemName: "car.side")
                .font(DesignTypographyTokens.callout)
                .foregroundStyle(DesignColorTokens.textTertiary)
                .fixedSize()

            Text("sidebar.vehicle_selector.empty")
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textTertiary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .disabled(true)
        .help(Text("sidebar.vehicle_selector.empty"))
    }

    /// 共通カード枠と余白を適用するコンテナです。
    ///
    /// 責務: `DesignColorTokens.backgroundElevated` と 1pt 区切り線・角丸 8pt の統一デザインを適用します。
    /// - Parameter content: カード内部の水平コンテンツ。
    /// - Returns: カード装飾を適用した View。
    private func selectorCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            content()
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(DesignRadiusTokens.shape(DesignRadiusTokens.standard))
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.standard))
    }

    /// メニュー内の 1 車両分の項目ラベルを構築します。
    ///
    /// 責務: 選択チェックマーク、車両表示名、接続中補足を macOS Menu 互換の `Label`/`Text` で組み立てます。
    /// - Parameter item: メニュー項目データ。
    /// - Returns: メニュー項目ラベル。
    @ViewBuilder
    private func menuItemLabel(for item: MacOSSidebarVehicleSelectorState.MenuItem) -> some View {
        let baseText = displayText(for: item.title)
        let fullText: Text = if item.isConnected {
            Text("\(baseText) (\(Text("sidebar.vehicle_selector.connected_badge")))")
        } else {
            baseText
        }
        if item.isSelected {
            Label {
                fullText
            } icon: {
                Image(systemName: "checkmark")
            }
        } else if item.isConnected {
            Label {
                fullText
            } icon: {
                Image(systemName: "circle.fill")
                    .foregroundStyle(DesignColorTokens.connectedGreen)
            }
        } else {
            fullText
        }
    }

    /// `DisplayTitle` から環境ロケールに追従する `Text` を生成します。
    ///
    /// 責務: 確定文字列とローカライズキー＋年式の双方を適切に描画します。
    /// - Parameter title: 純粋モデルが解決した表示タイトル。
    /// - Returns: 描画用の `Text`。
    private func displayText(for title: MacOSSidebarVehicleSelectorState.DisplayTitle) -> Text {
        switch title {
        case let .verbatim(text):
            return Text(verbatim: text)
        case let .localizedKey(key, yearSuffix):
            if let yearSuffix {
                return Text("\(Text(LocalizedStringKey(key))) \(Text(verbatim: yearSuffix))")
            }
            return Text(LocalizedStringKey(key))
        }
    }
}
#endif
