#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 向け第 2 層「エンジン解析（#13）」の詳細画面ルートビューです。
struct MacOSEngineAnalysisView: View {
    /// 解析ワークスペースの現在状態です。
    let state: AnalysisWorkspaceState
    /// 解析ワークスペース操作を送信するクロージャです。
    let send: (AnalysisWorkspaceAction) -> Void

    /// エンジン詳細画面を初期化します。
    ///
    /// 責務: 共通ワークスペース状態と操作送出クロージャを受け取ります。
    /// - Parameters:
    ///   - state: 解析ワークスペース状態。
    ///   - send: 操作送出クロージャ。
    init(state: AnalysisWorkspaceState, send: @escaping (AnalysisWorkspaceAction) -> Void) {
        self.state = state
        self.send = send
    }

    /// スナップショット存在時に構築したエンジン解析表示データです。
    private var presentation: EngineAnalysisPresentation? {
        guard let snapshot = state.snapshot else { return nil }
        return EngineAnalysisPresentation.build(from: snapshot, vehicleProfile: state.vehicleProfile)
    }

    /// スナップショット存在時に構築したエンジン Tier 1 拡張・Tier 2 動的表示データです。
    private var extendedPresentation: EngineExtendedAnalysisPresentation? {
        guard let snapshot = state.snapshot else { return nil }
        return EngineExtendedAnalysisPresentation.build(from: snapshot)
    }

    /// Capability 駆動でエンジン 5 指標とエンジン系整備記録を描画します。
    ///
    /// 責務: 未対応 PID や未入力エンジン型式を隠し、取得済み領域のみをカード配置します。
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
        .navigationTitle(Text(LocalizedStringKey("analysis.hub.system.engine.title")))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-engine-analysis")
    }

    /// スナップショット構築済み状態の全セクションを配置します。
    @ViewBuilder
    private func loadedContent(_ model: EngineAnalysisPresentation) -> some View {
        headerCard(model)

        if model.ltftSection.isVisible {
            let ltftRaw = state.snapshot?.engineCombustion.ltftAirDensity
            MacOSEngineAnalysisLTFTCard(
                section: model.ltftSection,
                rawLTFTPercent: ltftRaw?.rawLTFTPercent,
                weatherCorrectionPercent: ltftRaw?.weatherCorrectionPercent,
                correctedLTFTDeviationPercent: ltftRaw?.correctedLTFTDeviationPercent,
                onToggleWeatherCorrection: { send(.weatherCorrectionToggled($0)) }
            )
        }
        if model.warmIdleSection.isVisible {
            MacOSEngineAnalysisWarmIdleCard(section: model.warmIdleSection)
        }
        if model.decelerationVacuumSection.isVisible {
            MacOSEngineAnalysisDecelVacuumCard(section: model.decelerationVacuumSection)
        }
        if model.ignitionMarginSection.isVisible {
            MacOSEngineAnalysisIgnitionMarginCard(section: model.ignitionMarginSection)
        }
        if model.oxygenSensorSection.isVisible {
            MacOSEngineAnalysisOxygenCard(section: model.oxygenSensorSection)
        }
        if let extendedPresentation {
            MacOSEngineAnalysisExtendedCard(presentation: extendedPresentation)
            if extendedPresentation.dynamicMetricsSection.isVisible {
                MacOSAnalysisDynamicMetricsCard(engineSection: extendedPresentation.dynamicMetricsSection)
            }
        }
        if !model.hasAnyVisibleTelemetrySection && !(extendedPresentation?.hasAnyVisibleSection ?? false) {
            noTelemetryCard
        }

        MacOSEngineAnalysisMaintenanceCard(section: model.maintenanceSection)
    }

    /// 車両名・任意エンジン型式・対象セッション数を表示する上部ヘッダーです。
    private func headerCard(_ model: EngineAnalysisPresentation) -> some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.md) {
            Image(systemName: AnalysisHubPresentation.symbolName(for: .engine))
                .font(DesignTypographyTokens.screenTitle)
                .foregroundStyle(DesignColorTokens.accentCyan)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                HStack(spacing: DesignSpacingTokens.sm) {
                    Text(verbatim: model.vehicleName)
                        .font(DesignTypographyTokens.sectionTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    if model.shouldShowEngineModel, let engineModel = model.engineModelDisplay {
                        Text(verbatim: engineModel)
                            .font(DesignTypographyTokens.caption.weight(.semibold))
                            .foregroundStyle(DesignColorTokens.accentCyan)
                            .padding(.horizontal, DesignSpacingTokens.sm)
                            .padding(.vertical, 2)
                            .background(DesignColorTokens.accentCyan.opacity(0.14), in: Capsule())
                    }
                }
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey("analysis.detail.analyzed_sessions"))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    Text(verbatim: "\(model.analyzedSessionCount)")
                        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
    }

    /// テレメトリ PID 未対応・データ不在時の案内カードです。
    private var noTelemetryCard: some View {
        DesignStatusNoticeRow(
            systemImage: "info.circle",
            iconColor: DesignColorTokens.textSecondary,
            titleKey: "analysis.hub.system.engine.title",
            messageKey: "analysis.hub.system.insufficient_data"
        )
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
    }

    /// スナップショット未生成時の空状態カードです。
    private var emptySnapshotCard: some View {
        ContentUnavailableView {
            Label(LocalizedStringKey("analysis.hub.system.engine.title"), systemImage: "engine.combustion")
        } description: {
            Text(LocalizedStringKey("analysis.hub.system.insufficient_data"))
        }
        .frame(maxWidth: .infinity, minHeight: MacOSAnalysisMetrics.statusMinHeight)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
    }
}
#endif
