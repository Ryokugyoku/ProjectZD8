#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone で同一 `canonicalMetricKey` を共有する PID 候補のグループ行と採用元切替 UI を描画します。
struct IOSVehiclePIDSettingsCanonicalGroupRow: View {
    /// 重複候補を統合したグループモデルです。
    let group: VehiclePIDCanonicalMetricGroup
    /// 対象車両識別子です。`nil` 時は採用元切替を無効化します。
    let vehicleID: VehicleID?
    /// 車両管理操作の通知先です。
    let send: (VehicleManagementAction) -> Void

    /// グループ全体の収集 ON/OFF トグル・候補一覧メタデータ・採用元ピッカーを描画します。
    ///
    /// 責務: 2 候補時はセグメント、3 候補以上はメニューピッカーで採用元を切り替え、標準候補へ推奨バッジを付与します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            groupToggleHeader
            candidateMetadataList
            sourcePicker
        }
        .padding(.vertical, DesignSpacingTokens.xs)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-pid-group-\(group.canonicalMetricKey)")
    }

    /// グループ全体の収集有効状態を切り替えるトグル付き見出しです。
    private var groupToggleHeader: some View {
        Toggle(isOn: Binding(
            get: { group.isEnabled },
            set: { send(.pidMetricGroupCollectionChanged(canonicalMetricKey: group.canonicalMetricKey, isEnabled: $0)) }
        )) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(group.displayNameKey.map { LocalizedStringKey($0) } ?? "garage.pid_settings.unconfirmed")
                    .font(DesignTypographyTokens.body.weight(.medium))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                HStack(spacing: DesignSpacingTokens.sm) {
                    Text(VehiclePIDSelectionContent.servicePIDText(group.selectedRequest))
                        .designNumericFont(DesignTypographyTokens.caption.monospaced().weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    Text(group.isEnabled ? "garage.pid_settings.collecting" : "garage.pid_settings.paused")
                        .font(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(
                            group.isEnabled
                                ? DesignColorTokens.connectedGreen
                                : DesignColorTokens.textSecondary
                        )
                }
            }
        }
        .tint(DesignColorTokens.accentCyan)
        .accessibilityIdentifier("ios-pid-group-toggle-\(group.canonicalMetricKey)")
    }

    /// 各候補の 16 進識別子・標準推奨バッジ・実験バッジを一覧表示します。
    private var candidateMetadataList: some View {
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

    /// 1 候補分の識別子・推奨／実験／型式バッジのサマリー行です。
    ///
    /// 責務: 選択状態のマーク、推奨シアンバッジ、実験オレンジバッジ、車種型式バッジを整列表示します。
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
                    .scaleEffect(0.65)
                    .frame(width: 24, height: 24)
            }
        }
    }

    /// 候補数に応じてセグメントまたはメニューを切り替える採用元ピッカーです。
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
        if group.usesSegmentedPicker {
            Picker("garage.pid_settings.group.source_picker", selection: selectionBinding) {
                ForEach(group.candidates) { candidate in
                    candidatePickerLabel(for: candidate).tag(candidate.id)
                }
            }
            .pickerStyle(.segmented)
            .disabled(vehicleID == nil)
            .accessibilityIdentifier("ios-pid-group-segmented-\(group.canonicalMetricKey)")
        } else {
            Picker("garage.pid_settings.group.source_picker", selection: selectionBinding) {
                ForEach(group.candidates) { candidate in
                    candidatePickerLabel(for: candidate).tag(candidate.id)
                }
            }
            .pickerStyle(.menu)
            .tint(DesignColorTokens.accentCyan)
            .disabled(vehicleID == nil)
            .accessibilityIdentifier("ios-pid-group-menu-\(group.canonicalMetricKey)")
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
