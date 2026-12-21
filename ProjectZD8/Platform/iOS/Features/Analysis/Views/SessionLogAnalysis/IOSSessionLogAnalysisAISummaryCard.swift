#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone の単一セッション解析概要に配置する Layer 1 決定論的観察プロファイル＋Layer 2 AI 性能サマリー＆時刻ジャンプカードです。
struct IOSSessionLogAnalysisAISummaryCard: View {
    /// 決定論的な 5 系統観察結果です。
    let observation: SessionTelemetryObservation?
    /// オンデバイス AI サマリーの生成段階です。
    let narrativePhase: SessionAnalysisNarrativePhase
    /// AI サマリーの生成または再試行を要求するアクションです。
    let onRequestNarrative: () -> Void
    /// イベント時刻と根拠 PID を指定してルートまたは推移へジャンプするアクションです。
    let onJumpToTimestamp: (Date, OBDPIDRequest?) -> Void
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale

    /// Layer 1 観察結果・Layer 2 AI サマリー・ワンタップ時刻ジャンプチップを描画します。
    ///
    /// 責務: AI 非対応や生成失敗時でも決定論的な走行タイプ・カバレッジ・イベント時刻ジャンプを常に利用可能に保ちます。
    var body: some View {
        let formatter = SessionLogAnalysisTextFormatter(locale: locale)
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            if let observation {
                observationSummarySection(observation, formatter: formatter)
                Divider()
            }
            narrativeSection
            if let observation {
                Divider()
                jumpChipsSection(observation: observation, formatter: formatter)
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard)
        .accessibilityIdentifier("ios-analysis-ai-summary-card")
    }

    /// カード上段の見出し・オンデバイスバッジ・生成/再試行ボタンです。
    private var headerRow: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.sm) {
            Label("analysis.ai_summary.title", systemImage: "sparkles")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            DesignStatusCapsuleBadge(
                titleKey: "analysis.ai_summary.badge.on_device",
                foregroundColor: DesignColorTokens.accentCyan,
                backgroundColor: DesignColorTokens.accentCyan.opacity(IOSVehicleConditionSummaryMetrics.badgeBackgroundOpacity)
            )
            Spacer(minLength: 0)
            narrativeActionControl
        }
    }

    /// 生成段階に応じた生成ボタン・再生成ボタン・読込インジケータです。
    @ViewBuilder
    private var narrativeActionControl: some View {
        switch narrativePhase {
        case .idle:
            if observation != nil {
                Button("analysis.ai_summary.action.generate", action: onRequestNarrative)
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .buttonStyle(.bordered)
                    .tint(DesignColorTokens.accentCyan)
                    .accessibilityIdentifier("ios-analysis-ai-generate")
            }
        case .generating:
            ProgressView()
                .controlSize(.small)
                .tint(DesignColorTokens.accentCyan)
        case .available:
            Button("analysis.ai_summary.action.retry", action: onRequestNarrative)
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .buttonStyle(.bordered)
                .tint(DesignColorTokens.accentCyan)
                .accessibilityIdentifier("ios-analysis-ai-retry")
        case let .unavailable(reason):
            if reason != .unsupportedHardware {
                Button("analysis.ai_summary.action.retry", action: onRequestNarrative)
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .buttonStyle(.bordered)
                    .tint(DesignColorTokens.accentCyan)
                    .accessibilityIdentifier("ios-analysis-ai-retry")
            }
        }
    }

    /// Layer 1 の決定論的観察プロファイル（走行タイプ・5 系統カバレッジ・値域外注記）です。
    ///
    /// 責務: 走行時間・距離・走行タイプ・PID 取得網羅率を等幅数字で透明に表示します。
    private func observationSummarySection(
        _ observation: SessionTelemetryObservation,
        formatter: SessionLogAnalysisTextFormatter
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text("analysis.observation.title")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            LazyVGrid(
                columns: [GridItem(.flexible()), GridItem(.flexible())],
                spacing: DesignSpacingTokens.sm
            ) {
                DesignKeyValueMetricTile(
                    titleKey: "analysis.observation.driving_type.label",
                    valueText: resolvedKey(observation.drivingType.localizationKey)
                )
                DesignKeyValueMetricTile(
                    titleKey: "analysis.observation.coverage.label",
                    valueText: formattedMessage(
                        key: "analysis.observation.coverage.pid_count",
                        arguments: [
                            .int(observation.coverage.observedPIDCount),
                            .int(observation.coverage.baselineExpectedPIDCount)
                        ]
                    ),
                    badgeKey: observation.coverage.status.localizationKey,
                    badgeColor: coverageColor(for: observation.coverage.status)
                )
            }
            observationMetadataRow(observation, formatter: formatter)
            if observation.excludedOutOfRangeCount > 0 {
                Text(
                    verbatim: formattedMessage(
                        key: "analysis.observation.out_of_range_note",
                        arguments: [.int(observation.excludedOutOfRangeCount)]
                    )
                )
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 観察プロファイル内の分数・距離の補助行です。
    ///
    /// 責務: 分単位のセッション長と算出距離（取得可時のみ）を等幅数字で並べます。
    private func observationMetadataRow(
        _ observation: SessionTelemetryObservation,
        formatter: SessionLogAnalysisTextFormatter
    ) -> some View {
        let minutes = max(0, Int((observation.durationSeconds / 60.0).rounded()))
        return HStack(spacing: DesignSpacingTokens.md) {
            Label {
                Text(
                    verbatim: formattedMessage(
                        key: "analysis.observation.duration_minutes",
                        arguments: [.int(minutes)]
                    )
                )
            } icon: {
                Image(systemName: "clock")
                    .foregroundStyle(DesignColorTokens.accentCyan)
            }
            .designNumericFont(DesignTypographyTokens.caption)
            .foregroundStyle(DesignColorTokens.textSecondary)
            if let distanceKm = observation.distanceKilometers, distanceKm.isFinite {
                let formattedKm = distanceKm.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
                Label {
                    Text(
                        verbatim: String(
                            format: resolvedKey("analysis.observation.distance_km"),
                            locale: locale,
                            formattedKm
                        )
                    )
                } icon: {
                    Image(systemName: "road.lanes")
                        .foregroundStyle(DesignColorTokens.accentCyan)
                }
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
    }

    /// Layer 2 オンデバイス AI サマリーの生成状態別表示です。
    @ViewBuilder
    private var narrativeSection: some View {
        switch narrativePhase {
        case .idle:
            EmptyView()
        case .generating:
            HStack(spacing: DesignSpacingTokens.sm) {
                ProgressView()
                    .tint(DesignColorTokens.accentCyan)
                Text("analysis.ai_summary.loading")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        case let .available(narrative):
            availableNarrativeView(narrative)
        case let .unavailable(reason):
            Text(LocalizedStringKey(reason.localizationKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 生成済み AI サマリー本文・走行観察・着眼点・免責注記です。
    ///
    /// 責務: 安全性検証を通過した構造化要約を読みやすい階層で提示します。
    private func availableNarrativeView(_ narrative: SessionAnalysisNarrative) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text(verbatim: narrative.headline)
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: narrative.summary)
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if !narrative.drivingBehaviorNote.isEmpty {
                narrativeDetailBlock(
                    titleKey: "analysis.ai_summary.section.behavior",
                    text: narrative.drivingBehaviorNote
                )
            }
            if !narrative.attentionViewpoints.isEmpty {
                viewpointsBlock(narrative.attentionViewpoints)
            }
            Text("analysis.ai_summary.disclaimer")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// AI サマリー内の走行特性観察ブロックです。
    private func narrativeDetailBlock(titleKey: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
            Text(verbatim: text)
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(DesignSpacingTokens.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            DesignColorTokens.backgroundSecondary,
            in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        )
    }

    /// AI サマリー内の確認観点箇条書きブロックです。
    private func viewpointsBlock(_ viewpoints: [String]) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text("analysis.ai_summary.section.viewpoints")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            ForEach(Array(viewpoints.enumerated()), id: \.offset) { _, point in
                HStack(alignment: .top, spacing: DesignSpacingTokens.xs) {
                    Image(systemName: "circle.fill")
                        .font(.system(size: 5))
                        .foregroundStyle(DesignColorTokens.accentCyan)
                        .padding(.top, 6)
                        .accessibilityHidden(true)
                    Text(verbatim: point)
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// Layer 1 注目イベント時刻へのワンタップジャンプチップ一覧です。
    ///
    /// 責務: 実測根拠時刻と値を持つチップを横スクロール可能に配置し、AI 提案補足があれば見出しへ添えます。
    private func jumpChipsSection(
        observation: SessionTelemetryObservation,
        formatter: SessionLogAnalysisTextFormatter
    ) -> some View {
        let suggestionsByID = jumpSuggestionsByEventID
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text("analysis.ai_summary.section.jump_chips")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            if observation.highlightEvents.isEmpty {
                Text("analysis.observation.highlight_events.empty")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DesignSpacingTokens.sm) {
                        ForEach(observation.highlightEvents) { event in
                            jumpChipButton(
                                event: event,
                                suggestion: suggestionsByID[event.id],
                                formatter: formatter
                            )
                        }
                    }
                }
            }
        }
    }

    /// 1 件の注目イベントに対応するワンタップ時刻ジャンプチップボタンです。
    private func jumpChipButton(
        event: SessionTelemetryHighlightEvent,
        suggestion: NarrativeJumpSuggestion?,
        formatter: SessionLogAnalysisTextFormatter
    ) -> some View {
        let accent = event.severity == .attentionPeak
            ? DesignColorTokens.warningPeakOrange
            : DesignColorTokens.accentCyan
        let timeText = event.observedAt.formatted(
            Date.FormatStyle(date: .omitted, time: .standard, locale: locale)
        )
        let titleText = suggestion?.title.isEmpty == false
            ? (suggestion?.title ?? "")
            : resolvedKey(event.eventKind.localizationKey)
        let valueText = formatter.measurementText(event.evidenceValue, unit: event.unit)
        let chipShape = DesignRadiusTokens.shape(DesignRadiusTokens.button)

        return Button {
            onJumpToTimestamp(event.observedAt, event.evidenceRequest)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: DesignSpacingTokens.xs) {
                    Image(systemName: event.severity == .attentionPeak ? "exclamationmark.triangle.fill" : "clock.arrow.circlepath")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accent)
                    Text(verbatim: titleText)
                        .font(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .lineLimit(1)
                }
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text(verbatim: timeText)
                    Text(verbatim: "·")
                    Text(verbatim: valueText)
                }
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            }
            .padding(.horizontal, DesignSpacingTokens.md)
            .padding(.vertical, DesignSpacingTokens.sm)
            .background(accent.opacity(IOSVehicleConditionSummaryMetrics.tintCardOpacity), in: chipShape)
            .overlay {
                chipShape.strokeBorder(accent.opacity(0.45), lineWidth: IOSVehicleConditionSummaryMetrics.hairlineWidth)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            String(
                format: resolvedKey("analysis.ai_summary.jump_chip.accessibility"),
                locale: locale,
                titleText,
                timeText
            )
        )
        .accessibilityIdentifier("ios-analysis-jump-\(event.id)")
    }

    /// AI サマリーが提供するイベント ID 別の補足提案マップです。
    private var jumpSuggestionsByEventID: [String: NarrativeJumpSuggestion] {
        guard case let .available(narrative) = narrativePhase else {
            return [:]
        }
        return Dictionary(
            narrative.jumpSuggestions.map { ($0.eventID, $0) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// カバレッジ状態に対応するアクセント色を返します。
    private func coverageColor(for status: CoverageStatus) -> Color {
        switch status {
        case .sufficient: DesignColorTokens.connectedGreen
        case .partial: DesignColorTokens.accentCyan
        case .insufficientData: DesignColorTokens.warningPeakOrange
        }
    }

    /// 単一ローカライズキーを現在ロケールで解決します。
    private func resolvedKey(_ key: String) -> String {
        VehicleConditionLocalizedMessage(key: key).resolve(locale: locale)
    }

    /// 書式付きローカライズメッセージを現在ロケールで解決します。
    private func formattedMessage(
        key: String,
        arguments: [VehicleConditionLocalizedMessage.Argument]
    ) -> String {
        VehicleConditionLocalizedMessage(key: key, arguments: arguments).resolve(locale: locale)
    }
}
#endif
