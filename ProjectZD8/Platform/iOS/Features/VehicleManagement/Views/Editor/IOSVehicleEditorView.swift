#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers
import ZD8Domain

/// iPhone で車両プロフィールと写真を編集し、ドラフト保護と保存時インラインエラー再試行を提供します。
struct IOSVehicleEditorView: View {
    /// 保存前の編集値です。
    @State private var draft: VehicleProfile
    /// 手動追加時に編集する VIN 文字列です。
    @State private var vinInput: String
    /// 写真選択シートの表示状態です。
    @State private var isPhotoImporterPresented = false
    /// 現在編集中の元プロフィールです。
    let vehicle: VehicleProfile
    /// 現在の編集セッションを一意に識別する ID です。
    let editingSessionID: UUID?
    /// 写真選択・削除による変化を反映するための世代番号です。
    let photoRevision: UInt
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
        isSaving: Bool = false,
        isRegistration: Bool = false,
        registrationOrigin: VehicleManagementState.RegistrationOrigin? = nil,
        editorFailureKey: String? = nil,
        send: @escaping (VehicleManagementAction) -> Void
    ) {
        _draft = State(initialValue: vehicle)
        _vinInput = State(initialValue: vehicle.vin)
        self.vehicle = vehicle
        self.editingSessionID = editingSessionID
        self.photoRevision = photoRevision
        self.isSaving = isSaving
        self.isRegistration = isRegistration
        self.registrationOrigin = registrationOrigin
        self.editorFailureKey = editorFailureKey
        self.send = send
    }

    /// `.insetGrouped` フォームで写真・基本情報・動力・諸元・エラーバナー・保存操作を表示します。
    ///
    /// 責務: 写真選択や保存失敗で入力中ドラフトを失わず、編集確定・取消を行えるフォームを提供します。
    var body: some View {
        let isVINEditable = GaragePresentationContent.isVINEditable(
            isRegistration: isRegistration,
            registrationOrigin: registrationOrigin
        )
        let canSave = GaragePresentationContent.canSaveProfile(name: draft.name, isSaving: isSaving)
        Form {
            if let editorFailureKey {
                failureBannerSection(key: editorFailureKey)
            }
            IOSVehicleEditorPhotoSection(
                photoData: draft.photoData,
                isSaving: isSaving,
                onChoosePhoto: { isPhotoImporterPresented = true },
                onRemovePhoto: {
                    draft.photoData = nil
                    send(.photoRemoved)
                }
            )
            IOSVehicleEditorIdentitySection(
                name: $draft.name,
                manufacturer: $draft.manufacturer,
                engineModel: $draft.engineModel,
                vinInput: $vinInput,
                identifierLabelKey: GaragePresentationContent.identifierFieldLabelKey(
                    for: draft,
                    isVINEditable: isVINEditable
                ),
                readOnlyIdentifier: GaragePresentationContent.displayIdentifierText(for: draft),
                isVINEditable: isVINEditable
            )
            IOSVehicleEditorEnergySection(
                powertrain: powertrainSelection,
                energySource: energySourceSelection,
                availableEnergySources: VehicleEnergySourcePolicy.availableSources(for: draft.powertrain)
            )
            IOSVehicleEditorSpecificationsSection(
                modelYear: $draft.modelYear,
                tankCapacityLiters: $draft.tankCapacityLiters,
                note: $draft.note
            )
            saveActionSection(canSave: canSave, isVINEditable: isVINEditable)
        }
        .formStyle(.grouped)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("garage.editor.title")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            editorToolbar(canSave: canSave, isVINEditable: isVINEditable)
        }
        .fileImporter(isPresented: $isPhotoImporterPresented, allowedContentTypes: [.image]) { result in
            if case let .success(url) = result {
                send(.photoSelected(url))
            }
        }
        .onAppear { prepareEnergySourcesForEditing() }
        .onChange(of: editingSessionID) { _, _ in
            draft = vehicle
            vinInput = vehicle.vin
            prepareEnergySourcesForEditing()
        }
        .onChange(of: photoRevision) { _, _ in
            draft.photoData = vehicle.photoData
        }
        .accessibilityIdentifier("ios-vehicle-editor")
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
    /// 責務: 画面上部から即座に編集キャンセルおよび保存を実行できるようにします。
    /// - Parameters:
    ///   - canSave: 保存可能かどうか。
    ///   - isVINEditable: VIN 手動入力を反映するかどうか。
    /// - Returns: ツールバー項目群。
    @ToolbarContentBuilder
    private func editorToolbar(canSave: Bool, isVINEditable: Bool) -> some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("garage.cancel", role: .cancel) {
                send(.editCancelled)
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

    /// 1 件のエネルギー種別を編集プロフィールへ接続します。
    private var energySourceSelection: Binding<VehicleEnergySource> {
        Binding(
            get: {
                draft.energySources.first
                    ?? VehicleEnergySourcePolicy.availableSources(for: draft.powertrain).first
                    ?? .other
            },
            set: { draft.energySources = [$0] }
        )
    }

    /// 動力区分の選択をエネルギー源整合化とともに編集プロフィールへ接続します。
    private var powertrainSelection: Binding<VehiclePowertrainKind> {
        Binding(
            get: { draft.powertrain },
            set: { newPowertrain in
                draft.powertrain = newPowertrain
                draft.energySources = VehicleEnergySourcePolicy.normalizedSources(
                    draft.energySources,
                    for: draft.powertrain
                )
            }
        )
    }

    /// 保存済みエネルギー源を編集開始状態へ準備します。
    ///
    /// 責務: 空のエネルギー源だけを現在の動力区分に合う既定値で補完します。
    private func prepareEnergySourcesForEditing() {
        draft.energySources = VehicleEnergySourcePolicy.sourcesForEditing(
            draft.energySources,
            powertrain: draft.powertrain
        )
    }

    /// 現在の編集値と手動入力 VIN を統合して保存アクションを送出します。
    ///
    /// 責務: `VehicleProfile` の不変 `vin` へ手動入力値を反映した上で保存操作を通知します。
    /// - Parameter isVINEditable: 手動入力 VIN を採用するかどうか。
    private func submitSave(isVINEditable: Bool) {
        let resolvedVIN = isVINEditable ? vinInput : draft.vin
        let profile = VehicleProfile(
            id: draft.id,
            vin: resolvedVIN,
            obdIdentifier: draft.obdIdentifier,
            name: draft.name,
            manufacturer: draft.manufacturer,
            engineModel: draft.engineModel,
            powertrain: draft.powertrain,
            energySources: draft.energySources,
            tankCapacityLiters: draft.tankCapacityLiters,
            modelYear: draft.modelYear,
            note: draft.note,
            photoData: draft.photoData,
            isDefault: draft.isDefault,
            updatedAt: draft.updatedAt,
            deletedAt: draft.deletedAt,
            analysisPreferences: draft.analysisPreferences
        )
        send(.vehicleSaved(profile))
    }
}
#endif
