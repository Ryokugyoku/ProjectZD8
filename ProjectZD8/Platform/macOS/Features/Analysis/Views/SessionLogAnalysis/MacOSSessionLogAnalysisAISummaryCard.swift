#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS の単一セッション解析「走行ログ分析 v2」で表示する AI 性能サマリー＆時刻ジャンプカードです。
///
/// Layer 1（決定論的 5 系統カバレッジ・走行タイプ・注目イベント）を常に表示し、
/// Layer 2（オンデバイス AI サマリー）は利用不可・失敗時もフォールバック理由を控えめに明示します。
struct MacOSSessionLogAnalysisAISummaryCard: View {
    /// Layer 1 で構築された決定論的セッション観察結果です。
    let observation: SessionTelemetryObservation?
    /// Layer 2 のオンデバイス AI サマリー生成段階です。
    let narrativePhase: SessionAnalysisNarrativePhase
    /// AI サマリー生成または再試行を要求します。
    let onRequestNarrative: () -> Void
    /// イベント時刻チップ押下時にルートまたは推移チャートへジャンプします。
    let onJumpToTimestamp: (Date, OBDPIDRequest?) -> Void
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// AI サマリーカードを描画します。
    ///
    /// 責務: Layer 1 観察概要・Layer 2 AI 要約・ワンタップ時刻ジャンプチップを 1 枚の Content Card に統合します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            if let observation {
                observationStrip(observation)
                hairlineDivider
            }
            narrativeSection
            if let observation {
                hairlineDivider
                jumpChipsSection(observation: observation)
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-analysis-ai-summary-card")
    }

    /// カード見出し・オンデバイス生成バッジ・生成/再試行ボタンの行です。
    private var headerRow: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.sm) {
            Label("analysis.ai_summary.title", systemImage: "sparkles")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            DesignStatusCapsuleBadge(
                titleKey: "analysis.ai_summary.badge.on_device",
                systemImage: "cpu",
                foregroundColor: DesignColorTokens.accentCyan,
                backgroundColor: DesignColorTokens.accentCyan.opacity(0.14)
            )

            Spacer(minLength: DesignSpacingTokens.sm)
            actionControl
        }
    }

    /// 現在の生成段階に応じた生成または再試行ボタンを表示します。
    @ViewBuilder
    private var actionControl: some View {
        switch narrativePhase {
        case .idle:
            if observation != nil {
                Button("analysis.ai_summary.action.generate", action: onRequestNarrative)
                    .buttonStyle(.bordered)
                    .tint(DesignColorTokens.accentCyan)
                    .accessibilityIdentifier("macos-analysis-ai-generate")
            }
        case .generating:
            ProgressView()
                .controlSize(.small)
        case .available:
            Button("analysis.ai_summary.action.retry", action: onRequestNarrative)
                .buttonStyle(.bordered)
                .tint(DesignColorTokens.accentCyan)
                .accessibilityIdentifier("macos-analysis-ai-retry")
        case let .unavailable(reason):
            if reason != .unsupportedHardware {
                Button("analysis.ai_summary.action.retry", action: onRequestNarrative)
                    .buttonStyle(.bordered)
                    .tint(DesignColorTokens.accentCyan)
                    .accessibilityIdentifier("macos-analysis-ai-retry")
            }
        }
    }

    /// Layer 1 の決定論的観察（走行タイプ・所要時間/距離・5 系統 PID カバレッジ）を描画します。
    ///
    /// 責務: AI の有無に依存せず常に利用可能な観察プロファイルとカバレッジを表示します。
    private func observationStrip(_ observation: SessionTelemetryObservation) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 180), spacing: DesignSpacingTokens.sm)],
                spacing: DesignSpacingTokens.sm
            ) {
                DesignKeyValueMetricTile(
                    titleKey: "analysis.observation.driving_type.label",
                    valueText: localizedString(forKey: observation.drivingType.localizationKey)
                )
                DesignKeyValueMetricTile(
                    titleKey: "analysis.observation.coverage.label",
                    valueText: localizedMessage(
                        "analysis.observation.coverage.pid_count",
                        arguments: [.int(observation.coverage.observedPIDCount), .int(observation.coverage.baselineExpectedPIDCount)]
                    ),
                    badgeKey: observation.coverage.status.localizationKey,
                    badgeColor: coverageColor(for: observation.coverage.status)
                )
                durationAndDistanceTile(observation)
            }
            systemCoverageRow(observation.coverage.systemCoverages)
            if observation.excludedOutOfRangeCount > 0 {
                Text(verbatim: localizedMessage("analysis.observation.out_of_range_note", arguments: [.int(observation.excludedOutOfRangeCount)]))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
    }

    /// 走行時間（分）と距離（km）の補助タイルを構築します。
    ///
    /// 責務: セッション継続時間と取得済み距離を等幅数字タイルとして整形します。
    private func durationAndDistanceTile(_ observation: SessionTelemetryObservation) -> some View {
        let minutes = Int((max(0, observation.durationSeconds) / 60.0).rounded())
        let durationText = localizedMessage("analysis.observation.duration_minutes", arguments: [.int(minutes)])
        let valueText: String
        if let distance = observation.distanceKilometers, distance.isFinite {
            let distanceText = localizedMessage("analysis.observation.distance_km", arguments: [.double(distance, fractionDigits: 1)])
            valueText = "\(durationText) · \(distanceText)"
        } else {
            valueText = durationText
        }
        return DesignKeyValueMetricTile(
            titleKey: "analysis.overview.session_duration",
            valueText: valueText
        )
    }

    /// 5 系統別の PID カバレッジを横並びミニバッジ列として表示します。
    ///
    /// 責務: 未取得系統も含めて 5 系統の取得件数を透明に表示します。
    private func systemCoverageRow(_ coverages: [SystemTelemetryCoverage]) -> some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 165), spacing: DesignSpacingTokens.xs)],
            alignment: .leading,
            spacing: DesignSpacingTokens.xs
        ) {
            ForEach(coverages) { item in
                HStack(spacing: DesignSpacingTokens.xs) {
                    Circle()
                        .fill(coverageColor(for: item.status))
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                    Text(LocalizedStringKey(item.system.titleKey))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Text(verbatim: "\(item.observedPIDCount)/\(item.baselineExpectedPIDCount)")
                        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                }
                .padding(.horizontal, DesignSpacingTokens.sm)
                .padding(.vertical, DesignSpacingTokens.xs)
                .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.sm))
            }
        }
    }

    /// Layer 2 の AI 性能サマリー本文・着眼点・フォールバックフッターを描画します。
    @ViewBuilder
    private var narrativeSection: some View {
        switch narrativePhase {
        case .idle:
            Text("analysis.ai_summary.disclaimer")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        case .generating:
            HStack(spacing: DesignSpacingTokens.sm) {
                ProgressView()
                    .controlSize(.small)
                Text("analysis.ai_summary.loading")
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        case let .available(narrative):
            availableNarrativeBody(narrative)
        case let .unavailable(reason):
            unavailableNarrativeFooter(reason)
        }
    }

    /// 生成成功した AI サマリーの見出し・本文・走行特性・着眼点・注意文を描画します。
    ///
    /// 責務: 構造化 AI サマリーを可読性の高い情報階層で表示します。
    private func availableNarrativeBody(_ narrative: SessionAnalysisNarrative) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text(verbatim: narrative.headline)
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: narrative.summary)
                .font(DesignTypographyTokens.body)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text("analysis.ai_summary.section.behavior")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Text(verbatim: narrative.drivingBehaviorNote)
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !narrative.attentionViewpoints.isEmpty {
                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    Text("analysis.ai_summary.section.viewpoints")
                        .font(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    ForEach(Array(narrative.attentionViewpoints.enumerated()), id: \.offset) { _, point in
                        HStack(alignment: .top, spacing: DesignSpacingTokens.xs) {
                            Text(verbatim: "•")
                                .foregroundStyle(DesignColorTokens.accentCyan)
                            Text(verbatim: point)
                                .font(DesignTypographyTokens.subheadline)
                                .foregroundStyle(DesignColorTokens.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            Text("analysis.ai_summary.disclaimer")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)
        }
    }

    /// AI サマリー利用不可時の控えめなフォールバックフッターを描画します。
    ///
    /// 責務: 非対応・無効・未準備・失敗理由を透明に示し、Layer 1 の時刻ジャンプ継続利用を案内します。
    private func unavailableNarrativeFooter(_ reason: SessionAnalysisNarrativeUnavailableReason) -> some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.sm) {
            Image(systemName: "info.circle")
                .foregroundStyle(DesignColorTokens.textSecondary)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(reason.localizationKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// ワンタップ時刻ジャンプチップ一覧（Layer 1 イベント時刻＋AI 提案補足）を描画します。
    ///
    /// 責務: 実測時刻と根拠 PID を持つ各イベントをワンタップでルート/推移へ同期するチップとして配置します。
    private func jumpChipsSection(observation: SessionTelemetryObservation) -> some View {
        let suggestionsByID = jumpSuggestionMap()
        let formatter = SessionLogAnalysisTextFormatter(locale: locale)
        let readoutFormatter = RouteAnalysisCursorReadoutFormatter(locale: locale)

        return VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text("analysis.ai_summary.section.jump_chips")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)

            if observation.highlightEvents.isEmpty {
                Text("analysis.observation.highlight_events.empty")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 220), spacing: DesignSpacingTokens.sm)],
                    alignment: .leading,
                    spacing: DesignSpacingTokens.sm
                ) {
                    ForEach(observation.highlightEvents) { event in
                        jumpChipButton(
                            event: event,
                            suggestion: suggestionsByID[event.id],
                            formatter: formatter,
                            readoutFormatter: readoutFormatter
                        )
                    }
                }
            }
        }
    }

    /// 1 件の注目イベントに対応するワンタップ時刻ジャンプチップボタンを生成します。
    ///
    /// 責務: ピーク注意色・等幅数値・実測時刻・アクセシビリティ説明付きボタンを構成します。
    private func jumpChipButton(
        event: SessionTelemetryHighlightEvent,
        suggestion: NarrativeJumpSuggestion?,
        formatter: SessionLogAnalysisTextFormatter,
        readoutFormatter: RouteAnalysisCursorReadoutFormatter
    ) -> some View {
        let accent = event.severity == .attentionPeak ? DesignColorTokens.warningPeakOrange : DesignColorTokens.accentCyan
        let timeText = readoutFormatter.timeText(for: event.observedAt)
        let eventTitle = localizedString(forKey: event.eventKind.localizationKey)
        let accessibilityText = jumpChipAccessibilityLabel(title: eventTitle, timeText: timeText)

        return Button {
            onJumpToTimestamp(event.observedAt, event.evidenceRequest)
        } label: {
            HStack(spacing: DesignSpacingTokens.sm) {
                Image(systemName: event.severity == .attentionPeak ? "exclamationmark.triangle.fill" : "scope")
                    .foregroundStyle(accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(event.eventKind.localizationKey))
                        .font(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .lineLimit(1)
                    HStack(spacing: DesignSpacingTokens.xs) {
                        Text(verbatim: formatter.measurementText(event.evidenceValue, unit: event.unit))
                            .foregroundStyle(accent)
                        Text(verbatim: "·")
                            .foregroundStyle(DesignColorTokens.textTertiary)
                        Text(verbatim: timeText)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                    }
                    .designNumericFont(DesignTypographyTokens.caption)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right.circle")
                    .foregroundStyle(DesignColorTokens.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, DesignSpacingTokens.md)
            .padding(.vertical, DesignSpacingTokens.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .designSurface(.controlGlass(cornerRadius: DesignRadiusTokens.button, tint: accent))
        .help(suggestion?.detail ?? "")
        .accessibilityLabel(Text(verbatim: accessibilityText))
        .accessibilityIdentifier("macos-analysis-jump-chip-\(event.id)")
    }

    /// AI 要約が利用可能な場合にイベント ID 別の補足提案マップを返します。
    private func jumpSuggestionMap() -> [String: NarrativeJumpSuggestion] {
        guard case let .available(narrative) = narrativePhase else {
            return [:]
        }
        return Dictionary(narrative.jumpSuggestions.map { ($0.eventID, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// カバレッジ状態に対応するセマンティックカラーを返します。
    private func coverageColor(for status: CoverageStatus) -> Color {
        switch status {
        case .sufficient: DesignColorTokens.connectedGreen
        case .partial: DesignColorTokens.accentCyan
        case .insufficientData: DesignColorTokens.warningPeakOrange
        }
    }

    /// `VehicleConditionLocalizedMessage` を経由して書式付き文言を解決します。
    private func localizedMessage(_ key: String, arguments: [VehicleConditionLocalizedMessage.Argument]) -> String {
        VehicleConditionLocalizedMessage(key: key, arguments: arguments).resolve(locale: locale)
    }

    /// 引数なしローカライズキーを文字列へ解決します。
    private func localizedString(forKey key: String) -> String {
        VehicleConditionLocalizedMessage(key: key).resolve(locale: locale)
    }

    /// 時刻ジャンプチップ用のアクセシビリティ読み上げ文言を組み立てます。
    private func jumpChipAccessibilityLabel(title: String, timeText: String) -> String {
        let format = VehicleConditionLocalizedMessage(key: "analysis.ai_summary.jump_chip.accessibility").resolve(locale: locale)
        return String(format: format, locale: locale, title, timeText)
    }

    /// セクション間の 1pt ヘアライン区切り線です。
    private var hairlineDivider: some View {
        Rectangle()
            .fill(DesignColorTokens.separatorSubtle)
            .frame(height: 1)
    }
}
#endif
