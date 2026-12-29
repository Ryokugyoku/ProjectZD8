#if os(macOS)
import SwiftUI

/// macOS の交通規制データの管理画面（シート）の画面ルートです。
///
/// 見出しと「閉じる」・「更新を確認」・47 都道府県の行・出典と注意書きを `.grouped` フォームへ並べ、削除確認とエラーの alert を接続します。
struct MacOSRoadRegulationDataView: View {
    /// シートを閉じるシステムの操作です。
    @Environment(\.dismiss) private var dismiss
    /// 値を差し込む文言に使うロケールです。
    @Environment(\.locale) private var locale

    /// 管理画面の状態です。
    let state: RoadRegulationSettingsState
    /// 管理画面の操作を通知するクロージャです。
    let send: (RoadRegulationSettingsAction) -> Void
    /// 呼び出し元との互換用ウインドウ寸法です。
    let metrics: MacOSAppShellMetrics

    /// 見出しとグループ化フォームと alert を持つ管理画面を提供します。
    ///
    /// 責務: 画面を開いた時に `appeared` を送り、削除確認とエラー alert を `.grouped` フォームへ接続します。
    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle()
                .fill(DesignColorTokens.separator)
                .frame(height: 1)
            Form {
                Section {
                    MacOSRoadRegulationDataCatalogHeader(
                        content: RoadRegulationCatalogHeaderContent(state: state),
                        formatter: formatter,
                        check: { send(.checkUpdatesRequested) },
                        batchUpdate: { send(.batchUpdateRequested) },
                        cancelBatch: { send(.cancelRequested) },
                        retryBatch: { send(.batchRetryRequested) },
                        dismissBatchResult: { send(.batchErrorDismissed) }
                    )
                }
                Section {
                    ForEach(state.rows) { row in
                        prefectureRow(RoadRegulationPrefectureRowContent(row: row))
                    }
                }
                Section {
                    MacOSRoadRegulationDataAttributionSection(
                        attribution: state.attribution,
                        usedOnText: formatter.usedOnText(state.attribution)
                    )
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
        .background(DesignColorTokens.backgroundGrouped)
        .frame(
            minWidth: MacOSRoadRegulationDataMetrics.sheetMinWidth,
            idealWidth: MacOSRoadRegulationDataMetrics.sheetIdealWidth,
            maxWidth: MacOSRoadRegulationDataMetrics.sheetMaxWidth,
            minHeight: MacOSRoadRegulationDataMetrics.sheetMinHeight,
            idealHeight: MacOSRoadRegulationDataMetrics.sheetIdealHeight,
            maxHeight: MacOSRoadRegulationDataMetrics.sheetMaxHeight
        )
        .onAppear { send(.appeared) }
        .alert("road_regulation.data.remove_confirm.title", isPresented: removalBinding) {
            Button("road_regulation.data.remove_confirm.confirm", role: .destructive) { send(.removeConfirmed) }
            Button("road_regulation.data.remove_confirm.cancel", role: .cancel) { send(.removeCancelled) }
        } message: {
            Text("road_regulation.data.remove_confirm.message")
        }
        .alert("road_regulation.error.title", isPresented: errorBinding) {
            Button("common.close", role: .cancel) { send(.errorDismissed) }
        } message: {
            if let error = state.presentedError {
                Text(LocalizedStringKey(RoadRegulationSettingsTextKeys().errorKey(for: error)))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-road-regulation-data-screen")
    }

    /// アイコン・タイトル・「閉じる」を並べた見出しです。
    private var header: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Image(systemName: "signpost.right.fill")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.accentCyan)
                .frame(
                    width: MacOSRoadRegulationDataMetrics.headerIconSize,
                    height: MacOSRoadRegulationDataMetrics.headerIconSize
                )
                .background(
                    DesignColorTokens.accentCyan.opacity(0.14),
                    in: DesignRadiusTokens.shape(DesignRadiusTokens.md)
                )
                .accessibilityHidden(true)
            Text("road_regulation.data.title")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            Button("common.close") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("macos-road-regulation-close")
        }
        .padding(DesignSpacingTokens.lg)
        .background(DesignColorTokens.backgroundElevated)
    }

    /// 値を差し込む文言を作る型です（画面のロケールに合わせます）。
    private var formatter: RoadRegulationSettingsTextFormatter {
        RoadRegulationSettingsTextFormatter(locale: locale)
    }

    /// 削除の確認を出すかの束縛です。
    private var removalBinding: Binding<Bool> {
        Binding(get: { state.pendingRemoval != nil }, set: { _ in })
    }

    /// エラーを出すかの束縛です。
    private var errorBinding: Binding<Bool> {
        Binding(get: { state.presentedError != nil }, set: { _ in })
    }

    /// 都道府県の 1 行を作ります。
    ///
    /// 責務: 都道府県行コンテンツへ取得・削除・中止の Action 送出クロージャを接続します。
    private func prefectureRow(_ content: RoadRegulationPrefectureRowContent) -> some View {
        MacOSRoadRegulationDataPrefectureRow(
            content: content,
            formatter: formatter,
            download: { send(.downloadRequested(content.prefecture)) },
            remove: { send(.removeRequested(content.prefecture)) },
            cancel: { send(.cancelRequested) }
        )
    }
}
#endif
