#if os(macOS)
import SwiftUI
import UniformTypeIdentifiers
import ZD8Domain

/// macOS で車両プロフィールと写真を編集し、ドラフト保護と保存時インラインエラー再試行を提供します。
struct MacOSVehicleEditorView: View {
    /// 保存前の編集ドラフト状態です。
    @State private var draft: VehicleEditorDraft
    /// 写真ファイル選択ダイアログの表示状態です。
    @State private var isPhotoImporterPresented = false
    /// 諸元補完シートを開く際に初期表示するタブです。
    @State private var preferredLookupTab: VehicleSpecificationLookupPresentation.LookupTab = .catalog
    /// 既に `@State draft` へ反映済みの諸元パッチ世代番号です。
    @State private var appliedSpecificationRevision: Int
    /// タイトル文言解決に追従する環境のロケールです。
    @Environment(\.locale) private var locale
    /// 日付ピッカーの暦日に追従する環境のカレンダーです。
    @Environment(\.calendar) private var calendar
    /// 現在編集中の元プロフィールです。
    let vehicle: VehicleProfile
    /// 現在の編集セッションを一意に識別する ID です。
    let editingSessionID: UUID?
    /// 写真選択・削除による変化を反映するための世代番号です。
    let photoRevision: UInt
    /// 車両諸元自動補完・OCR・差分プレビューの状態です。
    let specificationLookup: VehicleSpecificationLookupState
    /// 保存処理の実行中フラグです。
    let isSaving: Bool
    /// 新規登録フローかどうかです。
    let isRegistration: Bool
    /// 新規登録の開始導線です。
    let registrationOrigin: VehicleManagementState.RegistrationOrigin?
    /// 保存・写真取込失敗のローカライズキーです。
    let editorFailureKey: String?
    /// 車両管理操作の通知先です。
    let send: (VehicleManagementAction) -> Void

    /// 編集対象と操作通知先から macOS 車両エディタを生成します。
    ///
    /// 責務: ドラフト保護用セッション ID・写真世代・保存状態・エラーキーを受け取り初期値を構築します。
    init(
        vehicle: VehicleProfile,
        editingSessionID: UUID? = nil,
        photoRevision: UInt = 0,
        specificationLookup: VehicleSpecificationLookupState = VehicleSpecificationLookupState(),
        isSaving: Bool = false,
        isRegistration: Bool = false,
        registrationOrigin: VehicleManagementState.RegistrationOrigin? = nil,
        editorFailureKey: String? = nil,
        send: @escaping (VehicleManagementAction) -> Void
    ) {
        _draft = State(initialValue: VehicleEditorDraft(vehicle: vehicle))
        _appliedSpecificationRevision = State(initialValue: specificationLookup.specificationRevision)
        self.vehicle = vehicle
        self.editingSessionID = editingSessionID
        self.photoRevision = photoRevision
        self.specificationLookup = specificationLookup
        self.isSaving = isSaving
        self.isRegistration = isRegistration
        self.registrationOrigin = registrationOrigin
        self.editorFailureKey = editorFailureKey
        self.send = send
    }

    /// 統合ヘッダー、インラインエラーバナー、2 ペイン／縦積みの写真・入力欄を描画します。
    ///
    /// 責務: 写真選択や保存失敗で入力中ドラフトを保持したまま再試行・取消できる編集画面を提供します。
    var body: some View {
        let isVINEditable = GaragePresentationContent.isVINEditable(
            isRegistration: isRegistration,
            registrationOrigin: registrationOrigin
        )
        let canSave = GaragePresentationContent.canSaveProfile(name: draft.profile.name, isSaving: isSaving)

        ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xl) {
                editorHeader(canSave: canSave, isVINEditable: isVINEditable)
                if let editorFailureKey {
                    failureBanner(key: editorFailureKey)
                }
                responsiveEditor(isVINEditable: isVINEditable)
            }
            .padding(DesignSpacingTokens.xl)
            .frame(maxWidth: 980, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .background(DesignColorTokens.backgroundGrouped)
        .fileImporter(isPresented: $isPhotoImporterPresented, allowedContentTypes: [.image]) { result in
            if case let .success(url) = result {
                send(.photoSelected(url))
            }
        }
        .sheet(isPresented: specificationLookupSheetBinding(isVINEditable: isVINEditable)) {
            MacOSVehicleSpecificationLookupSheet(
                currentProfile: specificationLookup.targetDraftProfile
                    ?? draft.makeProfile(isVINEditable: isVINEditable, calendar: calendar),
                initialTab: preferredLookupTab,
                lookupState: specificationLookup,
                send: send
            )
        }
        .onAppear { prepareEnergySourcesForEditing() }
        .onChange(of: editingSessionID) { _, _ in
            draft = VehicleEditorDraft(vehicle: vehicle, calendar: calendar)
            appliedSpecificationRevision = specificationLookup.specificationRevision
            prepareEnergySourcesForEditing()
        }
        .onChange(of: photoRevision) { _, _ in
            draft.profile.photoData = vehicle.photoData
        }
        .onChange(of: specificationLookup.specificationRevision) { _, newRevision in
            _ = draft.applySpecificationPatchIfNeeded(
                specificationLookup.lastAppliedSpecificationPatch,
                latestRevision: newRevision,
                lastAppliedRevision: &appliedSpecificationRevision
            )
        }
        .accessibilityIdentifier("macos-vehicle-editor")
    }

    /// キャンセル・画面見出し・保存ボタンを 1 列に揃えたエディタヘッダーです。
    ///
    /// 責務: 編集の確定および取消と保存中プログレス表示を明瞭に提示します。
    /// - Parameters:
    ///   - canSave: 保存実行が可能かどうか。
    ///   - isVINEditable: 手動入力 VIN を採用するかどうか。
    /// - Returns: エディタヘッダービュー。
    private func editorHeader(canSave: Bool, isVINEditable: Bool) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Button("garage.cancel", role: .cancel) {
                send(.editCancelled)
            }
            .buttonStyle(.bordered)
            .disabled(isSaving)

            VStack(alignment: .leading, spacing: 2) {
                Text("garage.editor.title")
                    .font(DesignTypographyTokens.screenTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("garage.editor.save_hint")
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }

            Spacer(minLength: DesignSpacingTokens.md)

            Button {
                submitSave(isVINEditable: isVINEditable)
            } label: {
                HStack(spacing: DesignSpacingTokens.sm) {
                    if isSaving {
                        ProgressView()
                            .controlSize(.small)
                        Text("garage.saving")
                    } else {
                        Label("garage.save", systemImage: "checkmark")
                    }
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .controlSize(.large)
            .disabled(!canSave)
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("macos-garage-save")
        }
    }

    /// 保存・写真読込失敗時にエディタ上部へ表示するインラインエラーバナーです。
    ///
    /// 責務: エラー原因とドラフト保持の案内をシステムレッドで表示します。
    /// - Parameter key: エラーメッセージのローカライズキー。
    /// - Returns: エラーバナービュー。
    private func failureBanner(key: String) -> some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Label(LocalizedStringKey(key), systemImage: "exclamationmark.triangle.fill")
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.destructiveRed)
            Text("garage.error.save_retry_hint")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.destructiveRed.opacity(0.10), in: shape)
        .overlay {
            shape.strokeBorder(DesignColorTokens.destructiveRed.opacity(0.35), lineWidth: 1)
        }
    }

    /// ウインドウ幅に応じて写真パネルと入力セクションを横並び／縦積みに切り替えます。
    ///
    /// 責務: 広い画面では 2 列、狭い画面では 1 列へ自然に追従させます。
    /// - Parameter isVINEditable: VIN 編集を許可するかどうか。
    /// - Returns: レスポンシブ編集レイアウトビュー。
    private func responsiveEditor(isVINEditable: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: DesignSpacingTokens.xl) {
                photoPanelView(isVINEditable: isVINEditable).frame(width: 280)
                formSectionsView(isVINEditable: isVINEditable)
            }
            VStack(spacing: DesignSpacingTokens.lg) {
                photoPanelView(isVINEditable: isVINEditable)
                formSectionsView(isVINEditable: isVINEditable)
            }
        }
    }

    /// 左写真パネルを構築します。
    ///
    /// 責務: 手動 VIN 入力時は入力中の VIN をプレビュー表示へ即時反映します。
    /// - Parameter isVINEditable: VIN 手動入力モードかどうか。
    /// - Returns: 写真パネルビュー。
    private func photoPanelView(isVINEditable: Bool) -> some View {
        let resolvedName = draft.profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = resolvedName.isEmpty
            ? GaragePresentationContent.resolvedBundle(for: locale).localizedString(
                forKey: "garage.editor.title",
                value: nil,
                table: nil
            )
            : resolvedName
        return MacOSVehicleEditorPhotoPanel(
            photoData: draft.profile.photoData,
            displayName: title,
            displayIdentifier: GaragePresentationContent.editorPreviewIdentifierText(
                for: draft.profile,
                isVINEditable: isVINEditable,
                vinInput: draft.vinInput
            ),
            isSaving: isSaving,
            onChoosePhoto: { isPhotoImporterPresented = true },
            onRemovePhoto: {
                draft.profile.photoData = nil
                send(.photoRemoved)
            }
        )
    }

    /// 右側の入力セクション群を構築します。
    ///
    /// 責務: 自動補完カード・編集ドラフトのバインディング・エネルギー源制約をフォーム部品へ接続します。
    /// - Parameter isVINEditable: VIN 編集を許可するかどうか。
    /// - Returns: 入力セクション群ビュー。
    private func formSectionsView(isVINEditable: Bool) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
            MacOSVehicleEditorSpecificationAssistCard(
                isSaving: isSaving,
                onOpenCatalogLookup: { openSpecificationLookup(tab: .catalog, isVINEditable: isVINEditable) },
                onOpenDocumentOCR: { openSpecificationLookup(tab: .documentOCR, isVINEditable: isVINEditable) }
            )
            MacOSVehicleEditorFormSections(
                draft: $draft,
                isVINEditable: isVINEditable,
                powertrain: powertrainSelection,
                energySource: energySourceSelection,
                availableEnergySources: VehicleEnergySourcePolicy.availableSources(for: draft.profile.powertrain)
            )
        }
        .frame(maxWidth: .infinity)
    }

    /// 1 件のエネルギー種別を編集プロフィールへ接続します。
    private var energySourceSelection: Binding<VehicleEnergySource> {
        Binding(
            get: {
                draft.profile.energySources.first
                    ?? VehicleEnergySourcePolicy.availableSources(for: draft.profile.powertrain).first
                    ?? .other
            },
            set: { draft.profile.energySources = [$0] }
        )
    }

    /// 動力区分の選択をエネルギー源整合化とともに編集プロフィールへ接続します。
    private var powertrainSelection: Binding<VehiclePowertrainKind> {
        Binding(
            get: { draft.profile.powertrain },
            set: { newPowertrain in
                draft.profile.powertrain = newPowertrain
                draft.profile.energySources = VehicleEnergySourcePolicy.normalizedSources(
                    draft.profile.energySources,
                    for: draft.profile.powertrain
                )
            }
        )
    }

    /// 保存済みエネルギー源を編集開始状態へ準備します。
    ///
    /// 責務: 空のエネルギー源だけを現在の動力区分に合う既定値で補完します。
    private func prepareEnergySourcesForEditing() {
        draft.profile.energySources = VehicleEnergySourcePolicy.sourcesForEditing(
            draft.profile.energySources,
            powertrain: draft.profile.powertrain
        )
    }

    /// 現在の編集値と手動入力 VIN・型式・検査期限を統合して保存アクションを送出します。
    ///
    /// 責務: `VehicleEditorDraft.makeProfile` 経由で `VehicleProfile` 全項目を欠落なく引き継ぎ保存操作を通知します。
    /// - Parameter isVINEditable: 手動入力 VIN を採用するかどうか。
    private func submitSave(isVINEditable: Bool) {
        let profile = draft.makeProfile(isVINEditable: isVINEditable, calendar: calendar)
        send(.vehicleSaved(profile))
    }

    /// 補完シートを指定タブ初期選択・現在ドラフト基準で開きます。
    ///
    /// 責務: 手入力中のドラフト内容を保持したまま諸元補完シート表示を要求します。
    private func openSpecificationLookup(
        tab: VehicleSpecificationLookupPresentation.LookupTab,
        isVINEditable: Bool
    ) {
        preferredLookupTab = tab
        let currentProfile = draft.makeProfile(isVINEditable: isVINEditable, calendar: calendar)
        send(.specificationLookupSheetPresented(currentProfile: currentProfile))
    }

    /// 諸元補完シートの表示バインディングを生成します。
    ///
    /// 責務: シートの開閉操作を `VehicleManagementAction` へ変換します。
    private func specificationLookupSheetBinding(isVINEditable: Bool) -> Binding<Bool> {
        Binding(
            get: { specificationLookup.isSheetPresented },
            set: { isPresented in
                if isPresented {
                    let currentProfile = draft.makeProfile(isVINEditable: isVINEditable, calendar: calendar)
                    send(.specificationLookupSheetPresented(currentProfile: currentProfile))
                } else {
                    send(.specificationLookupSheetDismissed)
                }
            }
        )
    }
}
#endif
