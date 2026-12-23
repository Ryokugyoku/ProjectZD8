#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone で車両諸元のオフライン辞書検索・書類 OCR・差分プレビューを統括するモーダルシートです。
struct IOSVehicleSpecificationLookupSheet: View {
    /// 現在の編集中プロフィール（ドラフト基準値）です。
    let currentProfile: VehicleProfile
    /// 初期選択する補完タブです。
    let initialTab: VehicleSpecificationLookupPresentation.LookupTab
    /// Application が公開する諸元補完状態です。
    let lookupState: VehicleSpecificationLookupState
    /// 操作通知クロージャです。
    let send: (VehicleManagementAction) -> Void

    /// 現在表示中の入力タブです。
    @State private var selectedTab: VehicleSpecificationLookupPresentation.LookupTab
    /// オフライン辞書検索フォーム入力です。
    @State private var searchForm: VehicleSpecificationLookupPresentation.CatalogSearchForm
    /// 入力検証等のローカルエラーキーです。
    @State private var localFailureKey: String?

    /// 初期タブと編集中プロフィールで補完シートを初期化します。
    ///
    /// 責務: エディタで入力中の現在値を検索フォームの初期値として引き継ぎます。
    init(
        currentProfile: VehicleProfile,
        initialTab: VehicleSpecificationLookupPresentation.LookupTab,
        lookupState: VehicleSpecificationLookupState,
        send: @escaping (VehicleManagementAction) -> Void
    ) {
        self.currentProfile = currentProfile
        self.initialTab = initialTab
        self.lookupState = lookupState
        self.send = send
        _selectedTab = State(initialValue: initialTab)
        _searchForm = State(initialValue: VehicleSpecificationLookupPresentation.CatalogSearchForm(from: currentProfile))
    }

    /// 検索・OCR タブまたは確認・差分プレビューを描画します。
    ///
    /// 責務: 進行中インジケータ＋キャンセル、安全エラー表示、タブ切替、差分確認画面への遷移を一貫して提供します。
    var body: some View {
        NavigationStack {
            Group {
                if let preview = lookupState.diffPreview {
                    IOSVehicleSpecificationDiffPreviewView(preview: preview, send: send)
                } else {
                    lookupWorkspace
                }
            }
        }
        .interactiveDismissDisabled(lookupState.phase.isBusy)
        .onAppear {
            localFailureKey = nil
        }
        .onChange(of: initialTab) { _, newTab in
            selectedTab = newTab
            localFailureKey = nil
        }
        .onChange(of: selectedTab) { _, _ in
            localFailureKey = nil
        }
        .onChange(of: lookupState.phase) { _, newPhase in
            if newPhase.isBusy {
                localFailureKey = nil
            }
        }
        .onChange(of: lookupState.isSheetPresented) { _, isPresented in
            if isPresented {
                localFailureKey = nil
            }
        }
    }

    /// オフライン検索と書類 OCR を切り替えるメイン領域です。
    private var lookupWorkspace: some View {
        VStack(spacing: 0) {
            Picker("garage.spec_lookup.mode_picker", selection: $selectedTab) {
                ForEach(VehicleSpecificationLookupPresentation.LookupTab.allCases) { tab in
                    Text(LocalizedStringKey(tab.labelKey)).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, DesignSpacingTokens.margin)
            .padding(.vertical, DesignSpacingTokens.sm)
            .disabled(lookupState.phase.isBusy)

            if let activeErrorKey = lookupState.failureKey ?? localFailureKey {
                errorBanner(key: activeErrorKey)
                    .padding(.horizontal, DesignSpacingTokens.margin)
                    .padding(.bottom, DesignSpacingTokens.sm)
            }

            if let statusKey = VehicleSpecificationLookupPresentation.phaseStatusKey(for: lookupState.phase) {
                busyBanner(statusKey: statusKey)
                    .padding(.horizontal, DesignSpacingTokens.margin)
                    .padding(.bottom, DesignSpacingTokens.sm)
            }

            tabContent
        }
        .background(DesignColorTokens.backgroundGrouped)
        .navigationTitle("garage.spec_lookup.title")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("garage.cancel", role: .cancel) {
                    send(.specificationLookupSheetDismissed)
                }
            }
        }
        .accessibilityIdentifier("ios-spec-lookup-sheet")
    }

    /// 選択中タブの内容を切り替えます。
    ///
    /// 責務: 選択中タブに応じた入力・検索・結果表示ビューを構成します。
    @ViewBuilder
    private var tabContent: some View {
        switch selectedTab {
        case .catalog:
            IOSVehicleSpecificationCatalogTab(
                form: $searchForm,
                currentProfile: currentProfile,
                lookupState: lookupState,
                send: send
            )
        case .documentOCR:
            IOSVehicleSpecificationDocumentOCRTab(
                currentProfile: currentProfile,
                isBusy: lookupState.phase.isBusy,
                onLocalFailure: { localFailureKey = $0 },
                send: send
            )
        }
    }

    /// 処理中インジケータとキャンセルボタンを表示します。
    ///
    /// 責務: 検索・OCR 実行中の進行状態と、シートを閉じずに処理だけを止めるキャンセル導線を提供します。
    private func busyBanner(statusKey: String) -> some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        return HStack(spacing: DesignSpacingTokens.md) {
            ProgressView()
                .tint(DesignColorTokens.accentCyan)
            Text(LocalizedStringKey(statusKey))
                .font(DesignTypographyTokens.subheadline.weight(.medium))
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: DesignSpacingTokens.sm)
            Button("garage.cancel") {
                send(.specificationLookupCancelled)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityIdentifier("ios-spec-lookup-cancel-task")
        }
        .padding(DesignSpacingTokens.md)
        .background(DesignColorTokens.backgroundElevated, in: shape)
        .overlay {
            shape.strokeBorder(DesignColorTokens.accentCyan.opacity(0.35), lineWidth: 1)
        }
    }

    /// エラーメッセージと消去ボタンを表示します（ドラフト保持を保証）。
    ///
    /// 責務: 静的ローカライズキーに基づくエラー表示と手動クリア操作を提供します。
    private func errorBanner(key: String) -> some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        return HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(DesignColorTokens.destructiveRed)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(key))
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: DesignSpacingTokens.xs)
            Button {
                localFailureKey = nil
                send(.specificationLookupErrorCleared)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("garage.spec_lookup.dismiss_error")
        }
        .padding(DesignSpacingTokens.md)
        .background(DesignColorTokens.destructiveRed.opacity(0.10), in: shape)
        .overlay {
            shape.strokeBorder(DesignColorTokens.destructiveRed.opacity(0.35), lineWidth: 1)
        }
    }
}
#endif
