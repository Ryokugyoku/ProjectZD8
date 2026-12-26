#if os(iOS)
import SwiftUI

/// iPhone の単一セッション解析本文下部に表示する「実験的 PID（検証用）」セクションです。
///
/// `showsExperimentalPIDs == true` かつ `.experimental` サンプルが存在する場合のみ描画し、
/// 統計・注目イベント・AI サマリー・ハブ集計から除外されている旨を明記します。
struct IOSSessionLogAnalysisExperimentalSection: View {
    /// 表示対象の実験的 PID エントリ一覧です。
    let presentation: SessionExperimentalPIDSectionPresentation
    /// 生 Hex と受信ヘッダーを数式ラボへ引き継ぐ任意コールバックです。
    let onTryFormula: ((SessionExperimentalPIDSectionPresentation.Entry) -> Void)?

    /// 実験的 PID セクションを初期化します。
    ///
    /// 責務: 表示モデルと任意の数式ラボ引継ぎコールバックを受け取ります。
    init(
        presentation: SessionExperimentalPIDSectionPresentation,
        onTryFormula: ((SessionExperimentalPIDSectionPresentation.Entry) -> Void)? = nil
    ) {
        self.presentation = presentation
        self.onTryFormula = onTryFormula
    }

    /// 実験的 PID の見出し・オレンジ注意バッジ・除外注記・生値/HEX 行を描画します。
    ///
    /// 責務: 検証用生値（`raw`）と 16 進バイト列（`HEX`）を等幅フォントで安全に表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            exclusionNotice
            ForEach(Array(presentation.entries.enumerated()), id: \.element.id) { index, entry in
                if index > 0 {
                    Divider().overlay(DesignColorTokens.separatorSubtle)
                }
                entryRow(entry)
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-analysis-experimental-pids")
    }

    /// 見出しとオレンジ `experimental` バッジの上段行です。
    private var headerRow: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.sm) {
            Text("analysis.experimental.section.title")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            DesignStatusCapsuleBadge(
                titleKey: "analysis.experimental.badge",
                foregroundColor: DesignColorTokens.warningPeakOrange,
                backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.14)
            )
        }
    }

    /// 統計・注目イベント・AI サマリー・ハブ集計からの除外を明示する注意行です。
    private var exclusionNotice: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.xs) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
                .accessibilityHidden(true)
            Text("analysis.experimental.exclusion_note")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(DesignSpacingTokens.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            DesignColorTokens.warningPeakOrange.opacity(0.10),
            in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        )
    }

    /// 1 件の実験的 PID 検証行を描画します。
    ///
    /// 責務: 16 進 DID/CAN ヘッダー・定義リビジョン・暫定生値（`raw`）・16 進バイト列（`HEX`）を並べます。
    private func entryRow(_ entry: SessionExperimentalPIDSectionPresentation.Entry) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(alignment: .center, spacing: DesignSpacingTokens.xs) {
                Text(verbatim: entry.formattedCode)
                    .font(.system(.caption, design: .monospaced).weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(DesignColorTokens.accentCyan)
                if let nameKey = entry.nameKey {
                    Text(LocalizedStringKey(nameKey))
                        .font(DesignTypographyTokens.subheadline.weight(.medium))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .lineLimit(1)
                }
                Spacer(minLength: DesignSpacingTokens.xs)
                if let revisionText = entry.revisionText {
                    revisionPill(revisionText)
                }
            }
            HStack(spacing: DesignSpacingTokens.sm) {
                Text("analysis.experimental.raw_value.label")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                if let provisionalValueText = entry.provisionalValueText {
                    Text(verbatim: provisionalValueText)
                        .designNumericFont(DesignTypographyTokens.footnote.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                } else {
                    Text("analysis.experimental.raw_value.uncalibrated")
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textTertiary)
                }
                Spacer(minLength: 0)
                Text(verbatim: "n = \(entry.sampleCount)")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.sm) {
                Text("analysis.experimental.hex.label")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Text(verbatim: entry.hexBytesText)
                    .font(.system(.caption, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .textSelection(.enabled)
            }
            if let onTryFormula {
                tryFormulaButton(for: entry, action: onTryFormula)
            }
        }
        .padding(.vertical, DesignSpacingTokens.xs)
    }

    /// 対象エントリの生バイト列と受信ヘッダーを数式ラボへ引き継ぐ導線ボタンです。
    ///
    /// 責務: `rawHexBytes`・`responseHeader` を保持する `Entry` をそのままコールバックへ渡します。
    private func tryFormulaButton(
        for entry: SessionExperimentalPIDSectionPresentation.Entry,
        action: @escaping (SessionExperimentalPIDSectionPresentation.Entry) -> Void
    ) -> some View {
        Button {
            action(entry)
        } label: {
            Label(LocalizedStringKey("analysis.experimental.try_formula"), systemImage: "function")
                .font(DesignTypographyTokens.caption.weight(.semibold))
        }
        .buttonStyle(.bordered)
        .tint(DesignColorTokens.accentCyan)
        .padding(.top, DesignSpacingTokens.xs)
        .accessibilityIdentifier("ios-analysis-experimental-try-formula-button")
    }

    /// 適用定義リビジョンを示す等幅シアンピルです。
    private func revisionPill(_ text: String) -> some View {
        Text(verbatim: text)
            .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
            .foregroundStyle(DesignColorTokens.accentCyan)
            .padding(.horizontal, DesignSpacingTokens.sm)
            .padding(.vertical, 2)
            .background(DesignColorTokens.accentCyan.opacity(0.14), in: Capsule())
    }
}
#endif
