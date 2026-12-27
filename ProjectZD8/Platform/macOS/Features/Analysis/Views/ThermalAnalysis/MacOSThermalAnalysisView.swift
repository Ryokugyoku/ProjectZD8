#if os(macOS)
import SwiftUI

/// macOS 向け第 2 層「熱マネジメント解析（#14）」の詳細画面ルートビューです。
struct MacOSThermalAnalysisView: View {
    /// 解析ワークスペースの現在状態です。
    let state: AnalysisWorkspaceState
    /// 解析ワークスペース操作を送信するクロージャです。
    let send: (AnalysisWorkspaceAction) -> Void

    /// オイルしきい値編集シートの表示状態です。
    @State private var isThresholdSheetPresented = false

    /// 熱マネジメント詳細画面を初期化します。
    ///
    /// 責務: 共通ワークスペース状態と操作送出クロージャを受け取ります。
    /// - Parameters:
    ///   - state: 解析ワークスペース状態。
    ///   - send: 操作送出クロージャ。
    init(state: AnalysisWorkspaceState, send: @escaping (AnalysisWorkspaceAction) -> Void) {
        self.state = state
        self.send = send
    }

    /// スナップショットから構築した熱マネジメント表示データです。
    private var presentation: ThermalAnalysisPresentation? {
        ThermalAnalysisPresentation.build(from: state)
    }

    /// スナップショットから構築した熱マネジメント Tier 1 拡張・Tier 2 動的表示データです。
    private var extendedPresentation: ThermalExtendedAnalysisPresentation? {
        guard let snapshot = state.snapshot else { return nil }
        return ThermalExtendedAnalysisPresentation.build(from: snapshot)
    }

    /// しきい値構成・4 指標カード・熱系整備記録・ローカルドラフト編集シートを描画します。
    ///
    /// 責務: `01/5C` Capability 判定としきい値編集シートの状態隔離を維持して描画します。
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: MacOSAnalysisMetrics.sectionSpacing) {
                if let presentation {
                    loadedContent(presentation)
                } else {
                    emptySnapshotCard
                }
            }
            .padding(MacOSAnalysisMetrics.horizontalPadding)
            .frame(maxWidth: MacOSAnalysisMetrics.pageMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .background(DesignColorTokens.backgroundGrouped)
        .navigationTitle(Text(LocalizedStringKey("analysis.hub.system.thermalManagement.title")))
        .sheet(isPresented: $isThresholdSheetPresented) {
            if let config = presentation?.oilThresholdConfiguration {
                MacOSThermalAnalysisOilThresholdSheet(
                    configuration: config,
                    isSaving: state.isSavingPreferences,
                    failureKey: state.preferencesFailureKey,
                    onSave: { send(.oilThermalProfileUpdated($0)) },
                    onResetToAuto: { send(.oilThermalProfileUpdated(nil)) },
                    onDismissError: { send(.preferencesErrorDismissed) }
                )
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-thermal-analysis")
    }

    /// スナップショット構築済み状態の全セクションを配置します。
    @ViewBuilder
    private func loadedContent(_ model: ThermalAnalysisPresentation) -> some View {
        if let failureKey = model.oilThresholdConfiguration.preferencesFailureKey, !isThresholdSheetPresented {
            preferencesErrorBanner(key: failureKey)
        }

        MacOSThermalAnalysisThresholdCard(
            configuration: model.oilThresholdConfiguration,
            onEditThresholds: { isThresholdSheetPresented = true }
        )

        if model.oilThermalLoadSection.isVisible {
            MacOSThermalAnalysisOilLoadCard(
                section: model.oilThermalLoadSection,
                onEditThresholds: { isThresholdSheetPresented = true }
            )
        }
        if model.coldRunStressSection.isVisible {
            MacOSThermalAnalysisColdRunCard(section: model.coldRunStressSection)
        }
        if model.coolingRecoverySection.isVisible {
            MacOSThermalAnalysisCoolingRecoveryCard(section: model.coolingRecoverySection)
        }
        if model.cruiseCoolantSection.isVisible {
            MacOSThermalAnalysisCruiseCoolantCard(section: model.cruiseCoolantSection)
        }
        extendedSections(model)

        MacOSThermalAnalysisMaintenanceCard(section: model.maintenanceSection)
    }

    /// 拡張診断カード・Tier 2 動的テーブルおよびデータ不足案内を配置します。
    ///
    /// 責務: Tier 1 拡張 5 指標と残余 Tier 2 動的指標を描画し、全指標非表示時のみ案内カードを出します。
    @ViewBuilder
    private func extendedSections(_ model: ThermalAnalysisPresentation) -> some View {
        if let extendedPresentation {
            MacOSThermalAnalysisExtendedCard(presentation: extendedPresentation)
            if extendedPresentation.dynamicMetricsSection.isVisible {
                MacOSAnalysisDynamicMetricsCard(thermalSection: extendedPresentation.dynamicMetricsSection)
            }
        }
        if !model.hasAnyVisibleTelemetrySection && !(extendedPresentation?.hasAnyVisibleSection ?? false) {
            noTelemetryCard
        }
    }

    /// 解析設定保存失敗時のローカルエラーバナーです。
    private func preferencesErrorBanner(key: String) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(DesignColorTokens.destructiveRed)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(key))
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.destructiveRed)
            Spacer(minLength: 0)
            Button {
                send(.preferencesErrorDismissed)
            } label: {
                Image(systemName: "xmark")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(LocalizedStringKey("common.close")))
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            DesignColorTokens.destructiveRed.opacity(0.10),
            in: DesignRadiusTokens.shape(MacOSAnalysisMetrics.groupedCornerRadius)
        )
    }

    /// テレメトリ未対応時の案内カードです。
    private var noTelemetryCard: some View {
        DesignStatusNoticeRow(
            systemImage: "info.circle",
            iconColor: DesignColorTokens.textSecondary,
            titleKey: "analysis.hub.system.thermalManagement.title",
            messageKey: "analysis.hub.system.insufficient_data"
        )
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
    }

    /// スナップショット未生成時の空状態カードです。
    private var emptySnapshotCard: some View {
        ContentUnavailableView {
            Label(LocalizedStringKey("analysis.hub.system.thermalManagement.title"), systemImage: "thermometer.medium")
        } description: {
            Text(LocalizedStringKey("analysis.hub.system.insufficient_data"))
        }
        .frame(maxWidth: .infinity, minHeight: MacOSAnalysisMetrics.statusMinHeight)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
    }
}
#endif
