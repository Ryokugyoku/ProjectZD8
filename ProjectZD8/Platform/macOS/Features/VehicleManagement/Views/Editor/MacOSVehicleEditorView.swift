#if os(macOS)
import SwiftUI
import UniformTypeIdentifiers
import ZD8Domain

/// macOS で車両プロフィールと写真を編集し、ドラフト保護と保存時インラインエラー再試行を提供します。
struct MacOSVehicleEditorView: View {
    /// 保存前の編集値です。
    @State private var draft: VehicleProfile
    /// 手動追加時に編集する VIN 文字列です。
    @State private var vinInput: String
    /// 写真ファイル選択ダイアログの表示状態です。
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

    /// 編集対象と操作通知先から macOS 車両エディタを生成します。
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

    /// 統合ヘッダー、インラインエラーバナー、2 ペイン／縦積みの写真・入力欄を描画します。
    ///
    /// 責務: 写真選択や保存失敗で入力中ドラフトを保持したまま再試行・取消できる編集画面を提供します。
    var body: some View {
        let isVINEditable = GaragePresentationContent.isVINEditable(
            isRegistration: isRegistration,
            registrationOrigin: registrationOrigin
        )
        let canSave = GaragePresentationContent.canSaveProfile(name: draft.name, isSaving: isSaving)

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
        .onAppear { prepareEnergySourcesForEditing() }
        .onChange(of: editingSessionID) { _, _ in
            draft = vehicle
            vinInput = vehicle.vin
            prepareEnergySourcesForEditing()
        }
        .onChange(of: photoRevision) { _, _ in
            draft.photoData = vehicle.photoData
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
        let resolvedName = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = resolvedName.isEmpty ? String(localized: "garage.editor.title") : resolvedName
        return MacOSVehicleEditorPhotoPanel(
            photoData: draft.photoData,
            displayName: title,
            displayIdentifier: GaragePresentationContent.editorPreviewIdentifierText(
                for: draft,
                isVINEditable: isVINEditable,
                vinInput: vinInput
            ),
            isSaving: isSaving,
            onChoosePhoto: { isPhotoImporterPresented = true },
            onRemovePhoto: {
                draft.photoData = nil
                send(.photoRemoved)
            }
        )
    }

    /// 右側の入力セクション群を構築します。
    ///
    /// 責務: 編集ドラフトのバインディングとエネルギー源制約をフォーム部品へ接続します。
    /// - Parameter isVINEditable: VIN 編集を許可するかどうか。
    /// - Returns: 入力セクション群ビュー。
    private func formSectionsView(isVINEditable: Bool) -> some View {
        MacOSVehicleEditorFormSections(
            draft: $draft,
            vinInput: $vinInput,
            isVINEditable: isVINEditable,
            powertrain: powertrainSelection,
            energySource: energySourceSelection,
            availableEnergySources: VehicleEnergySourcePolicy.availableSources(for: draft.powertrain)
        )
        .frame(maxWidth: .infinity)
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
