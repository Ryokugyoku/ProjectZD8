import SwiftUI

/// `DesignCalculationInspectorItem` の詳細根拠セクション群を描画する共通コンテンツビューです。
///
/// シート・ポップオーバーの双方から再利用され、空のセクションは自動的に非表示になります。
struct DesignCalculationInspectorContent: View {
    /// 表示する計算根拠データです。
    let item: DesignCalculationInspectorItem

    /// 計算根拠インスペクタの共通中身ビューを生成します。
    ///
    /// 責務: 表示対象の `DesignCalculationInspectorItem` を保持します。
    init(item: DesignCalculationInspectorItem) {
        self.item = item
    }

    /// 入力項目に応じて各根拠セクションを縦並びに描画します。
    ///
    /// 責務: 見出し・サンプル数・PID・気象項目・抽出条件・算出式・参考しきい値・限界事項を整列配置します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerSection
            if !item.pidItems.isEmpty {
                pidSection
            }
            if !item.weatherMetricKeys.isEmpty {
                weatherSection
            }
            if !item.extractionConditions.isEmpty {
                conditionsSection
            }
            if !trimmedFormula.isEmpty {
                formulaSection
            }
            if !item.referenceThresholds.isEmpty {
                thresholdsSection
            }
            if !item.limitations.isEmpty {
                limitationsSection
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 前後空白を除去した算出式文字列です。
    private var trimmedFormula: String {
        item.formulaExpression.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 見出しタイトルとサンプル数 `n` バッジのヘッダー部です。
    private var headerSection: some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey(item.titleKey))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if !item.sampleCountText.isEmpty {
                Text(verbatim: item.sampleCountText)
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .padding(.horizontal, DesignSpacingTokens.sm)
                    .padding(.vertical, DesignSpacingTokens.xs)
                    .background(DesignColorTokens.accentCyan.opacity(0.14), in: Capsule())
            }
        }
    }

    /// 使用 PID バッジ一覧セクションです。
    private var pidSection: some View {
        sectionContainer(titleKey: "analysis.inspector.pids.title") {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                ForEach(item.pidItems) { pid in
                    pidBadge(pid)
                }
            }
        }
    }

    /// 1 件の PID コード＋ラベル＋定義リビジョンピル＋採用ソース行を構築します。
    ///
    /// 責務: 等幅 16 進コード・名称・等幅シアンリビジョンピル・採用ソースを崩れなく配置します。
    private func pidBadge(_ pid: DesignCalculationInspectorItem.PIDEntry) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(alignment: .center, spacing: DesignSpacingTokens.xs) {
                Text(verbatim: pid.hexCode)
                    .font(.system(.caption, design: .monospaced).weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(DesignColorTokens.accentCyan)
                Text(LocalizedStringKey(pid.labelKey))
                    .font(DesignTypographyTokens.caption.weight(.medium))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .lineLimit(2)
                Spacer(minLength: DesignSpacingTokens.xs)
                if let revisionText = pid.revisionText {
                    Text(verbatim: revisionText)
                        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.accentCyan)
                        .padding(.horizontal, DesignSpacingTokens.sm)
                        .padding(.vertical, 2)
                        .background(DesignColorTokens.accentCyan.opacity(0.14), in: Capsule())
                }
            }
            if let sourceKey = pid.sourceKey {
                Text(LocalizedStringKey(sourceKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .padding(.horizontal, DesignSpacingTokens.sm)
        .padding(.vertical, DesignSpacingTokens.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
        .accessibilityElement(children: .combine)
    }

    /// 使用気象項目タグ一覧セクションです。
    private var weatherSection: some View {
        sectionContainer(titleKey: "analysis.inspector.weather.title") {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 132), spacing: DesignSpacingTokens.xs, alignment: .leading)],
                alignment: .leading,
                spacing: DesignSpacingTokens.xs
            ) {
                ForEach(Array(item.weatherMetricKeys.enumerated()), id: \.offset) { _, key in
                    DesignStatusCapsuleBadge(
                        titleKey: key,
                        systemImage: "cloud.sun",
                        foregroundColor: DesignColorTokens.textPrimary,
                        backgroundColor: DesignColorTokens.backgroundGrouped,
                        horizontalPadding: DesignSpacingTokens.sm,
                        verticalPadding: DesignSpacingTokens.xs
                    )
                }
            }
        }
    }

    /// 抽出条件の箇条書きセクションです。
    private var conditionsSection: some View {
        sectionContainer(titleKey: "analysis.inspector.conditions.title") {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                ForEach(Array(item.extractionConditions.enumerated()), id: \.offset) { _, condition in
                    bulletRow(text: condition, iconColor: DesignColorTokens.accentCyan, symbol: "line.3.horizontal.decrease.circle")
                }
            }
        }
    }

    /// 等幅フォント算出式カードセクションです。
    private var formulaSection: some View {
        sectionContainer(titleKey: "analysis.inspector.formula.title") {
            Text(verbatim: trimmedFormula)
                .font(.system(.footnote, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(DesignColorTokens.textPrimary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(DesignSpacingTokens.sm)
                .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
                .overlay {
                    DesignRadiusTokens.shape(DesignRadiusTokens.standard)
                        .strokeBorder(DesignColorTokens.separatorSubtle, lineWidth: 1)
                }
        }
    }

    /// 参考しきい値一覧セクションです。
    private var thresholdsSection: some View {
        sectionContainer(titleKey: "analysis.inspector.thresholds.title") {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                ForEach(item.referenceThresholds) { threshold in
                    HStack(spacing: DesignSpacingTokens.sm) {
                        Text(LocalizedStringKey(threshold.label))
                            .font(DesignTypographyTokens.footnote)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                        Spacer(minLength: 0)
                        Text(verbatim: threshold.valueText)
                            .designNumericFont(DesignTypographyTokens.footnote.weight(.semibold))
                            .foregroundStyle(DesignColorTokens.textPrimary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(DesignSpacingTokens.sm)
            .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
        }
    }

    /// 物理推定上の限界・未考慮事項セクションです。
    private var limitationsSection: some View {
        sectionContainer(titleKey: "analysis.inspector.limitations.title") {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                ForEach(Array(item.limitations.enumerated()), id: \.offset) { _, limitation in
                    bulletRow(text: limitation, iconColor: DesignColorTokens.warningPeakOrange, symbol: "exclamationmark.triangle")
                }
            }
        }
    }

    /// 各セクション共通の区切り線と見出しラッパーを構築します。
    ///
    /// 責務: 統一されたセクション見出し・区切り線・内側コンテンツ間隔を提供します。
    private func sectionContainer<Content: View>(
        titleKey: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Divider().overlay(DesignColorTokens.separatorSubtle)
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            content()
        }
    }

    /// アイコン付きの箇条書き 1 行を構築します。
    ///
    /// 責務: 装飾アイコンと等幅数字対応テキストを折り返し可能に配置します。
    private func bulletRow(text: String, iconColor: Color, symbol: String) -> some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.xs) {
            Image(systemName: symbol)
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(iconColor)
                .padding(.top, 2)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(text))
                .designNumericFont(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
