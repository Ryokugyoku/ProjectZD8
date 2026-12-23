#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone で補完候補の出典・AI 推測注記・PII 確認バナー・項目別差分を確認し、採用項目だけを反映する画面です。
struct IOSVehicleSpecificationDiffPreviewView: View {
    /// 確認対象の差分プレビューです。
    let preview: VehicleSpecificationDiffPreview
    /// 操作通知クロージャです。
    let send: (VehicleManagementAction) -> Void
    /// 値整形に追従する環境ロケールです。
    @Environment(\.locale) private var locale

    /// 出典メタ情報・PII 注意バナー・項目別差分一覧・反映/戻る操作を描画します。
    ///
    /// 責務: 既存値の上書き防止と AI 推測・PII 混入確認を担保した上で、選択項目だけをドラフトへ反映します。
    var body: some View {
        let adoptedCount = VehicleSpecificationLookupPresentation.adoptedCount(in: preview)
        Form {
            sourceMetadataSection
            piiNoticeSection
            diffItemsSection(adoptedCount: adoptedCount)
            actionSection(adoptedCount: adoptedCount)
        }
        .formStyle(.grouped)
        .navigationTitle("garage.spec_lookup.diff.title")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            diffToolbar
        }
        .accessibilityIdentifier("ios-spec-lookup-diff-preview")
    }

    /// 出典ラベル・信頼度・AI 推測バッジ・任意出典 URL を表示するセクションです。
    private var sourceMetadataSection: some View {
        Section("garage.spec_lookup.diff.source_section") {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
                HStack(spacing: DesignSpacingTokens.sm) {
                    Text(LocalizedStringKey(preview.sourceLabelKey))
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    Spacer(minLength: DesignSpacingTokens.xs)
                    confidenceBadge(for: preview.confidence)
                }
                if preview.isAIGenerated {
                    DesignStatusCapsuleBadge(
                        titleKey: "garage.spec_lookup.ai_badge",
                        systemImage: "sparkles",
                        foregroundColor: DesignColorTokens.warningPeakOrange,
                        backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.16)
                    )
                    .accessibilityIdentifier("ios-spec-lookup-ai-badge")
                }
                if let sourceURL = VehicleSpecificationLookupPresentation.validatedSourceURL(preview.sourceURL) {
                    Link(destination: sourceURL) {
                        Label {
                            Text(verbatim: sourceURL.absoluteString)
                                .font(DesignTypographyTokens.caption)
                                .lineLimit(2)
                        } icon: {
                            Image(systemName: "link")
                        }
                    }
                    .foregroundStyle(DesignColorTokens.accentCyan)
                }
            }
            .padding(.vertical, DesignSpacingTokens.xs)
        }
    }

    /// 候補の信頼度カプセルバッジを描画します。
    ///
    /// 責務: 差分プレビュー上でも候補一覧と同じ基準で信頼度を確認できるようにします。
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
        .accessibilityIdentifier("ios-spec-lookup-confidence-badge")
    }

    /// 氏名・住所・ナンバー等の PII 混入確認を促す注意バナーセクションです。
    private var piiNoticeSection: some View {
        Section {
            DesignStatusNoticeRow(
                systemImage: "exclamationmark.shield.fill",
                iconColor: DesignColorTokens.warningPeakOrange,
                titleKey: "garage.spec_lookup.diff.pii_warning_title",
                messageKey: "garage.spec_lookup.diff.pii_warning_message"
            )
            .padding(.vertical, DesignSpacingTokens.xs)
            .accessibilityIdentifier("ios-spec-lookup-pii-banner")
        }
    }

    /// 項目別の現在値・候補値・採用トグル一覧セクションです。
    private func diffItemsSection(adoptedCount: Int) -> some View {
        Section {
            if preview.hasAdoptableChanges {
                bulkSelectionHeader(adoptedCount: adoptedCount)
            }
            if preview.items.isEmpty {
                Text("garage.spec_lookup.diff.no_items")
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            } else {
                ForEach(preview.items) { item in
                    diffRow(for: item)
                }
            }
        } header: {
            Text("garage.spec_lookup.diff.fields_header")
        }
    }

    /// 採用件数と一括選択/解除ボタンのヘッダ行です。
    private func bulkSelectionHeader(adoptedCount: Int) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text("garage.spec_lookup.diff.selected_count \(adoptedCount)")
                .designNumericFont(DesignTypographyTokens.footnote.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            Spacer(minLength: DesignSpacingTokens.sm)
            Button("garage.spec_lookup.diff.select_all") {
                send(.specificationDiffAllSelectionChanged(isSelected: true))
            }
            .font(DesignTypographyTokens.caption.weight(.semibold))
            .tint(DesignColorTokens.accentCyan)
            Button("garage.spec_lookup.diff.deselect_all") {
                send(.specificationDiffAllSelectionChanged(isSelected: false))
            }
            .font(DesignTypographyTokens.caption.weight(.semibold))
            .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }

    /// 1 項目分の差分比較と採用切替行を描画します。
    private func diffRow(for item: VehicleSpecificationDiffPreview.FieldItem) -> some View {
        let currentText = item.currentValue.map {
            VehicleSpecificationLookupPresentation.formattedFieldValue($0, locale: locale)
        }
        let suggestedText = VehicleSpecificationLookupPresentation.formattedFieldValue(item.suggestedValue, locale: locale)

        return HStack(alignment: .center, spacing: DesignSpacingTokens.md) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey(item.field.labelKey))
                        .font(DesignTypographyTokens.subheadline.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    changeBadge(for: item.changeKind)
                }
                valueComparisonLine(currentText: currentText, suggestedText: suggestedText)
            }
            Spacer(minLength: DesignSpacingTokens.sm)
            if item.hasDifference {
                Toggle(
                    isOn: Binding(
                        get: { item.isAdopted },
                        set: { _ in send(.specificationDiffFieldToggled(item.field)) }
                    )
                ) {
                    Text(LocalizedStringKey(item.field.labelKey))
                }
                .labelsHidden()
                .tint(DesignColorTokens.accentCyan)
                .accessibilityIdentifier("ios-spec-diff-toggle-\(item.field.rawValue)")
            }
        }
        .padding(.vertical, DesignSpacingTokens.xs)
    }

    /// 現在値と候補値の比較テキスト行です（任意文字列は `Text(verbatim:)` で安全描画）。
    private func valueComparisonLine(currentText: String?, suggestedText: String) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            if let currentText {
                Text(verbatim: currentText)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            } else {
                Text("garage.spec_lookup.diff.empty_value")
                    .foregroundStyle(DesignColorTokens.textTertiary)
            }
            Image(systemName: "arrow.right")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)
                .accessibilityHidden(true)
            Text(verbatim: suggestedText)
                .fontWeight(.semibold)
                .foregroundStyle(DesignColorTokens.textPrimary)
        }
        .designNumericFont(DesignTypographyTokens.subheadline)
    }

    /// 変更区分バッジを描画します。
    private func changeBadge(for changeKind: VehicleSpecificationDiffPreview.ChangeKind) -> some View {
        let spec: (key: String, color: Color) = switch changeKind {
        case .fillEmpty:
            ("garage.spec_lookup.diff.badge.new", DesignColorTokens.accentCyan)
        case .overwriteExisting:
            ("garage.spec_lookup.diff.badge.overwrite", DesignColorTokens.warningPeakOrange)
        case .unchanged:
            ("garage.spec_lookup.diff.badge.unchanged", DesignColorTokens.textSecondary)
        }
        return DesignStatusCapsuleBadge(
            titleKey: spec.key,
            foregroundColor: spec.color,
            backgroundColor: spec.color.opacity(0.14)
        )
    }

    /// 選択候補反映および戻るアクションセクションです。
    private func actionSection(adoptedCount: Int) -> some View {
        Section {
            Button {
                send(.specificationDiffApplied)
            } label: {
                HStack(spacing: DesignSpacingTokens.sm) {
                    Spacer(minLength: 0)
                    Text("garage.spec_lookup.diff.apply \(adoptedCount)")
                        .designNumericFont(DesignTypographyTokens.cardTitle)
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .disabled(!preview.hasAdoptedChanges)
            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
            .listRowBackground(Color.clear)
            .accessibilityIdentifier("ios-spec-lookup-diff-apply")

            Button("garage.spec_lookup.diff.back") {
                send(.specificationDiffReturned)
            }
            .foregroundStyle(DesignColorTokens.textSecondary)
            .accessibilityIdentifier("ios-spec-lookup-diff-back")
        }
    }

    /// 差分画面のナビゲーションバー操作を構築します。
    @ToolbarContentBuilder
    private var diffToolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("garage.spec_lookup.diff.back") {
                send(.specificationDiffReturned)
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button("garage.cancel", role: .cancel) {
                send(.specificationLookupSheetDismissed)
            }
        }
    }
}
#endif
