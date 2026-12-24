#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS で同一 `canonicalMetricKey` を共有する PID 候補のグループ行と採用元切替 UI を描画します。
struct MacOSVehiclePIDSettingsCanonicalGroupRow: View {
    /// 重複候補を統合したグループモデルです。
    let group: VehiclePIDCanonicalMetricGroup
    /// 対象車両識別子です。`nil` 時は採用元切替を無効化します。
    let vehicleID: VehicleID?
    /// 車両管理操作の通知先です。
    let send: (VehicleManagementAction) -> Void

    /// グループ収集トグル、候補の推奨／実験バッジ付き明細、採用元ピッカーを描画します。
    ///
    /// 責務: 2 候補時はセグメント、3 候補以上はメニューピッカーで採用元を切り替え、標準候補へ推奨バッジを表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            groupToggleHeader
            candidateMetadataBox
            sourcePicker
        }
        .padding(.vertical, DesignSpacingTokens.xs)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-pid-group-\(group.canonicalMetricKey)")
    }

    /// グループ全体の収集 ON/OFF を切り替えるトグル見出し行です。
    private var groupToggleHeader: some View {
        Toggle(isOn: Binding(
            get: { group.isEnabled },
            set: { send(.pidMetricGroupCollectionChanged(canonicalMetricKey: group.canonicalMetricKey, isEnabled: $0)) }
        )) {
            HStack(spacing: DesignSpacingTokens.md) {
                Image(systemName: group.isEnabled ? "waveform.path.ecg" : "pause.circle")
                    .foregroundStyle(
                        group.isEnabled ? DesignColorTokens.connectedGreen : DesignColorTokens.textSecondary
                    )
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(group.displayNameKey.map { LocalizedStringKey($0) } ?? "garage.pid_settings.unconfirmed")
                        .font(DesignTypographyTokens.body.weight(.medium))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    Text(VehiclePIDSelectionContent.servicePIDText(group.selectedRequest))
                        .designNumericFont(DesignTypographyTokens.caption.monospaced().weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                Spacer()
                Text(group.isEnabled ? "garage.pid_settings.collecting" : "garage.pid_settings.paused")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(
                        group.isEnabled ? DesignColorTokens.connectedGreen : DesignColorTokens.textSecondary
                    )
            }
        }
        .tint(DesignColorTokens.accentCyan)
        .accessibilityIdentifier("macos-pid-group-toggle-\(group.canonicalMetricKey)")
    }

    /// 重複候補ごとの 16 進識別子・推奨／実験／車種バッジ一覧ボックスです。
    private var candidateMetadataBox: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            ForEach(group.candidates) { candidate in
                candidateSummaryRow(candidate)
            }
        }
        .padding(DesignSpacingTokens.sm)
        .background(
            DesignColorTokens.backgroundGrouped,
            in: DesignRadiusTokens.shape(DesignRadiusTokens.sm)
        )
    }

    /// 1 候補分の採用状態・識別子・推奨シアンバッジ・実験オレンジバッジの行です。
    ///
    /// 責務: 選択中マーク、推奨バッジ、実験バッジ、型式バッジを整列表示します。
    private func candidateSummaryRow(_ candidate: VehiclePIDCanonicalMetricGroup.Candidate) -> some View {
        let isSelected = candidate.id == group.selectedRequest
        return HStack(spacing: DesignSpacingTokens.xs) {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(isSelected ? DesignColorTokens.accentCyan : DesignColorTokens.textTertiary)
                .accessibilityHidden(true)
            Text(VehiclePIDSelectionContent.servicePIDText(candidate.id))
                .designNumericFont(DesignTypographyTokens.caption.monospaced())
                .foregroundStyle(isSelected ? DesignColorTokens.textPrimary : DesignColorTokens.textSecondary)
            if candidate.isRecommended {
                DesignStatusCapsuleBadge(
                    titleKey: "garage.pid_settings.badge.recommended",
                    foregroundColor: DesignColorTokens.accentCyan,
                    backgroundColor: DesignColorTokens.accentCyan.opacity(0.14)
                )
            }
            if candidate.item.verificationStatus == .experimental {
                DesignStatusCapsuleBadge(
                    titleKey: "garage.pid_settings.badge.experimental",
                    foregroundColor: DesignColorTokens.warningPeakOrange,
                    backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.16)
                )
            }
            Spacer(minLength: 0)
            if let modelCode = candidate.item.vehicleModelCode {
                VehicleModelBadge(modelCode: modelCode)
                    .scaleEffect(0.68)
                    .frame(width: 26, height: 26)
            }
        }
    }

    /// 候補数に応じてセグメントまたはメニューで採用元を切り替えるピッカーです。
    @ViewBuilder
    private var sourcePicker: some View {
        let selectionBinding = Binding<OBDPIDRequest>(
            get: { group.selectedRequest },
            set: { newRequest in
                guard let vehicleID, newRequest != group.selectedRequest else { return }
                send(.selectPIDMetricPreference(
                    vehicleID: vehicleID,
                    canonicalMetricKey: group.canonicalMetricKey,
                    request: newRequest
                ))
            }
        )
        HStack(spacing: DesignSpacingTokens.sm) {
            Text("garage.pid_settings.group.source_picker")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            if group.usesSegmentedPicker {
                Picker("garage.pid_settings.group.source_picker", selection: selectionBinding) {
                    ForEach(group.candidates) { candidate in
                        candidatePickerLabel(for: candidate).tag(candidate.id)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(vehicleID == nil)
                .accessibilityIdentifier("macos-pid-group-segmented-\(group.canonicalMetricKey)")
            } else {
                Picker("garage.pid_settings.group.source_picker", selection: selectionBinding) {
                    ForEach(group.candidates) { candidate in
                        candidatePickerLabel(for: candidate).tag(candidate.id)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .disabled(vehicleID == nil)
                .accessibilityIdentifier("macos-pid-group-menu-\(group.canonicalMetricKey)")
            }
        }
    }

    /// ピッカー選択肢用のローカライズ済みテキストラベルを構築します。
    ///
    /// 責務: View 内で `String(localized:)` を直呼びせず `LocalizedStringKey` 経由でラベルを生成します。
    @ViewBuilder
    private func candidatePickerLabel(for candidate: VehiclePIDCanonicalMetricGroup.Candidate) -> some View {
        switch VehiclePIDSettingsPresentation.candidateLabel(for: candidate) {
        case let .standard(code):
            Text("garage.pid_settings.candidate.standard \(code)")
        case let .vehicleSpecific(modelCode, code):
            Text("garage.pid_settings.candidate.vehicle_specific \(modelCode) \(code)")
        }
    }
}
#endif
