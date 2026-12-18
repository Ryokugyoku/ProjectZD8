#if os(iOS)
import SwiftUI

/// iPhone の解析画面で走行環境（天気・気温・降雨・風成分・サンプリング方法・Apple Weather 出典）を表示するカードです。
struct IOSSessionLogAnalysisEnvironmentCard: View {
    /// 数値・文言整形に使う環境ロケールです。
    @Environment(\.locale) private var locale

    /// 表示する走行環境サマリーです。
    let summary: RouteAnalysisEnvironmentSummary
    /// 未取得・取得失敗時に再取得を要求するクロージャです。
    let onRetry: () -> Void

    /// カード本体を描画します。
    ///
    /// 責務: 取得状態（読込中・利用可能・利用不可）に応じた環境情報と、常時表示の Apple Weather 出典表記を描画します。
    var body: some View {
        let formatter = RouteAnalysisEnvironmentFormatter(locale: locale)
        VStack(alignment: .leading, spacing: IOSRouteAnalysisMetrics.cardSpacing) {
            header(using: formatter)
            phaseContent(using: formatter)
            DesignExternalAttributionFooter(
                sourceText: " Weather",
                linkTitleKey: "analysis.route.environment.attribution.legal",
                linkURL: legalAttributionURL,
                accessibilityIdentifier: "ios-analysis-route-environment-attribution"
            )
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-analysis-route-environment-card")
    }

    /// カード見出しと利用可能時の代表天気バッジです。
    ///
    /// 責務: 見出しを表示し、`.available` 時のみ代表天気バッジを右端へ並べます。
    private func header(using formatter: RouteAnalysisEnvironmentFormatter) -> some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.sm) {
            Text("analysis.route.environment.title")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            if case .available = summary.phase {
                DesignStatusCapsuleBadge(
                    titleKey: formatter.conditionTitleKey(for: summary),
                    systemImage: summary.dominantSymbolName ?? "cloud.sun",
                    symbolColor: summary.hasRain ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary,
                    foregroundColor: DesignColorTokens.textPrimary,
                    backgroundColor: DesignColorTokens.backgroundGrouped,
                    horizontalPadding: DesignSpacingTokens.sm,
                    verticalPadding: DesignSpacingTokens.xs
                )
            }
        }
    }

    /// 取得段階に応じた本文です。
    ///
    /// 責務: `.loading` / `.available` / `.unavailable` の 3 状態を切り替えて描画します。
    @ViewBuilder
    private func phaseContent(using formatter: RouteAnalysisEnvironmentFormatter) -> some View {
        switch summary.phase {
        case .loading:
            loadingView(using: formatter)
        case .available:
            availableView(using: formatter)
        case .unavailable(let reason):
            unavailableView(reason: reason, using: formatter)
        }
    }

    /// 読込中表示です。
    ///
    /// 責務: 進捗インジケータと読込中メッセージを並べ、OBD 参考気温があれば添えます。
    private func loadingView(using formatter: RouteAnalysisEnvironmentFormatter) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.sm) {
                ProgressView()
                    .tint(DesignColorTokens.accentCyan)
                Text("analysis.route.environment.loading")
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            if let referenceTemp = formatter.obdReferenceTemperatureText(for: summary) {
                DesignInlineReferenceRow(
                    titleKey: "analysis.route.environment.obd_reference.title",
                    valueText: referenceTemp,
                    badgeKey: "analysis.route.environment.badge.obd_ambient"
                )
            }
        }
    }

    /// 取得済み気象指標とサンプリング戦略の表示です。
    ///
    /// 責務: 整形済み指標を 2 列グリッドで並べ、サンプリング方法と点数を添えます。
    private func availableView(using formatter: RouteAnalysisEnvironmentFormatter) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            LazyVGrid(columns: metricColumns, alignment: .leading, spacing: DesignSpacingTokens.sm) {
                ForEach(formatter.metricItems(for: summary)) { item in
                    DesignKeyValueMetricTile(
                        titleKey: item.titleKey,
                        valueText: item.valueText,
                        badgeKey: item.badgeKey
                    )
                }
            }
            if let strategy = summary.samplingStrategy {
                DesignIconCountFooter(
                    systemImage: "point.topleft.down.curvedto.point.bottomright.up",
                    titleKey: formatter.samplingMethodKey(for: strategy),
                    count: summary.sampleCount
                )
            }
        }
    }

    /// 利用不可時の明示的理由・OBD 参考気温・再取得ボタンです。
    ///
    /// 責務: 気象データ不在の理由を隠蔽せず表示し、再取得可能な場合のみ操作ボタンを出します。
    private func unavailableView(
        reason: SessionEnvironmentUnavailableReason,
        using formatter: RouteAnalysisEnvironmentFormatter
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            DesignStatusNoticeRow(
                systemImage: "cloud.slash",
                iconColor: DesignColorTokens.warningPeakOrange,
                titleKey: "analysis.route.environment.unavailable.title",
                messageKey: formatter.unavailableReasonKey(for: reason)
            )
            if let referenceTemp = formatter.obdReferenceTemperatureText(for: summary) {
                DesignInlineReferenceRow(
                    titleKey: "analysis.route.environment.obd_reference.title",
                    valueText: referenceTemp,
                    badgeKey: "analysis.route.environment.badge.obd_ambient"
                )
            }
            if let buttonKey = formatter.retryButtonTitleKey(for: reason) {
                Button(action: onRetry) {
                    Text(LocalizedStringKey(buttonKey))
                }
                .buttonStyle(.bordered)
                .tint(DesignColorTokens.accentCyan)
                .accessibilityIdentifier("ios-analysis-route-environment-retry")
            }
        }
    }

    /// 法的帰属表示ページの URL です。
    private var legalAttributionURL: URL? {
        URL(string: summary.attributionLegalURLString)
            ?? URL(string: RouteAnalysisEnvironmentSummary.defaultAttributionLegalURLString)
    }

    /// 指標グリッドの 2 列定義です。
    private var metricColumns: [GridItem] {
        [
            GridItem(.flexible(minimum: 120), spacing: DesignSpacingTokens.sm, alignment: .top),
            GridItem(.flexible(minimum: 120), spacing: DesignSpacingTokens.sm, alignment: .top)
        ]
    }
}
#endif
