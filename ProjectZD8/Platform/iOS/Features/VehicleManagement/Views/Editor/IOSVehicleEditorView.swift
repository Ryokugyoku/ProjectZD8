#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers
import ZD8Domain

/// iPhone で車両プロフィールと写真を編集し、ドラフト保護と保存時インラインエラー再試行を提供します。
struct IOSVehicleEditorView: View {
    /// 保存前の編集ドラフト状態です。
    @State private var draft: VehicleEditorDraft
    /// 写真選択シートの表示状態です。
    @State private var isPhotoImporterPresented = false
    /// 未保存変更破棄確認アラートの表示状態です。
    @State private var isDiscardAlertPresented = false
    /// 諸元補完シートを開く際に初期表示するタブです。
    @State private var preferredLookupTab: VehicleSpecificationLookupPresentation.LookupTab = .catalog
    /// 既に `@State draft` へ反映済みの諸元パッチ世代番号です。
    @State private var appliedSpecificationRevision: Int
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

    /// 編集対象と関連状態を iPhone 用フォーム状態へ初期化します。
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

    /// `.insetGrouped` フォームで写真・基本情報・動力・諸元・エラーバナー・保存操作を表示します。
    ///
    /// 責務: 写真選択や保存失敗で入力中ドラフトを失わず、未保存破棄確認を伴う編集確定・取消を行えるフォームを提供します。
    var body: some View {
        let isVINEditable = GaragePresentationContent.isVINEditable(
            isRegistration: isRegistration,
            registrationOrigin: registrationOrigin
        )
        let canSave = GaragePresentationContent.canSaveProfile(name: draft.profile.name, isSaving: isSaving)
        let hasUnsavedChanges = draft.hasUnsavedChanges(isVINEditable: isVINEditable, calendar: calendar)
        editorForm(canSave: canSave, isVINEditable: isVINEditable, hasUnsavedChanges: hasUnsavedChanges)
            .interactiveDismissDisabled(
                IOSVehicleEditorPresentation.isInteractiveDismissDisabled(
                    hasUnsavedChanges: hasUnsavedChanges,
                    isSaving: isSaving
                )
            )
            .fileImporter(isPresented: $isPhotoImporterPresented, allowedContentTypes: [.image]) { result in
                if case let .success(url) = result {
                    send(.photoSelected(url))
                }
            }
            .sheet(isPresented: specificationLookupSheetBinding(isVINEditable: isVINEditable)) {
                IOSVehicleSpecificationLookupSheet(
                    currentProfile: specificationLookup.targetDraftProfile
                        ?? draft.makeProfile(isVINEditable: isVINEditable, calendar: calendar),
                    initialTab: preferredLookupTab,
                    lookupState: specificationLookup,
                    send: send
                )
            }
            .alert(
                Text(LocalizedStringKey(VehicleEditorDiscardConfirmation.alertContent.titleKey)),
                isPresented: $isDiscardAlertPresented
            ) {
                discardAlertActions
            } message: {
                Text(LocalizedStringKey(VehicleEditorDiscardConfirmation.alertContent.messageKey))
            }
            .onAppear { prepareEnergySourcesForEditing() }
            .onChange(of: editingSessionID) { _, _ in
                draft = VehicleEditorDraft(vehicle: vehicle, calendar: calendar)
                appliedSpecificationRevision = specificationLookup.specificationRevision
                isDiscardAlertPresented = false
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
            .accessibilityIdentifier("ios-vehicle-editor")
    }

    /// フォーム本体とナビゲーションタイトル・ツールバーを構築します。
    ///
    /// 責務: 入力セクション群の配置とツールバー確定・キャンセル操作をまとめ、`body` の見通しを保ちます。
    private func editorForm(
        canSave: Bool,
        isVINEditable: Bool,
        hasUnsavedChanges: Bool
    ) -> some View {
        Form {
            if let editorFailureKey {
                failureBannerSection(key: editorFailureKey)
            }
            IOSVehicleEditorPhotoSection(
                photoData: draft.profile.photoData,
                isSaving: isSaving,
                onChoosePhoto: { isPhotoImporterPresented = true },
                onRemovePhoto: {
                    draft.profile.photoData = nil
                    send(.photoRemoved)
                }
            )
            IOSVehicleEditorSpecificationAssistSection(
                isSaving: isSaving,
                onOpenCatalogLookup: { openSpecificationLookup(tab: .catalog, isVINEditable: isVINEditable) },
                onOpenDocumentOCR: { openSpecificationLookup(tab: .documentOCR, isVINEditable: isVINEditable) }
            )
            editorFieldsSections(isVINEditable: isVINEditable)
            saveActionSection(canSave: canSave, isVINEditable: isVINEditable)
        }
        .formStyle(.grouped)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("garage.editor.title")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            editorToolbar(
                canSave: canSave,
                isVINEditable: isVINEditable,
                hasUnsavedChanges: hasUnsavedChanges
            )
        }
    }

    /// 未保存変更の破棄確認アラートに表示する操作ボタン群です。
    @ViewBuilder
    private var discardAlertActions: some View {
        Button(
            LocalizedStringKey(VehicleEditorDiscardConfirmation.alertContent.discardActionKey),
            role: .destructive
        ) {
            send(VehicleEditorDiscardConfirmation.cancelAction(isRegistration: isRegistration))
        }
        Button(
            LocalizedStringKey(VehicleEditorDiscardConfirmation.alertContent.keepEditingKey),
            role: .cancel
        ) {}
    }

    /// 保存失敗や写真読込失敗をシステムレッドで表示するインラインバナーセクションです。
    ///
    /// 責務: エディタを閉じずに原因と再試行案内をユーザーへ提示します。
    /// - Parameter key: エラー文言のローカライズキー。
    /// - Returns: エラー表示用フォームセクション。
    private func failureBannerSection(key: String) -> some View {
        Section {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Label(LocalizedStringKey(key), systemImage: "exclamationmark.triangle.fill")
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.destructiveRed)
                Text("garage.error.save_retry_hint")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            .padding(.vertical, DesignSpacingTokens.xs)
        }
    }

    /// フォーム下部に配置する主要保存ボタンセクションです。
    ///
    /// 責務: 長いフォームの末尾からも即座に保存できるよう明示的な確定操作を提供します。
    /// - Parameters:
    ///   - canSave: 保存可能かどうか。
    ///   - isVINEditable: VIN 手動入力を反映するかどうか。
    /// - Returns: 保存ボタン用セクション。
    private func saveActionSection(canSave: Bool, isVINEditable: Bool) -> some View {
        Section {
            Button {
                submitSave(isVINEditable: isVINEditable)
            } label: {
                HStack(spacing: DesignSpacingTokens.sm) {
                    Spacer(minLength: 0)
                    if isSaving {
                        ProgressView()
                            .controlSize(.small)
                        Text("garage.saving")
                    } else {
                        Text("garage.save")
                    }
                    Spacer(minLength: 0)
                }
                .font(DesignTypographyTokens.cardTitle)
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .disabled(!canSave)
            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
            .listRowBackground(Color.clear)
            .accessibilityIdentifier("ios-garage-save")
        }
    }

    /// ナビゲーションバーのキャンセル・保存ボタンを構築します。
    ///
    /// 責務: 画面上部から未保存ガード付きの編集キャンセルおよび保存を実行できるようにします。
    /// - Parameters:
    ///   - canSave: 保存可能かどうか。
    ///   - isVINEditable: VIN 手動入力を反映するかどうか。
    ///   - hasUnsavedChanges: 編集ドラフトに未保存変更があるかどうか。
    /// - Returns: ツールバー項目群。
    @ToolbarContentBuilder
    private func editorToolbar(
        canSave: Bool,
        isVINEditable: Bool,
        hasUnsavedChanges: Bool
    ) -> some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("garage.cancel", role: .cancel) {
                handleCancelTapped(hasUnsavedChanges: hasUnsavedChanges)
            }
            .disabled(isSaving)
        }
        ToolbarItem(placement: .confirmationAction) {
            Button {
                submitSave(isVINEditable: isVINEditable)
            } label: {
                if isSaving {
                    ProgressView()
                } else {
                    Text("garage.save")
                }
            }
            .tint(DesignColorTokens.accentCyan)
            .disabled(!canSave)
        }
    }

    /// ツールバーのキャンセル操作を未保存変更の有無に応じて分岐します。
    ///
    /// 責務: 未保存変更がある場合は破棄確認アラートを開き、未変更時は確認なしで編集または登録の終了を通知します。
    /// - Parameter hasUnsavedChanges: 編集ドラフトに未保存変更があるかどうか。
    private func handleCancelTapped(hasUnsavedChanges: Bool) {
        let decision = IOSVehicleEditorPresentation.decideCancelAction(
            hasUnsavedChanges: hasUnsavedChanges,
            isSaving: isSaving,
            isRegistration: isRegistration
        )
        if decision == .showDiscardAlert {
            isDiscardAlertPresented = true
        } else if let action = decision.immediateAction {
            send(action)
        }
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

    /// 基本情報・動力・諸元セクション群を構築します。
    @ViewBuilder
    private func editorFieldsSections(isVINEditable: Bool) -> some View {
        IOSVehicleEditorIdentitySection(
            name: $draft.profile.name,
            manufacturer: $draft.profile.manufacturer,
            modelCode: $draft.modelCodeInput,
            engineModel: $draft.profile.engineModel,
            vinInput: $draft.vinInput,
            identifierLabelKey: GaragePresentationContent.identifierFieldLabelKey(
                for: draft.profile,
                isVINEditable: isVINEditable
            ),
            readOnlyIdentifier: GaragePresentationContent.displayIdentifierText(for: draft.profile),
            isVINEditable: isVINEditable
        )
        IOSVehicleEditorEnergySection(
            powertrain: powertrainSelection,
            energySource: energySourceSelection,
            availableEnergySources: VehicleEnergySourcePolicy.availableSources(for: draft.profile.powertrain)
        )
        IOSVehicleEditorSpecificationsSection(
            modelYear: $draft.profile.modelYear,
            tankCapacityLiters: $draft.profile.tankCapacityLiters,
            hasInspectionDueDate: $draft.hasInspectionDueDate,
            inspectionPickerDate: $draft.inspectionPickerDate,
            note: $draft.profile.note
        )
    }

    /// 補完シートを指定タブ初期選択・現在ドラフト基準で開きます。
    private func openSpecificationLookup(
        tab: VehicleSpecificationLookupPresentation.LookupTab,
        isVINEditable: Bool
    ) {
        preferredLookupTab = tab
        let currentProfile = draft.makeProfile(isVINEditable: isVINEditable, calendar: calendar)
        send(.specificationLookupSheetPresented(currentProfile: currentProfile))
    }

    /// 諸元補完シートの表示バインディングを生成します。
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
