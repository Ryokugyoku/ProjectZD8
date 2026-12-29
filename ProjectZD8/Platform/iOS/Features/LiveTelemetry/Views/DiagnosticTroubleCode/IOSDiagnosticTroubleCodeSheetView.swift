#if os(iOS)
import SwiftUI
import ZD8Domain

/// iOS 故障コード（DTC）単発読取＆フリーズフレーム詳細シートのルートビューです。
struct IOSDiagnosticTroubleCodeSheetView: View {
    /// 現在の DTC スキャン状態です。
    let scanState: DiagnosticTroubleCodeScanState
    /// 再読取操作を通知するクロージャです。
    let onRescan: () -> Void
    /// 実行中スキャンのキャンセル操作を通知するクロージャです。
    let onCancelScan: () -> Void
    /// シート閉鎖操作を通知するクロージャです。
    let onClose: () -> Void

    /// タップ展開中の故障コード行識別子です。
    @State private var expandedCodeID: String?
    /// 「視差効果を減らす」アクセシビリティ設定です。
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Apple HIG `.insetGrouped` リストで構成された故障コード診断シートを描画します。
    ///
    /// 責務: 進行中インライン表示・失敗バナー・サービス状態・コード一覧・常時免責注記を配置します。
    var body: some View {
        NavigationStack {
            List {
                if scanState.isScanning {
                    scanningSection
                }
                if let failureKey = scanState.failureKey {
                    failureSection(failureKey: failureKey)
                }
                if let snapshot = scanState.snapshot {
                    IOSDiagnosticTroubleCodeServiceStatusSection(snapshot: snapshot)
                    codesSection(snapshot: snapshot)
                }
                noticeSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle(LocalizedStringKey(DiagnosticTroubleCodePresentation.sheetTitleKey))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(LocalizedStringKey("telemetry.dtc.button.close"), action: onClose)
                        .accessibilityIdentifier("ios-dtc-close-button")
                }
                ToolbarItem(placement: .primaryAction) {
                    primaryToolbarButton
                }
            }
            .accessibilityIdentifier("ios-dtc-sheet")
        }
    }

    /// ツールバー右上に配置する操作ボタン（実行中は中止、それ以外は再読取）です。
    @ViewBuilder
    private var primaryToolbarButton: some View {
        if scanState.isScanning {
            Button(LocalizedStringKey(DiagnosticTroubleCodePresentation.cancelButtonTitleKey), action: onCancelScan)
                .tint(DesignColorTokens.warningPeakOrange)
                .accessibilityIdentifier("ios-dtc-cancel-button")
        } else {
            Button(action: onRescan) {
                Label(
                    LocalizedStringKey(DiagnosticTroubleCodePresentation.rescanButtonTitleKey),
                    systemImage: "arrow.clockwise"
                )
            }
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("ios-dtc-rescan-button")
        }
    }

    /// 再読取中に前回スナップショットを保持したまま表示する上部インライン進捗セクションです。
    private var scanningSection: some View {
        Section {
            HStack(spacing: DesignSpacingTokens.md) {
                ProgressView()
                    .tint(DesignColorTokens.accentCyan)
                Text(LocalizedStringKey(DiagnosticTroubleCodePresentation.scanningMessageKey))
                    .font(DesignTypographyTokens.subheadline.weight(.medium))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: DesignSpacingTokens.xs)
                Button(LocalizedStringKey(DiagnosticTroubleCodePresentation.cancelButtonTitleKey), action: onCancelScan)
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .tint(DesignColorTokens.warningPeakOrange)
                    .buttonStyle(.bordered)
            }
            .padding(.vertical, DesignSpacingTokens.xs)
            .accessibilityIdentifier("ios-dtc-scanning-banner")
        }
    }

    /// 通信失敗・回復中拒否等のエラーをシート内で明示するセクションです。
    ///
    /// 責務: エラー発生時に前回結果を維持したまま失敗理由と再読取導線を提示します。
    /// - Parameter failureKey: 失敗内容を表すローカライズキー。
    /// - Returns: エラー警告セクション。
    private func failureSection(failureKey: String) -> some View {
        Section {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
                HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
                    Image(systemName: "exclamationmark.octagon.fill")
                        .foregroundStyle(DesignColorTokens.destructiveRed)
                        .accessibilityHidden(true)
                    Text(LocalizedStringKey(failureKey))
                        .font(DesignTypographyTokens.subheadline)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !scanState.isScanning {
                    Button(action: onRescan) {
                        Label(
                            LocalizedStringKey(DiagnosticTroubleCodePresentation.rescanButtonTitleKey),
                            systemImage: "arrow.clockwise"
                        )
                    }
                    .font(DesignTypographyTokens.footnote.weight(.semibold))
                    .tint(DesignColorTokens.accentCyan)
                }
            }
            .padding(.vertical, DesignSpacingTokens.xs)
            .accessibilityIdentifier("ios-dtc-failure-banner")
        }
    }

    /// 検出された故障コード一覧、または 0 件時の確定応答／異常混在サマリセクションです。
    ///
    /// 責務: 検出コードをタップ展開行として並べ、0 件時も `NO DATA`/負応答混在を「異常なし」に丸め込みません。
    /// - Parameter snapshot: 表示対象のスナップショット。
    /// - Returns: コード一覧または空状態サマリセクション。
    private func codesSection(snapshot: DiagnosticTroubleCodeSnapshot) -> some View {
        Section(LocalizedStringKey("telemetry.dtc.section.codes")) {
            if snapshot.codes.isEmpty {
                emptyCodesContent(for: DiagnosticTroubleCodePresentation.overallStatus(for: snapshot))
            } else {
                ForEach(Array(snapshot.codes.enumerated()), id: \.offset) { index, code in
                    let itemID = codeRowIdentifier(index: index, code: code)
                    IOSDiagnosticTroubleCodeRow(
                        code: code,
                        freezeFrame: snapshot.freezeFrame,
                        isExpanded: expandedCodeID == itemID,
                        onToggle: { toggleExpansion(for: itemID) }
                    )
                }
            }
        }
    }

    /// 故障コード 0 件時の確定応答または異常混在警告を描画します。
    ///
    /// 責務: 全サービス確定 0 件時のみ緑チェックを示し、未応答やエラー混在時は警告ボックスで注意喚起します。
    /// - Parameter status: スキャン全体の集約状態。
    /// - Returns: 空状態表示ビュー。
    @ViewBuilder
    private func emptyCodesContent(for status: DiagnosticTroubleCodePresentation.OverallStatus) -> some View {
        switch status {
        case .confirmedZeroAllServices:
            Label {
                Text(LocalizedStringKey(DiagnosticTroubleCodePresentation.emptyConfirmedZeroKey))
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(DesignColorTokens.connectedGreen)
            }
            .padding(.vertical, DesignSpacingTokens.xs)
            .accessibilityIdentifier("ios-dtc-empty-confirmed-zero")
        case .noCodesWithIncompleteServices, .hasCodes:
            DesignStatusNoticeBox(
                statusKey: DiagnosticTroubleCodePresentation.emptyWithAnomaliesKey,
                isWarning: true,
                statusAccessibilityIdentifier: "ios-dtc-empty-with-anomalies"
            )
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
    }

    /// 読取専用方針（Service 04 非搭載）と免責注記を常時表示するセクションです。
    private var noticeSection: some View {
        Section {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
                Label {
                    Text(LocalizedStringKey(DiagnosticTroubleCodePresentation.readOnlyNoticeKey))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "lock.shield")
                        .foregroundStyle(DesignColorTokens.accentCyan)
                }
                Label {
                    Text(LocalizedStringKey(DiagnosticTroubleCodePresentation.disclaimerKey))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "info.circle")
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
            .padding(.vertical, DesignSpacingTokens.xs)
            .accessibilityIdentifier("ios-dtc-disclaimer-section")
        }
    }

    /// 故障コード行の一意識別子を生成します。
    ///
    /// 責務: 複数 ECU で同一コードが検出された場合でも展開状態が衝突しない識別子を返します。
    /// - Parameters:
    ///   - index: 配列上のインデックス。
    ///   - code: 対象の故障コード。
    /// - Returns: 一意な行識別子文字列。
    private func codeRowIdentifier(index: Int, code: DiagnosticTroubleCode) -> String {
        "\(index)-\(code.kind.rawValue)-\(code.code)-\(code.ecuCanID ?? 0)"
    }

    /// 指定した故障コード行の展開状態を切り替えます。
    ///
    /// 責務: `accessibilityReduceMotion` に配慮しつつタップ展開トグルを実行します。
    /// - Parameter itemID: 展開対象行の一意識別子。
    private func toggleExpansion(for itemID: String) {
        let nextValue: String? = (expandedCodeID == itemID) ? nil : itemID
        if reduceMotion {
            expandedCodeID = nextValue
        } else {
            withAnimation(.easeInOut(duration: 0.2)) {
                expandedCodeID = nextValue
            }
        }
    }
}
#endif
