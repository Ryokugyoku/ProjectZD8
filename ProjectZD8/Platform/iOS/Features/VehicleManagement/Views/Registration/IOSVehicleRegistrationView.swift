#if os(iOS)
import SwiftUI

/// iPhone で OBD 識別確認と未登録車両の入力を行います。
struct IOSVehicleRegistrationView: View {
    /// Application が公開する現在の車両管理状態です。
    let state: VehicleManagementState
    /// 車両管理操作の通知先です。
    let send: (VehicleManagementAction) -> Void

    /// 現在段階に対応する iPhone 専用の登録導線を提供します。
    ///
    /// 責務: OBD 識別状態を待機、確認、入力、失敗のいずれかへ描画します。
    var body: some View {
        Group {
            switch state.phase {
            case .identifying, .loading:
                identifyingView
            case .confirmingIdentification:
                if let snapshot = state.pendingIdentification {
                    IOSVehicleIdentificationConfirmationView(
                        snapshot: snapshot,
                        unlinkedCandidates: VehicleProfileMergeFlow().unlinkedCandidateVehicles(in: state.vehicles),
                        isPersistenceBusy: state.isPersistenceBusy,
                        failureKey: state.failureKey,
                        send: send
                    )
                }
            case .registering, .editing:
                if let vehicle = state.editingVehicle {
                    IOSVehicleEditorView(
                        vehicle: vehicle,
                        editingSessionID: state.editingSessionID,
                        photoRevision: state.photoRevision,
                        specificationLookup: state.specificationLookup,
                        isSaving: state.isSaving,
                        isRegistration: state.phase == .registering,
                        registrationOrigin: state.registrationOrigin,
                        editorFailureKey: state.editorFailureKey,
                        send: send
                    )
                }
            case .failed:
                failureView
            case .idle, .readyToConnect:
                EmptyView()
            }
        }
        .navigationTitle("garage.registration.navigation")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("ios-vehicle-registration")
    }

    /// OBD 車両識別の実行中に表示する待機画面です。
    private var identifyingView: some View {
        VStack(spacing: DesignSpacingTokens.lg) {
            ZStack {
                Circle()
                    .fill(DesignColorTokens.accentCyan.opacity(0.12))
                    .frame(width: 108, height: 108)
                Image(systemName: "car.side.fill")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
            }
            ProgressView()
                .controlSize(.large)
                .tint(DesignColorTokens.accentCyan)
            VStack(spacing: DesignSpacingTokens.xs) {
                Text("garage.connection.in_progress")
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("garage.identification.loading_hint")
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(DesignSpacingTokens.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DesignColorTokens.backgroundGrouped.ignoresSafeArea())
    }

    /// OBD 識別失敗時のエラー詳細と再試行・取消操作を表示します。
    private var failureView: some View {
        VStack(spacing: DesignSpacingTokens.lg) {
            VStack(spacing: DesignSpacingTokens.md) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.largeTitle)
                    .foregroundStyle(DesignColorTokens.destructiveRed)
                Text("garage.error.title")
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(LocalizedStringKey(state.failureKey ?? "garage.error.obd_unavailable"))
                    .font(DesignTypographyTokens.body)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                if let stage = state.identificationFailureStage {
                    HStack(spacing: DesignSpacingTokens.xs) {
                        Text("garage.identification.failure_stage")
                        Text(stage.diagnosticCode)
                    }
                    .designNumericFont(DesignTypographyTokens.caption.monospaced())
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .accessibilityIdentifier("ios-vehicle-identification-failure-stage")
                }
            }
            .padding(DesignSpacingTokens.xl)
            .frame(maxWidth: .infinity)
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))

            HStack(spacing: DesignSpacingTokens.md) {
                Button("garage.retry") {
                    send(.identificationRetryRequested)
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignColorTokens.accentCyan)
                .controlSize(.large)

                Button("garage.cancel", role: .cancel) {
                    send(.registrationCancelled)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
        .padding(DesignSpacingTokens.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DesignColorTokens.backgroundGrouped.ignoresSafeArea())
    }
}
#endif
