#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone で内蔵オフライン車種辞書およびオフライン VIN 判定による諸元候補を検索・選択するビューです。
struct IOSVehicleSpecificationCatalogTab: View {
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
        Form {
            searchInputSection
            searchActionSection
            IOSVehicleSpecificationNHTSACard(
                vin: $nhtsaVIN,
                currentProfile: currentProfile,
                isBusy: lookupState.phase.isBusy,
                send: send
            )
            if lookupState.hasSearchedCatalog || lookupState.hasSearchedNHTSA || !lookupState.suggestions.isEmpty {
                resultsSection
            }
        }
        .formStyle(.grouped)
        .scrollDismissesKeyboard(.interactively)
        .iosKeyboardDoneToolbar()
    }

    /// 検索条件の入力セクションです。
    private var searchInputSection: some View {
        Section {
            labeledInput(titleKey: "garage.field.manufacturer", text: $form.manufacturer, capitalization: .words)
            labeledInput(titleKey: "garage.field.name", text: $form.name, capitalization: .words)
            labeledInput(
                titleKey: "garage.field.model_code",
                text: $form.modelCode,
                capitalization: .characters,
                disablesAutocorrection: true,
                usesMonospaced: true
            )
            labeledInput(
                titleKey: "garage.field.model_year",
                text: $form.modelYearText,
                capitalization: .never,
                keyboardType: .numberPad,
                usesMonospaced: true
            )
            labeledInput(
                titleKey: "garage.field.vin",
                text: $form.vin,
                capitalization: .characters,
                disablesAutocorrection: true,
                usesMonospaced: true
            )
        } header: {
            Text("garage.spec_lookup.catalog.form_header")
        } footer: {
            Text("garage.spec_lookup.catalog.non_pii_note")
        }
    }

    /// 検索実行ボタンセクションです。
    private var searchActionSection: some View {
        Section {
            Button {
                send(
                    .specificationCatalogSearchRequested(
                        query: form.makeQuery(locale: locale),
                        currentProfile: currentProfile
                    )
                )
            } label: {
                HStack(spacing: DesignSpacingTokens.sm) {
                    Spacer(minLength: 0)
                    Image(systemName: "magnifyingglass")
                    Text("garage.spec_lookup.catalog.search_action")
                    Spacer(minLength: 0)
                }
                .font(DesignTypographyTokens.cardTitle)
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .disabled(!form.canSearch || lookupState.phase.isBusy)
            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
            .listRowBackground(Color.clear)
            .accessibilityIdentifier("ios-spec-lookup-catalog-search")
        }
    }

    /// 検索結果または空結果案内セクションです。
    @ViewBuilder
    private var resultsSection: some View {
        Section("garage.spec_lookup.results.header") {
            if lookupState.suggestions.isEmpty {
                ContentUnavailableView(
                    "garage.spec_lookup.results.empty_title",
                    systemImage: "car.badge.gearshape",
                    description: Text("garage.spec_lookup.results.empty_description")
                )
                .frame(maxWidth: .infinity)
                .padding(.vertical, DesignSpacingTokens.md)
            } else {
                ForEach(Array(lookupState.suggestions.enumerated()), id: \.offset) { _, suggestion in
                    candidateRow(for: suggestion)
                }
            }
        }
    }

    /// 1 件の諸元候補行を描画します。
    ///
    /// 責務: 差分計算を伴わずに見出し・信頼度・概要・出典ラベルを描画します。
    private func candidateRow(for suggestion: VehicleSpecificationSuggestion) -> some View {
        let sourceLabelKey = VehicleSpecificationLookupPresentation.sourceLabelKey(for: suggestion.sourceKind)
        let headline = VehicleSpecificationLookupPresentation.suggestionHeadline(for: suggestion, locale: locale)
        let summary = VehicleSpecificationLookupPresentation.suggestionSummary(for: suggestion, locale: locale)

        return Button {
            send(.specificationSuggestionSelected(suggestion, currentProfile: currentProfile))
        } label: {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.sm) {
                    Text(verbatim: headline)
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    Spacer(minLength: DesignSpacingTokens.xs)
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
            .padding(.vertical, DesignSpacingTokens.xs)
            .contentShape(Rectangle())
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

    /// ラベル付き入力行を組み立てます。
    ///
    /// 責務: キー種別・自動大文字化・等幅フォント設定に応じた検索入力行を返します。
    private func labeledInput(
        titleKey: LocalizedStringKey,
        text: Binding<String>,
        capitalization: TextInputAutocapitalization,
        disablesAutocorrection: Bool = false,
        keyboardType: UIKeyboardType = .default,
        usesMonospaced: Bool = false
    ) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Text(titleKey)
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .frame(minWidth: 96, alignment: .leading)
            TextField(titleKey, text: text)
                .textInputAutocapitalization(capitalization)
                .autocorrectionDisabled(disablesAutocorrection)
                .keyboardType(keyboardType)
                .multilineTextAlignment(.trailing)
                .font(usesMonospaced ? DesignTypographyTokens.body.monospaced().monospacedDigit() : DesignTypographyTokens.body)
        }
    }
}
#endif
