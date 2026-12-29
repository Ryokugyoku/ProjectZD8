#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 診断シートの左ペイン（サービス別読取状態および検出故障コード一覧）です。
struct MacOSDiagnosticTroubleCodeListPane: View {
    /// 現在の DTC スキャン状態です。
    let scanState: DiagnosticTroubleCodeScanState
    /// 詳細ペインで表示中の選択コードです。
    let selectedCode: DiagnosticTroubleCode?
    /// コード行選択時の通知先です。
    let onSelectCode: (DiagnosticTroubleCode) -> Void

    /// サービス状態・検出コード一覧・0 件サマリをスクロール可能な左ペインとして描画します。
    ///
    /// 責務: スナップショットの有無に応じて、サービス別読取結果・コード一覧・空状態通知を整列します。
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                if let snapshot = scanState.snapshot {
                    MacOSDiagnosticTroubleCodeServiceStatusSection(snapshot: snapshot)
                    codesSection(snapshot: snapshot)
                } else {
                    noSnapshotPlaceholder
                }
            }
            .padding(DesignSpacingTokens.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(DesignColorTokens.backgroundGrouped)
        .accessibilityIdentifier("macos-dtc-list-pane")
    }

    /// 検出された故障コードの一覧または 0 件時の明示的サマリを構築します。
    ///
    /// 責務: `overallStatus` の判定に従って「確定 0 件」と「非応答・異常混在」を区別して表示します。
    private func codesSection(snapshot: DiagnosticTroubleCodeSnapshot) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey("telemetry.dtc.section.codes"))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            if snapshot.codes.isEmpty {
                emptySummaryBox(for: DiagnosticTroubleCodePresentation.overallStatus(for: snapshot))
            } else {
                LazyVStack(spacing: DesignSpacingTokens.sm) {
                    ForEach(Array(snapshot.codes.enumerated()), id: \.offset) { _, code in
                        MacOSDiagnosticTroubleCodeRow(
                            code: code,
                            isSelected: selectedCode == code,
                            onSelect: { onSelectCode(code) }
                        )
                    }
                }
            }
        }
    }

    /// 検出コード 0 件時のサマリ通知ボックスを返します。
    ///
    /// 責務: 全サービス確定 0 件と一部サービス非応答・否定応答を明確に分けて案内します。
    @ViewBuilder
    private func emptySummaryBox(for overall: DiagnosticTroubleCodePresentation.OverallStatus) -> some View {
        switch overall {
        case .confirmedZeroAllServices:
            DesignStatusNoticeBox(
                statusKey: DiagnosticTroubleCodePresentation.emptyConfirmedZeroKey,
                isWarning: false,
                statusAccessibilityIdentifier: "macos-dtc-empty-confirmed-zero"
            )
        case .noCodesWithIncompleteServices:
            DesignStatusNoticeBox(
                statusKey: DiagnosticTroubleCodePresentation.emptyWithAnomaliesKey,
                isWarning: true,
                statusAccessibilityIdentifier: "macos-dtc-empty-with-anomalies"
            )
        case .hasCodes:
            EmptyView()
        }
    }

    /// 初回スキャン中または初回失敗時（前回スナップショットなし）のプレースホルダーです。
    @ViewBuilder
    private var noSnapshotPlaceholder: some View {
        if scanState.isScanning {
            VStack(spacing: DesignSpacingTokens.md) {
                ProgressView()
                Text(LocalizedStringKey(DiagnosticTroubleCodePresentation.scanningMessageKey))
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, DesignSpacingTokens.xl)
        } else if let failureKey = scanState.failureKey {
            DesignStatusNoticeBox(
                statusKey: failureKey,
                isWarning: true,
                statusAccessibilityIdentifier: "macos-dtc-empty-failure"
            )
        }
    }
}
#endif
