#if os(macOS)
import SwiftUI

/// macOS のセッション詳細で、車両単位の学習データ抽出の準備状態を表示します。
struct MacOSConnectionSessionDetailTrainingCard: View {
    /// 車両別の学習抽出へ使用できるかを示します。
    let isTrainingReady: Bool
    /// セッションの車両が確定しているかを示します。
    let hasVehicle: Bool

    /// アイコン、説明、抽出の単位を横に並べて描画します。
    ///
    /// 責務: 学習準備の可否に応じた色と本文で、学習準備のカードを描画します。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.lg) {
            ZStack {
                DesignRadiusTokens.shape(DesignRadiusTokens.md)
                    .fill(readinessColor.opacity(0.14))
                Image(systemName: "brain.head.profile.fill")
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(readinessColor)
            }
            .frame(
                width: MacOSConnectionHistoryMetrics.trainingIconSize,
                height: MacOSConnectionHistoryMetrics.trainingIconSize
            )
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text("history.training.title")
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(isTrainingReady ? "history.training.ready.body" : "history.training.pending.body")
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: DesignSpacingTokens.md)

            scopeColumn
        }
        .padding(DesignSpacingTokens.lg)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 学習抽出の単位を示す右端の列です。
    private var scopeColumn: some View {
        VStack(alignment: .trailing, spacing: DesignSpacingTokens.xs) {
            Text("history.training.scope")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textTertiary)
            Text(hasVehicle ? "VEHICLE / SESSION / SEQUENCE" : "—")
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }

    /// 学習準備の可否に対応するアクセント色です。準備済みはシアン、未準備はオレンジです。
    private var readinessColor: Color {
        isTrainingReady ? DesignColorTokens.accentCyan : DesignColorTokens.warningPeakOrange
    }
}
#endif
