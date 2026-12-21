#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS のセッション解析画面上部に配置する統合ヘッダーバーです。
///
/// 戻るボタン、対象車両名、4 セグメントの表示モードピッカー、および右 Inspector トグルボタンで構成します。
struct MacOSSessionLogAnalysisToolbar: View {
    /// 解析対象の接続セッションです。
    let session: ConnectionSession
    /// 現在選択中の解析表示モードです。
    @Binding var mode: SessionLogAnalysisMode
    /// 右 Inspector ペインが開いているかどうかです。
    @Binding var isInspectorPresented: Bool
    /// 戻るボタン押下時の遷移操作です。
    let onBack: () -> Void
    /// 環境のアニメーション削減設定です。
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// 統合ヘッダーバーを描画します。
    ///
    /// 責務: Control Layer として戻る操作・車両タイトル・モード切替・Inspector 開閉を 1 行に配置します。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            backAndTitle
            Spacer(minLength: DesignSpacingTokens.sm)
            modePicker
            Spacer(minLength: DesignSpacingTokens.sm)
            inspectorToggleButton
        }
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.vertical, DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundElevated)
    }

    /// 戻るボタンと対象車両・開始日時の見出し列です。
    private var backAndTitle: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(DesignTypographyTokens.callout.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .frame(
                        width: MacOSRouteAnalysisMetrics.toolbarButtonSize,
                        height: MacOSRouteAnalysisMetrics.toolbarButtonSize
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .designSurface(.controlGlass(cornerRadius: DesignRadiusTokens.button))
            .accessibilityLabel(Text("analysis.back.session"))
            .accessibilityIdentifier("macos-analysis-session-back")
            .help("analysis.back.session")

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: vehicleTitle)
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .lineLimit(1)
                Text(session.startedAt, format: .dateTime.year().month().day().hour().minute().locale(locale))
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
    }

    /// 4 つの解析表示モードを切り替えるセグメントピッカーです。
    private var modePicker: some View {
        Picker("analysis.mode.title", selection: $mode) {
            ForEach(SessionLogAnalysisMode.allCases) { item in
                Text(LocalizedStringKey(item.titleKey)).tag(item)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(maxWidth: 360)
        .accessibilityLabel(Text("analysis.mode.title"))
        .accessibilityIdentifier("macos-analysis-mode")
    }

    /// 右 Inspector ペインの表示・非表示を切り替えるボタンです。
    private var inspectorToggleButton: some View {
        Button(action: toggleInspector) {
            Image(systemName: "sidebar.right")
                .font(DesignTypographyTokens.callout.weight(.semibold))
                .foregroundStyle(isInspectorPresented ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary)
                .frame(
                    width: MacOSRouteAnalysisMetrics.toolbarButtonSize,
                    height: MacOSRouteAnalysisMetrics.toolbarButtonSize
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .designSurface(
            .controlGlass(
                cornerRadius: DesignRadiusTokens.button,
                tint: isInspectorPresented ? DesignColorTokens.accentCyan : nil
            )
        )
        .accessibilityLabel(Text("analysis.inspector.toggle"))
        .accessibilityAddTraits(isInspectorPresented ? .isSelected : [])
        .accessibilityIdentifier("macos-analysis-inspector-toggle")
        .help("analysis.inspector.toggle")
    }

    /// 表示対象の車両名（未登録時は保留表示）を現在ロケールで返します。
    private var vehicleTitle: String {
        if let name = session.vehicle?.name, !name.isEmpty {
            return name
        }
        return String(localized: "history.vehicle.pending", locale: locale)
    }

    /// アニメーション削減設定を考慮して右 Inspector の開閉状態を切り替えます。
    ///
    /// 責務: `reduceMotion` 時は即時切替、通常時は短い標準アニメーションで `isInspectorPresented` を反転します。
    private func toggleInspector() {
        if reduceMotion {
            isInspectorPresented.toggle()
        } else {
            withAnimation(.easeInOut(duration: 0.18)) {
                isInspectorPresented.toggle()
            }
        }
    }
}
#endif
