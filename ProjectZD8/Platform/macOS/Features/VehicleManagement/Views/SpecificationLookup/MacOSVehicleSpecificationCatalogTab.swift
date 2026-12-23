#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS で内蔵オフライン車種辞書およびオフライン VIN 判定による諸元候補を検索・選択するビューです。
struct MacOSVehicleSpecificationCatalogTab: View {
    /// 検索フォームの現在入力です。
    @Binding var form: VehicleSpecificationLookupPresentation.CatalogSearchForm
    /// 明示同意 NHTSA 照会用の 17 桁 VIN 入力です。
    @Binding var nhtsaVIN: String
    /// 検索実行の基準となる編集中プロフィールです。
    let currentProfile: VehicleProfile
    /// 補完一時状態です。
    let lookupState: VehicleSpecificationLookupState
    /// 操作通知クロージャです。
    let send: (VehicleManagementAction) -> Void
    /// ロケール依存ラベル解決に使う環境ロケールです。
    @Environment(\.locale) private var locale

    /// 検索フォーム・検索ボタン・NHTSA 明示照会・結果候補一覧を描画します。
    ///
    /// 責務: 非 PII 車種検索（内蔵辞書＋Wikidata/Wikipedia）と明示同意 NHTSA VIN 照会を視覚的に分離して提供します。
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                searchFormCard
                MacOSVehicleSpecificationNHTSACard(
                    vin: $nhtsaVIN,
                    currentProfile: currentProfile,
                    isBusy: lookupState.phase.isBusy,
                    send: send
                )
                if lookupState.hasSearchedCatalog || lookupState.hasSearchedNHTSA || !lookupState.suggestions.isEmpty {
                    resultsSection
                }
            }
            .padding(DesignSpacingTokens.lg)
        }
    }

    /// 検索条件入力と検索実行ボタンをまとめたカードです。
    private var searchFormCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            Text("garage.spec_lookup.catalog.form_header")
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            VStack(spacing: DesignSpacingTokens.sm) {
                inputRow(titleKey: "garage.field.manufacturer", text: $form.manufacturer)
                inputRow(titleKey: "garage.field.name", text: $form.name)
                inputRow(titleKey: "garage.field.model_code", text: $form.modelCode, usesMonospaced: true)
                inputRow(titleKey: "garage.field.model_year", text: $form.modelYearText, usesMonospaced: true)
                inputRow(titleKey: "garage.field.vin", text: $form.vin, usesMonospaced: true)
            }

            Text("garage.spec_lookup.catalog.non_pii_note")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)

            HStack {
                Spacer(minLength: 0)
                Button {
                    send(
                        .specificationCatalogSearchRequested(
                            query: form.makeQuery(locale: locale),
                            currentProfile: currentProfile
                        )
                    )
                } label: {
                    Label("garage.spec_lookup.catalog.search_action", systemImage: "magnifyingglass")
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignColorTokens.accentCyan)
                .controlSize(.large)
                .disabled(!form.canSearch || lookupState.phase.isBusy)
                .accessibilityIdentifier("macos-spec-lookup-catalog-search")
            }
        }
        .padding(DesignSpacingTokens.lg)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 検索結果または空結果案内セクションです。
    private var resultsSection: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text("garage.spec_lookup.results.header")
                .font(DesignTypographyTokens.footnote.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)

            if lookupState.suggestions.isEmpty {
                ContentUnavailableView(
                    "garage.spec_lookup.results.empty_title",
                    systemImage: "car.badge.gearshape",
                    description: Text("garage.spec_lookup.results.empty_description")
                )
                .frame(maxWidth: .infinity)
                .padding(DesignSpacingTokens.xl)
                .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
            } else {
                VStack(spacing: DesignSpacingTokens.sm) {
                    ForEach(Array(lookupState.suggestions.enumerated()), id: \.offset) { _, suggestion in
                        candidateCard(for: suggestion)
                    }
                }
            }
        }
    }

    /// 1 件の諸元候補カードを描画します。
    ///
    /// 責務: 差分計算を伴わずに見出し・信頼度・概要・出典ラベルを描画します。
    private func candidateCard(for suggestion: VehicleSpecificationSuggestion) -> some View {
        let sourceLabelKey = VehicleSpecificationLookupPresentation.sourceLabelKey(for: suggestion.sourceKind)
        let headline = VehicleSpecificationLookupPresentation.suggestionHeadline(for: suggestion, locale: locale)
        let summary = VehicleSpecificationLookupPresentation.suggestionSummary(for: suggestion, locale: locale)

        return Button {
            send(.specificationSuggestionSelected(suggestion, currentProfile: currentProfile))
        } label: {
            HStack(alignment: .center, spacing: DesignSpacingTokens.md) {
                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    HStack(spacing: DesignSpacingTokens.sm) {
                        Text(verbatim: headline)
                            .font(DesignTypographyTokens.cardTitle)
                            .foregroundStyle(DesignColorTokens.textPrimary)
                        confidenceBadge(for: suggestion.confidence)
                    }
                    if let summary {
                        Text(verbatim: summary)
                            .designNumericFont(DesignTypographyTokens.subheadline)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                    }
                    HStack(spacing: DesignSpacingTokens.xs) {
                        Text(LocalizedStringKey(sourceLabelKey))
                            .font(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.accentCyan)
                        if let sourceHost = VehicleSpecificationLookupPresentation.validatedSourceURL(suggestion.sourceURL)?.host {
                            Text(verbatim: "• \(sourceHost)")
                                .font(DesignTypographyTokens.caption)
                                .foregroundStyle(DesignColorTokens.textTertiary)
                                .lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: DesignSpacingTokens.sm)
                Image(systemName: "chevron.right")
                    .foregroundStyle(DesignColorTokens.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(DesignSpacingTokens.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
        }
        .buttonStyle(.plain)
        .disabled(lookupState.phase.isBusy)
    }

    /// 候補の信頼度カプセルバッジを描画します。
    ///
    /// 責務: 信頼度区分に応じた配色とラベルキーをカプセルバッジへ割り当てます。
    private func confidenceBadge(for confidence: VehicleSpecificationSuggestion.Confidence) -> some View {
        let key = VehicleSpecificationLookupPresentation.confidenceLabelKey(for: confidence)
        let tint: Color = switch confidence {
        case .high: DesignColorTokens.connectedGreen
        case .medium: DesignColorTokens.accentCyan
        case .low: DesignColorTokens.warningPeakOrange
        }
        return DesignStatusCapsuleBadge(
            titleKey: key,
            foregroundColor: tint,
            backgroundColor: tint.opacity(0.14)
        )
    }

    /// 1 行分のラベル付きテキスト入力行を組み立てます。
    ///
    /// 責務: ラベル幅と等幅フォント設定を統一した入力行を返します。
    private func inputRow(
        titleKey: LocalizedStringKey,
        text: Binding<String>,
        usesMonospaced: Bool = false
    ) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Text(titleKey)
                .font(DesignTypographyTokens.body)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .frame(width: 130, alignment: .leading)
            TextField(titleKey, text: text)
                .textFieldStyle(.roundedBorder)
                .font(usesMonospaced ? DesignTypographyTokens.body.monospaced().monospacedDigit() : DesignTypographyTokens.body)
        }
    }
}
#endif
