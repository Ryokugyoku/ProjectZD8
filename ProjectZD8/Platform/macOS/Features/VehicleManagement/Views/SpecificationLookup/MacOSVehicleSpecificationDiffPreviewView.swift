#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS で補完候補の出典・AI 推測注記・PII 確認バナー・項目別差分を確認し、採用項目だけを反映する画面です。
struct MacOSVehicleSpecificationDiffPreviewView: View {
    /// 確認対象の差分プレビューです。
    let preview: VehicleSpecificationDiffPreview
    /// 操作通知クロージャです。
    let send: (VehicleManagementAction) -> Void
    /// 値整形に追従する環境ロケールです。
    @Environment(\.locale) private var locale

    /// 出典メタ情報・PII 注意バナー・項目別差分カード・下部アクションを描画します。
    ///
    /// 責務: 既存値の上書き防止と AI 推測・PII 混入確認を担保した上で、選択項目だけをドラフトへ反映します。
    var body: some View {
        let adoptedCount = VehicleSpecificationLookupPresentation.adoptedCount(in: preview)
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                    sourceMetadataCard
                    piiNoticeCard
                    diffItemsCard(adoptedCount: adoptedCount)
                }
                .padding(DesignSpacingTokens.lg)
            }
            Divider()
            footerActions(adoptedCount: adoptedCount)
        }
        .accessibilityIdentifier("macos-spec-lookup-diff-preview")
    }

    /// 出典ラベル・信頼度・AI 推測バッジ・任意出典 URL を表示するカードです。
    private var sourceMetadataCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(LocalizedStringKey(preview.sourceLabelKey))
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                confidenceBadge(for: preview.confidence)
                Spacer(minLength: DesignSpacingTokens.sm)
                if preview.isAIGenerated {
                    DesignStatusCapsuleBadge(
                        titleKey: "garage.spec_lookup.ai_badge",
                        systemImage: "sparkles",
                        foregroundColor: DesignColorTokens.warningPeakOrange,
                        backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.16)
                    )
                    .accessibilityIdentifier("macos-spec-lookup-ai-badge")
                }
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
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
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
        .accessibilityIdentifier("macos-spec-lookup-confidence-badge")
    }

    /// 氏名・住所・ナンバー等の PII 混入確認を促す注意バナーカードです。
    private var piiNoticeCard: some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.lg)
        return DesignStatusNoticeRow(
            systemImage: "exclamationmark.shield.fill",
            iconColor: DesignColorTokens.warningPeakOrange,
            titleKey: "garage.spec_lookup.diff.pii_warning_title",
            messageKey: "garage.spec_lookup.diff.pii_warning_message"
        )
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.warningPeakOrange.opacity(0.10), in: shape)
        .overlay {
            shape.strokeBorder(DesignColorTokens.warningPeakOrange.opacity(0.35), lineWidth: 1)
        }
        .accessibilityIdentifier("macos-spec-lookup-pii-banner")
    }

    /// 項目別の現在値・候補値・採用トグル一覧カードです。
    private func diffItemsCard(adoptedCount: Int) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text("garage.spec_lookup.diff.fields_header")
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: DesignSpacingTokens.sm)
                if preview.hasAdoptableChanges {
                    bulkControls(adoptedCount: adoptedCount)
                }
            }

            VStack(spacing: 0) {
                if preview.items.isEmpty {
                    Text("garage.spec_lookup.diff.no_items")
                        .font(DesignTypographyTokens.subheadline)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .padding(DesignSpacingTokens.lg)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ForEach(Array(preview.items.enumerated()), id: \.element.id) { index, item in
                        if index > 0 {
                            Rectangle()
                                .fill(DesignColorTokens.separator)
                                .frame(height: 1)
                        }
                        diffRow(for: item)
                    }
                }
            }
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        }
    }

    /// 採用件数表示と一括選択/解除ボタン群です。
    private func bulkControls(adoptedCount: Int) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Text("garage.spec_lookup.diff.selected_count \(adoptedCount)")
                .designNumericFont(DesignTypographyTokens.footnote.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            Button("garage.spec_lookup.diff.select_all") {
                send(.specificationDiffAllSelectionChanged(isSelected: true))
            }
            .buttonStyle(.link)
            .tint(DesignColorTokens.accentCyan)
            Button("garage.spec_lookup.diff.deselect_all") {
                send(.specificationDiffAllSelectionChanged(isSelected: false))
            }
            .buttonStyle(.link)
            .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }

    /// 1 項目分の差分行を描画します（任意文字列は `Text(verbatim:)` で安全描画）。
    private func diffRow(for item: VehicleSpecificationDiffPreview.FieldItem) -> some View {
        let currentText = item.currentValue.map {
            VehicleSpecificationLookupPresentation.formattedFieldValue($0, locale: locale)
        }
        let suggestedText = VehicleSpecificationLookupPresentation.formattedFieldValue(item.suggestedValue, locale: locale)

        return HStack(spacing: DesignSpacingTokens.md) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey(item.field.labelKey))
                        .font(DesignTypographyTokens.subheadline.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    changeBadge(for: item.changeKind)
                }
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
                .designNumericFont(DesignTypographyTokens.body)
            }
            Spacer(minLength: DesignSpacingTokens.md)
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
                .toggleStyle(.checkbox)
                .tint(DesignColorTokens.accentCyan)
                .accessibilityIdentifier("macos-spec-diff-toggle-\(item.field.rawValue)")
            }
        }
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.vertical, DesignSpacingTokens.md)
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

    /// 戻る・キャンセル・選択項目反映のフッターボタン列です。
    private func footerActions(adoptedCount: Int) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Button("garage.spec_lookup.diff.back") {
                send(.specificationDiffReturned)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("macos-spec-lookup-diff-back")

            Spacer(minLength: 0)

            Button("garage.cancel", role: .cancel) {
                send(.specificationLookupSheetDismissed)
            }
            .buttonStyle(.bordered)

            Button {
                send(.specificationDiffApplied)
            } label: {
                Text("garage.spec_lookup.diff.apply \(adoptedCount)")
                    .designNumericFont(DesignTypographyTokens.body.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .disabled(!preview.hasAdoptedChanges)
            .accessibilityIdentifier("macos-spec-lookup-diff-apply")
        }
        .padding(DesignSpacingTokens.lg)
    }
}
#endif
