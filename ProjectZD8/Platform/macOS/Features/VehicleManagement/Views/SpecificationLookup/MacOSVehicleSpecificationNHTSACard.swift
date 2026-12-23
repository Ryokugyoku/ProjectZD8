#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS の諸元補完シート内で、明示同意に基づき 17 桁 VIN を米国 NHTSA vPIC へ照会する独立カードです。
struct MacOSVehicleSpecificationNHTSACard: View {
    /// ユーザーが編集中の 17 桁 VIN 入力文字列です。
    @Binding var vin: String
    /// 照会基準となる編集中プロフィールです。
    let currentProfile: VehicleProfile
    /// 補完処理の実行中フラグです。
    let isBusy: Bool
    /// 操作通知クロージャです。
    let send: (VehicleManagementAction) -> Void

    /// 現在の VIN 入力に対する検証結果です。
    private var validationStatus: VehicleSpecificationVINValidation.Status {
        VehicleSpecificationVINValidation.validate(vin)
    }

    /// 明示同意注記・17 桁 VIN 入力・検証フィードバック・NHTSA 照会ボタンを描画します。
    ///
    /// 責務: 非 PII 検索カードとは視覚的に分離し、ボタンを押した時のみ米国 NHTSA vPIC へ VIN を送信する導線を提供します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            Text("garage.spec_lookup.nhtsa.title")
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            consentNoticeBox
            vinInputSection
            actionRow
        }
        .padding(DesignSpacingTokens.lg)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-spec-lookup-nhtsa-card")
    }

    /// 自動送信を行わない旨を強調するオレンジ注意ボックスです。
    private var consentNoticeBox: some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        return DesignStatusNoticeRow(
            systemImage: "exclamationmark.shield.fill",
            iconColor: DesignColorTokens.warningPeakOrange,
            titleKey: "garage.spec_lookup.nhtsa.consent_title",
            messageKey: "garage.spec_lookup.nhtsa.consent_notice"
        )
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.warningPeakOrange.opacity(0.10), in: shape)
        .overlay {
            shape.strokeBorder(DesignColorTokens.warningPeakOrange.opacity(0.35), lineWidth: 1)
        }
        .accessibilityIdentifier("macos-spec-lookup-nhtsa-consent-notice")
    }

    /// 17 桁 VIN 入力欄とリアルタイム検証ガイドです。
    private var vinInputSection: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.md) {
                Text("garage.field.vin")
                    .font(DesignTypographyTokens.body)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .frame(width: 130, alignment: .leading)
                TextField("garage.spec_lookup.nhtsa.vin_placeholder", text: $vin)
                    .textFieldStyle(.roundedBorder)
                    .font(DesignTypographyTokens.body.monospaced().monospacedDigit())
                    .accessibilityIdentifier("macos-spec-lookup-nhtsa-vin-field")
            }
            validationFeedbackRow
        }
    }

    /// 17 桁・`I`/`O`/`Q` 除外の検証結果フィードバック行です。
    @ViewBuilder
    private var validationFeedbackRow: some View {
        if let key = VehicleSpecificationVINValidation.feedbackKey(for: validationStatus) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Image(systemName: feedbackIconName)
                    .foregroundStyle(feedbackColor)
                    .accessibilityHidden(true)
                Text(LocalizedStringKey(key))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(feedbackColor)
                if case let .invalidLength(count) = validationStatus {
                    Text(verbatim: "(\(count)/\(VehicleSpecificationVINValidation.requiredLength))")
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(feedbackColor)
                }
            }
            .padding(.leading, 142)
            .accessibilityIdentifier("macos-spec-lookup-nhtsa-vin-feedback")
        } else {
            Text("garage.spec_lookup.nhtsa.vin_rule_hint")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .padding(.leading, 142)
        }
    }

    /// 明示同意による NHTSA 照会ボタン行です。
    private var actionRow: some View {
        HStack {
            Spacer(minLength: 0)
            Button {
                send(.nhtsaVINLookupRequested(vin: vin, currentProfile: currentProfile))
            } label: {
                Label("garage.spec_lookup.nhtsa.lookup_action", systemImage: "network.badge.shield.half.filled")
            }
            .buttonStyle(.bordered)
            .tint(DesignColorTokens.accentCyan)
            .controlSize(.large)
            .disabled(!VehicleSpecificationVINValidation.isReadyForLookup(vin) || isBusy)
            .accessibilityIdentifier("macos-spec-lookup-nhtsa-search")
        }
    }

    /// 検証状態に応じた SF Symbols アイコン名を返します。
    private var feedbackIconName: String {
        switch validationStatus {
        case .valid:
            return "checkmark.circle.fill"
        case .invalidCharacters, .invalidLength:
            return "exclamationmark.circle.fill"
        case .empty:
            return "info.circle"
        }
    }

    /// 検証状態に応じたフィードバック表示色を返します。
    private var feedbackColor: Color {
        switch validationStatus {
        case .valid:
            return DesignColorTokens.connectedGreen
        case .invalidCharacters, .invalidLength:
            return DesignColorTokens.warningPeakOrange
        case .empty:
            return DesignColorTokens.textSecondary
        }
    }
}
#endif
