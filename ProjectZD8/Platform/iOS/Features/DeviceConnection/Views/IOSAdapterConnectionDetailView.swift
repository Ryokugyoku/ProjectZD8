#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhoneで検出したBluetooth候補の接続情報を表示します。
struct IOSAdapterConnectionDetailView: View {
    /// 詳細を表示するBluetooth候補です。
    let adapter: DiscoveredAdapter

    /// 候補を設定する対象のアダプタースロットです。
    let slot: AdapterConnectionRole

    /// 候補が別の接続役割へ割り当て済みかどうかです。
    let hasAssignmentConflict: Bool

    /// 設定確定または設定中止をプレゼンテーションモデルへ通知します。
    let send: (IOSSettingsAction) -> Void

    /// 純粋状態型から組み立てた詳細表示内容です。
    private var content: AdapterConnectionDetailContent {
        AdapterConnectionDetailContent(adapter: adapter, slot: slot)
    }

    /// 取得済みの完全な識別情報と設定判断操作を提供します。
    ///
    /// 責務: 1件のBluetooth候補について捏造のない接続情報と設定判断をiPhone向けに描画します。
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                    VStack(spacing: 0) {
                        ForEach(content.rows) { row in
                            detailRow(row, showsDivider: row.id != content.rows.last?.id)
                        }
                    }
                    .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))

                    Text(LocalizedStringKey(content.noticeKey))
                        .font(DesignTypographyTokens.footnote)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if hasAssignmentConflict {
                        Label("settings.adapter.details.assignment_conflict", systemImage: "exclamationmark.triangle.fill")
                            .font(DesignTypographyTokens.footnote.weight(.semibold))
                            .foregroundStyle(DesignColorTokens.warningPeakOrange)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("ios-adapter-assignment-conflict")
                    }

                    actionButtons
                }
                .padding(DesignSpacingTokens.lg)
            }
            .background(DesignColorTokens.backgroundGrouped)
            .navigationTitle(LocalizedStringKey(content.titleKey))
            .navigationBarTitleDisplayMode(.inline)
        }
        .tint(DesignColorTokens.accentCyan)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier("ios-adapter-connection-details")
    }

    /// 確定およびキャンセル操作ボタン群です。
    private var actionButtons: some View {
        VStack(spacing: DesignSpacingTokens.sm) {
            Button("settings.adapter.details.confirm") {
                send(.inspectedAdapterConfirmed)
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .controlSize(.large)
            .frame(maxWidth: .infinity)
            .accessibilityHint(Text(LocalizedStringKey(content.confirmHintKey)))
            .accessibilityIdentifier("ios-adapter-confirm")

            Button("settings.adapter.details.decline") {
                send(.inspectedAdapterDeclined)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("ios-adapter-decline")
        }
    }

    /// 1件の接続情報を省略しない値の行として生成します。
    ///
    /// 責務: 1項目のBluetooth接続情報を選択可能な値とロケール追従ラベルを持つ詳細行として描画します。
    /// - Parameters:
    ///   - row: 表示する詳細行モデル。
    ///   - showsDivider: 行の下端に1pt区切り線を描画するかどうか。
    /// - Returns: 長い識別子を折り返して選択できる詳細行。
    private func detailRow(_ row: AdapterConnectionDetailContent.DetailRow, showsDivider: Bool) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey(row.titleKey))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)

            rowValueText(row.value)
                .font(row.isMonospaced ? DesignTypographyTokens.footnote.monospaced() : DesignTypographyTokens.body)
                .monospacedDigit()
                .foregroundStyle(DesignColorTokens.textPrimary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.vertical, DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, minHeight: Metrics.rowMinHeight, alignment: .leading)
        .overlay(alignment: .bottom) {
            if showsDivider {
                Rectangle()
                    .fill(DesignColorTokens.separatorSubtle)
                    .frame(height: Metrics.separatorHeight)
            }
        }
    }

    /// 詳細行の値をリテラルまたはローカライズキーから `Text` へ変換します。
    ///
    /// 責務: 翻訳不要の識別子と `.environment(\.locale)` 追従の文言キーを適切に描画します。
    /// - Parameter value: 表示する詳細値。
    /// - Returns: 値種別に対応する SwiftUI `Text`。
    private func rowValueText(_ value: AdapterConnectionDetailContent.DetailValue) -> Text {
        switch value {
        case let .literal(text):
            Text(verbatim: text)
        case let .localizedKey(key):
            Text(LocalizedStringKey(key))
        }
    }
}

/// `IOSAdapterConnectionDetailView` 固有のレイアウト基準寸法です。
private enum Metrics {
    /// 詳細行の最小高さ（pt）です。
    static let rowMinHeight: CGFloat = 52
    /// 詳細行間の区切り線の高さ（pt）です。
    static let separatorHeight: CGFloat = 1
}
#endif
