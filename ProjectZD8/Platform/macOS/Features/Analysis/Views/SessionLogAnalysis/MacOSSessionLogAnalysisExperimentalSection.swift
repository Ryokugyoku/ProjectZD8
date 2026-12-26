#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS の単一セッション解析チャート下部に配置する「実験的 PID（検証用）」折りたたみテーブルです。
///
/// `showsExperimentalPIDs == true` かつ `.experimental` サンプルが存在する場合のみ描画し、
/// 統計・注目イベント・AI サマリー・ハブ集計から除外されている旨を明記します。
struct MacOSSessionLogAnalysisExperimentalSection: View {
    /// 表示対象の実験的 PID エントリ一覧です。
    let presentation: SessionExperimentalPIDSectionPresentation
    /// 対象エントリの生 Hex バイト列を使って数式ラボを開くクロージャです。
    let onTryFormula: ((SessionExperimentalPIDSectionPresentation.Entry) -> Void)?
    /// 折りたたみ展開状態です。
    @State private var isExpanded = true
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale

    /// 既存呼び出し互換のデフォルト引数付きで実験的 PID セクションを初期化します。
    ///
    /// 責務: 表示モデルと任意の数式ラボ導線クロージャを受け取ります。
    init(
        presentation: SessionExperimentalPIDSectionPresentation,
        onTryFormula: ((SessionExperimentalPIDSectionPresentation.Entry) -> Void)? = nil
    ) {
        self.presentation = presentation
        self.onTryFormula = onTryFormula
    }

    /// `DisclosureGroup` による折りたたみ検証テーブルを描画します。
    ///
    /// 責務: オレンジ `experimental` バッジ・除外注記・暫定生値（`raw`）・16 進バイト列（`HEX`）を整列表示します。
    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                exclusionNotice
                tableContainer
            }
            .padding(.top, DesignSpacingTokens.sm)
        } label: {
            headerLabel
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-analysis-experimental-pids")
    }

    /// 折りたたみ見出し行です。
    private var headerLabel: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text("analysis.experimental.section.title")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            DesignStatusCapsuleBadge(
                titleKey: "analysis.experimental.badge",
                foregroundColor: DesignColorTokens.warningPeakOrange,
                backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.14)
            )
            Spacer(minLength: DesignSpacingTokens.sm)
            Text(presentation.entries.count.formatted(.number.locale(locale)))
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .padding(.horizontal, DesignSpacingTokens.sm)
                .padding(.vertical, 2)
                .background(DesignColorTokens.backgroundGrouped, in: Capsule())
        }
    }

    /// 統計・注目イベント・AI サマリー・ハブ集計からの除外を明示する注意バナーです。
    private var exclusionNotice: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.xs) {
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

    /// 1pt ヘアライン区切りのテーブル風一覧コンテナです。
    private var tableContainer: some View {
        VStack(spacing: 0) {
            ForEach(Array(presentation.entries.enumerated()), id: \.element.id) { index, entry in
                if index > 0 {
                    Rectangle()
                        .fill(DesignColorTokens.separatorSubtle)
                        .frame(height: 1)
                }
                tableRow(entry)
            }
        }
        .designSurface(.contentGrouped(cornerRadius: DesignRadiusTokens.md))
    }

    /// テーブル内の 1 件分の実験的 PID 行を描画します。
    ///
    /// 責務: 16 進コード・名称・リビジョンピル・暫定生値（`raw`）・16 進バイト列（`HEX`）・サンプル数を配置します。
    private func tableRow(_ entry: SessionExperimentalPIDSectionPresentation.Entry) -> some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.md) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text(verbatim: entry.formattedCode)
                        .font(.system(.caption, design: .monospaced).weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(DesignColorTokens.accentCyan)
                    if let revisionText = entry.revisionText {
                        Text(verbatim: revisionText)
                            .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                            .foregroundStyle(DesignColorTokens.accentCyan)
                            .padding(.horizontal, DesignSpacingTokens.xs)
                            .padding(.vertical, 1)
                            .background(DesignColorTokens.accentCyan.opacity(0.14), in: Capsule())
                    }
                }
                if let nameKey = entry.nameKey {
                    Text(LocalizedStringKey(nameKey))
                        .font(DesignTypographyTokens.footnote)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .lineLimit(1)
                }
            }
            .frame(minWidth: 160, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text("analysis.experimental.raw_value.label")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
                if let provisionalValueText = entry.provisionalValueText {
                    Text(verbatim: provisionalValueText)
                        .designNumericFont(DesignTypographyTokens.footnote.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                } else {
                    Text("analysis.experimental.raw_value.uncalibrated")
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
            .frame(minWidth: 110, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text("analysis.experimental.hex.label")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
                Text(verbatim: entry.hexBytesText)
                    .font(.system(.footnote, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(verbatim: "n = \(entry.sampleCount)")
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)

            if let onTryFormula {
                Button {
                    onTryFormula(entry)
                } label: {
                    Label(LocalizedStringKey("analysis.experimental.try_formula"), systemImage: "function")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(DesignColorTokens.accentCyan)
                .accessibilityIdentifier(
                    "macos-analysis-experimental-try-formula-\(entry.id.service)-\(entry.id.pid)"
                )
            }
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.sm)
    }
}
#endif
