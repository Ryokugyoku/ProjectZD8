#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 向けの故障コード（DTC）単発読取・フリーズフレーム詳細シートの画面ルートです。
///
/// `DESIGN.md` #35（案1：ネイティブ macOS List-Detail インスペクター）に準拠し、
/// 左ペインにサービス状態とコード一覧、右ペインに解説とフリーズフレームを表示します。
struct MacOSDiagnosticTroubleCodeSheetView: View {
    /// Application が公開する故障コード単発読取状態です。
    let scanState: DiagnosticTroubleCodeScanState
    /// 操作送出先クロージャです。
    let send: (LiveTelemetryAction) -> Void

    /// シート閉鎖環境アクションです。
    @Environment(\.dismiss) private var dismiss
    /// 左ペインで選択中の故障コードです。
    @State private var selectedCode: DiagnosticTroubleCode?

    /// 診断シートのヘッダー・通知バー・2 ペインインスペクター・常時免責フッターを描画します。
    ///
    /// 責務: 画面表示・スキャン状態変化時の選択コード同期および再読取・キャンセル操作を接続します。
    var body: some View {
        VStack(spacing: 0) {
            headerToolbar
            Divider()
            statusBannerArea
            HStack(spacing: 0) {
                MacOSDiagnosticTroubleCodeListPane(
                    scanState: scanState,
                    selectedCode: selectedCode,
                    onSelectCode: { selectedCode = $0 }
                )
                .frame(width: 360)
                Divider()
                MacOSDiagnosticTroubleCodeDetailPane(
                    selectedCode: selectedCode,
                    snapshot: scanState.snapshot
                )
            }
            Divider()
            disclaimerFooter
        }
        .frame(minWidth: 840, idealWidth: 940, minHeight: 560, idealHeight: 660)
        .onAppear { synchronizeSelection(with: scanState) }
        .onChange(of: scanState) { _, nextState in
            synchronizeSelection(with: nextState)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-dtc-sheet")
    }

    /// タイトル・読取メタ情報・再読取/キャンセル/閉じるボタンを配置した上部バーです。
    private var headerToolbar: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(DiagnosticTroubleCodePresentation.sheetTitleKey))
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)

                if let snapshot = scanState.snapshot {
                    snapshotMetadataLine(snapshot)
                }
            }
            Spacer(minLength: 0)
            actionButtons
        }
        .padding(.horizontal, DesignSpacingTokens.xl)
        .padding(.vertical, DesignSpacingTokens.md)
        .background(DesignColorTokens.backgroundPrimary)
    }

    /// スキャン完了日時とプロトコル表記を示すメタ情報行です。
    ///
    /// 責務: 読取日時と接続プロトコルを等幅数字つきで補足表示します。
    private func snapshotMetadataLine(_ snapshot: DiagnosticTroubleCodeSnapshot) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey("telemetry.dtc.meta.scanned_at"))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
                Text(snapshot.scannedAt.formatted(date: .omitted, time: .standard))
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }

            if let protocolLabel = snapshot.protocolLabel, !protocolLabel.isEmpty {
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey("telemetry.dtc.meta.protocol"))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textTertiary)
                    Text(protocolLabel)
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
        }
    }

    /// 読取状態に応じた再読取・読取中止・閉じるボタン群です。
    private var actionButtons: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            if scanState.isScanning {
                Button {
                    send(.diagnosticTroubleCodesScanCancelled)
                } label: {
                    Text(LocalizedStringKey(DiagnosticTroubleCodePresentation.cancelButtonTitleKey))
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("macos-dtc-cancel-button")
            } else {
                Button {
                    send(.diagnosticTroubleCodesScanRequested)
                } label: {
                    Label(
                        LocalizedStringKey(DiagnosticTroubleCodePresentation.rescanButtonTitleKey),
                        systemImage: "arrow.clockwise"
                    )
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignColorTokens.accentCyan)
                .accessibilityIdentifier("macos-dtc-rescan-button")
            }

            Button {
                dismiss()
            } label: {
                Text(LocalizedStringKey("telemetry.dtc.button.close"))
            }
            .buttonStyle(.bordered)
            .keyboardShortcut(.cancelAction)
            .accessibilityIdentifier("macos-dtc-close-button")
        }
    }

    /// 読取専用ポリシー案内・再読取中インライン進捗・直近エラーを表示する上部通知領域です。
    private var statusBannerArea: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Image(systemName: "lock.shield")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .accessibilityHidden(true)
                Text(LocalizedStringKey(DiagnosticTroubleCodePresentation.readOnlyNoticeKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Spacer(minLength: 0)
            }

            if scanState.isScanning {
                scanningProgressBanner
            }

            if let failureKey = scanState.failureKey, scanState.snapshot != nil {
                failureInlineBanner(failureKey)
            }
        }
        .padding(.horizontal, DesignSpacingTokens.xl)
        .padding(.vertical, DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundSecondary)
    }

    /// 再読取実行中のインライン進捗バーです。
    private var scanningProgressBanner: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            ProgressView()
                .controlSize(.small)
                .tint(DesignColorTokens.accentCyan)
            Text(LocalizedStringKey(DiagnosticTroubleCodePresentation.scanningMessageKey))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .accessibilityIdentifier("macos-dtc-scanning-banner")
    }

    /// 前回結果保持中の再読取失敗を明示するインライン警告バーです。
    ///
    /// 責務: エラーを隠さず赤系の強調表示でユーザーへ通知します。
    private func failureInlineBanner(_ failureKey: String) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.destructiveRed)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(failureKey))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.destructiveRed)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .accessibilityIdentifier("macos-dtc-error-banner")
    }

    /// 画面下部に常時表示する免責注記フッターです。
    private var disclaimerFooter: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            Image(systemName: "info.circle")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(DiagnosticTroubleCodePresentation.disclaimerKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DesignSpacingTokens.xl)
        .padding(.vertical, DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundSecondary)
        .accessibilityIdentifier("macos-dtc-disclaimer-footer")
    }

    /// スキャン状態更新時に現在の選択コードを整合させます。
    ///
    /// 責務: 選択中のコードが最新一覧に存在しない場合は先頭コードへ自動補正し、未取得時は解除します。
    private func synchronizeSelection(with state: DiagnosticTroubleCodeScanState) {
        let codes = state.snapshot?.codes ?? []
        if let selectedCode, codes.contains(selectedCode) {
            return
        }
        selectedCode = codes.first
    }
}
#endif
