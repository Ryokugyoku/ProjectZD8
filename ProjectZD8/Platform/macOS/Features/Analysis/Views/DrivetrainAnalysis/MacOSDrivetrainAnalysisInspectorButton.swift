#if os(macOS)
import SwiftUI

/// 駆動・ミッション解析カード右上に配置する計算根拠 `ⓘ` ポップオーバーボタンです。
struct MacOSDrivetrainAnalysisInspectorButton: View {
    /// 計算根拠インスペクターの表示データです。
    let inspector: AnalysisCalculationInspectorPresentation
    /// インスペクター識別子です。
    let id: String
    /// ポップオーバー表示状態です。
    @State private var isPresented = false

    /// 計算根拠ボタンとポップオーバーを描画します。
    ///
    /// 責務: `ⓘ` ボタン押下時に `DesignCalculationInspectorPopover` を開きます。
    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Image(systemName: "info.circle")
                .font(DesignTypographyTokens.callout)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .frame(
                    width: MacOSAnalysisMetrics.inspectorButtonSize,
                    height: MacOSAnalysisMetrics.inspectorButtonSize
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(LocalizedStringKey("analysis.inspector.toggle")))
        .accessibilityLabel(Text(LocalizedStringKey("analysis.inspector.toggle")))
        .accessibilityIdentifier("macos-drivetrain-inspector-\(id)")
        .popover(isPresented: $isPresented, arrowEdge: .trailing) {
            DesignCalculationInspectorPopover(
                item: MacOSAnalysisInspectorAdapter.makeItem(from: inspector, id: id),
                onClose: { isPresented = false }
            )
        }
    }
}
#endif
