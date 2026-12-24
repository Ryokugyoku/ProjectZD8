#if os(iOS)
import Observation
import SwiftUI
import UIKit
import ZD8Domain

/// 接続セッション正本・PID継続取得・車両一覧の変化と前面復帰を、記録中の常時表示(Live Activity)のユースケースへ伝えます。
///
/// 表示の判断は `RecordingSessionActivityUseCase` に任せ、この型は状態の観測と単一状態源 `RecordingSessionActivityInput` の組み立てだけを行います。
/// 状態は画面の表示を待たずに観測するため、バックグラウンドで始まった記録や起動後に読み込まれた車両プロフィールも即座に反映します。
@MainActor
final class IOSRecordingSessionActivityDriver {
    /// SwiftUI の `ScenePhase` を優先し、未受信時は `UIApplication.applicationState` で前面判定を行う保持箱です。
    @MainActor
    private final class ForegroundTracker {
        /// 直近に通知されたシーン段階です。`launch()` 直後の未通知時は `nil` です。
        var latestScenePhase: ScenePhase?
        /// アプリケーション状態の参照元です。
        private let applicationState: @MainActor () -> UIApplication.State

        /// 参照元を固定して生成します。
        ///
        /// 責務: `UIApplication.applicationState` 参照境界を保持します。
        /// - Parameter applicationState: 現在の `UIApplication.State` を返す処理。
        init(applicationState: @escaping @MainActor () -> UIApplication.State) {
            self.applicationState = applicationState
        }

        /// 現在アプリが操作可能な前面にあるかどうかです。
        var isForeground: Bool {
            latestScenePhase.map { $0 == .active } ?? (applicationState() == .active)
        }
    }

    /// 記録中の常時表示を制御するユースケースです。
    private let useCase: RecordingSessionActivityUseCase
    /// 観測するPID継続取得のモデルです。
    private let liveTelemetry: LiveTelemetryModel
    /// 開始・終了時刻と車両の単一状態源である接続セッションモデルです。
    private let connectionSessionLifecycle: ConnectionSessionLifecycleModel
    /// BG 起動後に車両プロフィールを再解決するための車両管理モデルです。
    private let vehicleManagement: VehicleManagementModel
    /// 前面判定を保持するトラッカーです。
    private let foregroundTracker: ForegroundTracker
    /// `launch()` 済みであれば `true` です。重複起動を防ぎます。
    private var isLaunched = false
    /// 既に終了表示へ反映済みの直近終了セッションIDです。別セッションの終了で古い終了時刻を再利用しないために保持します。
    private var consumedEndedSessionID: ConnectionSessionID?

    /// ユースケースと観測元を固定して生成します。
    ///
    /// 責務: 事実の送り先と観測元を結び付けます。観測は `launch()` で始めます。
    /// - Parameters:
    ///   - useCase: 記録中の常時表示を制御するユースケース。
    ///   - liveTelemetry: 観測するPID継続取得のモデル。
    ///   - connectionSessionLifecycle: セッション開始・終了時刻と車両正本の観測元。
    ///   - vehicleManagement: 車両名・写真解決に使う車両管理モデル。
    convenience init(
        useCase: RecordingSessionActivityUseCase,
        liveTelemetry: LiveTelemetryModel,
        connectionSessionLifecycle: ConnectionSessionLifecycleModel,
        vehicleManagement: VehicleManagementModel
    ) {
        self.init(
            useCase: useCase,
            liveTelemetry: liveTelemetry,
            connectionSessionLifecycle: connectionSessionLifecycle,
            vehicleManagement: vehicleManagement,
            foregroundTracker: ForegroundTracker { UIApplication.shared.applicationState }
        )
    }

    /// 前面トラッカーを含めて依存を注入して生成します。
    ///
    /// 責務: テスト・本番共通で観測対象と前面トラッカーを固定します。
    private init(
        useCase: RecordingSessionActivityUseCase,
        liveTelemetry: LiveTelemetryModel,
        connectionSessionLifecycle: ConnectionSessionLifecycleModel,
        vehicleManagement: VehicleManagementModel,
        foregroundTracker: ForegroundTracker
    ) {
        self.useCase = useCase
        self.liveTelemetry = liveTelemetry
        self.connectionSessionLifecycle = connectionSessionLifecycle
        self.vehicleManagement = vehicleManagement
        self.foregroundTracker = foregroundTracker
    }

    /// ActivityKit・App Group共有コンテナ・統合ログの実装を注入した型を生成します。
    ///
    /// 責務: 常時表示のユースケースへ具象の境界・`ScenePhase` 優先の前面状態・車両プロフィールの参照先を結び付けます。
    /// - Parameters:
    ///   - liveTelemetry: 観測するPID継続取得のモデル。
    ///   - connectionSessionLifecycle: 開始・終了時刻と車両の単一状態源。
    ///   - vehicleManagement: 車両名と写真を引く車両管理のモデル。
    /// - Returns: 観測が未開始の型。`launch()` で開始します。
    static func make(
        liveTelemetry: LiveTelemetryModel,
        connectionSessionLifecycle: ConnectionSessionLifecycleModel,
        vehicleManagement: VehicleManagementModel
    ) -> IOSRecordingSessionActivityDriver {
        let foregroundTracker = ForegroundTracker { UIApplication.shared.applicationState }
        let lifecycleDiagnostics = OSLogRecordingSessionActivityLifecycleDiagnosticsAdapter()
        let useCase = RecordingSessionActivityUseCase(
            activity: ActivityKitRecordingSessionActivityAdapter(lifecycleDiagnostics: lifecycleDiagnostics),
            photos: AppGroupSessionActivityVehiclePhotoStore(),
            diagnostics: OSLogRecordingSessionActivityDiagnosticsAdapter(),
            isForeground: { foregroundTracker.isForeground },
            vehicleProfile: { id in vehicleManagement.state.vehicles.first { $0.id == id } },
            lifecycleDiagnostics: lifecycleDiagnostics
        )
        return IOSRecordingSessionActivityDriver(
            useCase: useCase,
            liveTelemetry: liveTelemetry,
            connectionSessionLifecycle: connectionSessionLifecycle,
            vehicleManagement: vehicleManagement,
            foregroundTracker: foregroundTracker
        )
    }

    /// 現在の前面判定結果を返します。
    var isForeground: Bool {
        foregroundTracker.isForeground
    }

    /// 起動を伝えて状態の観測を始めます。アプリ起動時(BLEの状態復元による背面起動を含む)に1回だけ呼びます。
    ///
    /// 責務: 重複起動を防ぎ、前回のプロセスが残した表示の片付けを先に伝えてから、統合入力の継続観測を始めます。
    func launch() {
        guard !isLaunched else { return }
        isLaunched = true
        useCase.appDidLaunch()
        observeInputState()
    }

    /// SwiftUI の `scenePhase` 変化を受け取り、前面判定の基準を更新します。
    ///
    /// 責務: `.inactive` 遷移中などの誤った前面判定を防ぐため、最新の `ScenePhase` を保持します。
    /// - Parameter phase: 現在の `ScenePhase`。
    func scenePhaseDidChange(_ phase: ScenePhase) {
        foregroundTracker.latestScenePhase = phase
    }

    /// アプリが前面へ戻ったこと(`scenePhase == .active`)を伝えます。
    ///
    /// 責務: 前面復帰をユースケースの入力へ写します。
    func appDidBecomeActive() {
        useCase.appDidEnterForeground()
    }

    /// セッション正本・テレメトリ状態・車両一覧を同時に観測し、次の変化を1回だけ登録します。
    ///
    /// 責務: 4つの観測対象から単一状態源 `RecordingSessionActivityInput` を組み立ててユースケースへ渡し、変化後にメインアクターで繰り返します。
    private func observeInputState() {
        let snapshot = withObservationTracking {
            (
                telemetry: liveTelemetry.state,
                activeSession: connectionSessionLifecycle.activeSession,
                lastEndedSession: connectionSessionLifecycle.lastEndedSession,
                vehicles: vehicleManagement.state.vehicles
            )
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.observeInputState() }
        }
        let input = makeInput(
            telemetry: snapshot.telemetry,
            activeSession: snapshot.activeSession,
            lastEndedSession: snapshot.lastEndedSession,
            vehicles: snapshot.vehicles
        )
        useCase.inputDidChange(input)
    }

    /// テレメトリ状態・接続セッション正本・車両一覧から統合入力を構築します。
    ///
    /// 責務: 進行中は `activeSession`、終了時は `lastEndedSession`（未保存/失敗時は `activeSession` やテレメトリ側時刻）を参照し、
    /// BG 起動後の車両一覧読込完了も反映できる単一入力へまとめます。
    private func makeInput(
        telemetry: LiveTelemetryState,
        activeSession: ConnectionSession?,
        lastEndedSession: ConnectionSession?,
        vehicles: [VehicleProfile]
    ) -> RecordingSessionActivityInput {
        let sourceSession = resolvedSourceSession(
            isConnectionActive: telemetry.isConnectionActive,
            activeSession: activeSession,
            lastEndedSession: lastEndedSession
        )
        let vehicleID = sourceSession?.vehicle?.id ?? telemetry.vehicle?.vehicleID
        let vehicleName = vehicleID.flatMap { id in vehicles.first { $0.id == id }?.name }
            ?? sourceSession?.vehicle?.name
        let sessionEndedAt = telemetry.isConnectionActive ? nil : sourceSession?.endedAt
        return RecordingSessionActivityInput(
            phase: inputPhase(for: telemetry.phase),
            samples: telemetry.samples,
            receivedResponseCount: telemetry.receivedResponseCount,
            failureKey: telemetry.failureKey,
            pauseStatusKey: telemetry.pauseStatus?.statusKey,
            vehicleID: vehicleID,
            vehicleName: vehicleName,
            sessionStartedAt: sourceSession?.startedAt,
            sessionEndedAt: sessionEndedAt,
            acquisitionLoadSummary: telemetry.lastAcquisitionLoadSummary
        )
    }

    /// 接続状態に応じて参照すべきセッション正本を決定します。
    ///
    /// 責務: 記録中は終了済みIDの消費記録を消去して `activeSession` のみを参照し、終了時は未消費の `lastEndedSession`、無ければ未保存の `activeSession` を返します。
    private func resolvedSourceSession(
        isConnectionActive: Bool,
        activeSession: ConnectionSession?,
        lastEndedSession: ConnectionSession?
    ) -> ConnectionSession? {
        if isConnectionActive {
            consumedEndedSessionID = nil
            return activeSession
        }
        if let lastEndedSession, lastEndedSession.id != consumedEndedSessionID {
            consumedEndedSessionID = lastEndedSession.id
            return lastEndedSession
        }
        return activeSession
    }

    /// `LiveTelemetryState.Phase` を `RecordingSessionActivityInput.Phase` へ変換します。
    ///
    /// 責務: LiveTelemetry の状態型に依存しない入力段階へ写像します。
    /// - Parameter phase: テレメトリ取得の現在段階。
    /// - Returns: 常時表示入力の段階。
    private func inputPhase(for phase: LiveTelemetryState.Phase) -> RecordingSessionActivityInput.Phase {
        switch phase {
        case .idle: .idle
        case .reading: .reading
        case .loaded: .loaded
        case .paused: .paused
        case .stopping: .stopping
        case .failed: .failed
        }
    }
}
#endif
