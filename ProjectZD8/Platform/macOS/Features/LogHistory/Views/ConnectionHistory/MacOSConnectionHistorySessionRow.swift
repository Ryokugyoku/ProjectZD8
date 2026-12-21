#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 2 ペインの左一覧に並べる 1 件分の終了済みセッション行です。
struct MacOSConnectionHistorySessionRow: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 表示する終了済み接続セッションです。
    let session: ConnectionSession
    /// 右詳細ペインで現在選択中かどうかを示します。
    let isSelected: Bool
    /// 行選択時に呼ばれる操作です。
    let onSelect: () -> Void

    /// 環境ロケールに追従する行表示プレゼンテーションです。
    private var presentation: MacOSConnectionHistorySessionRowPresentation {
        .localized(locale)
    }

    /// 日時レンジ見出し、時間・距離・サンプル数、要確認状態を描画します。
    ///
    /// 責務: 左ペインの 1 セッションを識別性の高い日時見出しと等幅数値・要確認バッジ付きで行表示します。
    var body: some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        Button(action: onSelect) {
            HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
                iconBox
                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    Text(verbatim: presentation.primaryDateTimeRangeText(for: session))
                        .designNumericFont(DesignTypographyTokens.subheadline.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? DesignColorTokens.accentCyan : DesignColorTokens.textPrimary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                    Text(verbatim: presentation.metricsLineText(for: session))
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if let badgeKey = presentation.attentionBadgeKey(for: session) {
                        attentionBadge(key: badgeKey)
                    }
                }
                Spacer(minLength: 0)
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
        .accessibilityIdentifier("macos-history-sidebar-session-\(session.id.rawValue.uuidString)")
    }

    /// 左端のルートアイコン枠です。
    private var iconBox: some View {
        let boxShape = DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        return Image(systemName: session.needsStopReview ? "exclamationmark.triangle.fill" : "point.topleft.down.to.point.bottomright.curvepath")
            .font(DesignTypographyTokens.subheadline.weight(.medium))
            .foregroundStyle(iconForegroundColor)
            .frame(width: MacOSConnectionHistoryMetrics.rowIconSize, height: MacOSConnectionHistoryMetrics.rowIconSize)
            .background(iconBackgroundColor, in: boxShape)
            .padding(.top, 2)
            .accessibilityHidden(true)
    }

    /// 停止要確認セッションだけに示すオレンジ色の注意バッジです。
    ///
    /// 責務: `needsStopReview` が真のセッションにのみ視認性の高い要確認カプセルを描画します。
    private func attentionBadge(key: String) -> some View {
        Label(LocalizedStringKey(key), systemImage: "exclamationmark.triangle.fill")
            .font(DesignTypographyTokens.caption.weight(.semibold))
            .foregroundStyle(DesignColorTokens.warningPeakOrange)
            .padding(.horizontal, DesignSpacingTokens.sm)
            .padding(.vertical, 2)
            .background(DesignColorTokens.warningPeakOrange.opacity(0.14), in: Capsule())
            .lineLimit(1)
    }

    /// アイコンの文字色です。
    private var iconForegroundColor: Color {
        if session.needsStopReview {
            return DesignColorTokens.warningPeakOrange
        }
        return isSelected ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary
    }

    /// アイコン枠の背景色です。
    private var iconBackgroundColor: Color {
        if session.needsStopReview {
            return DesignColorTokens.warningPeakOrange.opacity(0.14)
        }
        return isSelected ? DesignColorTokens.accentCyan.opacity(0.16) : DesignColorTokens.backgroundSecondary
    }
}
#endif
