import Foundation

/// ホーム画面全体の統一接続ステータスを表す表示モデルです。
///
/// `LiveTelemetryState`・`DefaultAdapterAvailability`・iOS 常駐リンク監視 `AdapterLinkSupervisionState` を統合し、
/// 接続済み表示は `telemetry.isReceiving` の裏付けがある時のみ返します。
struct HomeConnectionStatus: Equatable {
    /// 接続と常駐監視の段階を細分化した種別です。
    nonisolated enum Kind: Equatable, Sendable {
        /// `telemetry.isReceiving` により車両応答の継続受信が確認できている接続済み状態です。
        case connected
        /// 接続処理・対応 PID 探索・記録開始直後の接続中状態です。
        case connecting
        /// 取得が途切れ、リンク再接続やアダプター再初期化などの自動回復を試行中です。
        case recovering
        /// 応答途絶やリンク喪失により、回復猶予ウィンドウ内で一時停止中です。
        case paused
        /// 通信資源の安全な解放と記録終了を待っている切断中状態です。
        case disconnecting
        /// 常駐リンクが確立し、アダプター種別や ATMA 対応を初期化判定中です。
        case initializing
        /// 常駐リンク上で車両 ECU の応答を確認中です。
        case confirmingVehicle
        /// 車両確認窓口の試行上限に達し、次の再接続や前面復帰まで休止中です。
        case confirmationPaused
        /// 車両を検知し、VIN 読み取りを行っています。
        case readingVIN
        /// 車両を検知済みで、ユーザーの記録開始操作を待っています。
        case awaitingRecordingStart
        /// ユーザーが手動切断したため、同一走行が終了するまで自動記録を抑止保持中です。
        case heldAfterUserStop
        /// 未接続でデフォルトアダプターを検出済みのため接続可能な状態です。
        case readyToConnect
        /// デフォルトアダプターが未検出のため待機している状態です。
        case adapterNotDetected
        /// デフォルトアダプターが未設定の状態です。
        case adapterNotConfigured
    }

    /// ステータス表示の意味的な色調です。SwiftUI 非依存のトークンとして提供します。
    nonisolated enum Tone: Equatable, Sendable {
        /// 応答受信が裏付けられた接続済み状態の色調（グリーン）です。
        case connected
        /// 接続中・確認中・検知済みなど進行中の色調（アクセントシアン）です。
        case accent
        /// 回復中・一時停止・切断中・休止・ユーザー停止保持など注意が必要な色調（オレンジ）です。
        case warning
        /// 未接続待機・未検出・未設定のニュートラルな色調です。
        case neutral
    }

    /// ステータス表示に必要な文言キー・シンボル・色調・種別の組です。
    nonisolated struct Presentation: Equatable, Sendable {
        /// 細分化されたステータス種別です。
        let kind: Kind
        /// 表示文言のローカライズキーです。
        let statusKey: String
        /// 補助アイコンの SF Symbol 名です。
        let symbolName: String
        /// ステータスの意味的色調です。
        let tone: Tone
    }

    /// ナビゲーションバー／ツールバーの主要アクション種別です。
    nonisolated enum ToolbarAction: Equatable, Sendable {
        /// 進行中の接続・記録を安全に切断します。`isEnabled` が `false` の時は切断処理中として無効化します。
        case disconnect(isEnabled: Bool)
        /// 検出済みのデフォルトアダプターへ手動接続します。接続先が `nil` の時はボタンを無効化します。
        case connect(OBDConnectionEndpoint?)
        /// アダプター設定画面へ誘導します。
        case setupAdapter
    }

    /// 細分化されたステータス種別です。
    let kind: Kind
    /// 表示文言のローカライズキーです。
    let statusKey: String
    /// 補助アイコンの SF Symbol 名です。
    let symbolName: String
    /// ステータスの意味的色調です。
    let tone: Tone
    /// `telemetry.isReceiving` の裏付けがある真の「接続済み」かどうかです。
    let isVerifiedConnected: Bool
    /// ホーム上でセッション配置（接続進行中・接続済み・一時停止・切断中）にあるかどうかです。
    let isConnectionActive: Bool
    /// 通信終了処理中で切断操作を無効にすべきかどうかです。
    let isDisconnecting: Bool
    /// デフォルトアダプターの表示名です。未設定時は `nil` です。
    let adapterName: String?
    /// ナビバー／ツールバーに表示する主要アクションです。
    let toolbarAction: ToolbarAction

    /// テレメトリ状態・デフォルトアダプター可否・接続終端・常駐監視状態から統一ステータスを生成します。
    ///
    /// 責務: `telemetry` の進行中状態を最優先しつつ、`isReceiving` 裏付け時のみ `.connected` を返し、
    /// 未接続時は常駐監視状態とアダプター可否から一貫したステータス・記号・色調・ツールバー操作を決定します。
    /// - Parameters:
    ///   - telemetry: 現在のリアルタイム表示状態。
    ///   - defaultAdapterAvailability: 保存済みデフォルトアダプターの可否。
    ///   - connectionEndpoint: OS 規則で解決された接続先。接続不能なら `nil`。
    ///   - supervisionState: iOS 常駐リンク監視の状態。macOS や未連携時は `nil`。
    ///   - defaultAdapterTransport: 既定アダプターの物理接続方式。未指定時は `nil`。
    ///   - linkState: iOS 常駐リンクの現在状態。未指定または macOS では `nil`。
    init(
        telemetry: LiveTelemetryState,
        defaultAdapterAvailability: DefaultAdapterAvailability,
        connectionEndpoint: OBDConnectionEndpoint?,
        supervisionState: AdapterLinkSupervisionState? = nil,
        defaultAdapterTransport: OBDConnectionEndpoint.Transport? = nil,
        linkState: AdapterLinkState? = nil
    ) {
        let presentation = Self.resolvePresentation(
            telemetry: telemetry,
            availability: defaultAdapterAvailability,
            supervisionState: supervisionState,
            defaultAdapterTransport: defaultAdapterTransport,
            linkState: linkState
        )
        kind = presentation.kind
        statusKey = presentation.statusKey
        symbolName = presentation.symbolName
        tone = presentation.tone
        isVerifiedConnected = telemetry.isReceiving
        isConnectionActive = telemetry.isConnectionActive
        isDisconnecting = telemetry.isDisconnecting
        adapterName = defaultAdapterAvailability.displayName
        toolbarAction = Self.resolveToolbarAction(
            telemetry: telemetry,
            availability: defaultAdapterAvailability,
            connectionEndpoint: connectionEndpoint
        )
    }

    /// 常駐リンク監視状態・デフォルトアダプター可否・常駐リンク状態・接続方式から未接続時の表示内容を返します。
    ///
    /// 責務: `AdapterLinkSupervisionState`・`AdapterLinkState`・`OBDConnectionEndpoint.Transport`・`DefaultAdapterAvailability` を
    /// 文言キー・SF Symbol・色調へ変換し、アダプターカードと統一ステータス間で判定を共有します。
    /// - Parameters:
    ///   - supervisionState: iOS 常駐リンク監視の状態。未指定または macOS では `nil`。
    ///   - availability: 保存済みデフォルトアダプターの可否。
    ///   - linkState: iOS 常駐リンクの現在状態。未指定時は `nil`。
    ///   - connectionTransport: 既定アダプターの物理接続方式。未指定時は `nil`。
    /// - Returns: 種別・文言キー・シンボル・色調をまとめた表示表現。
    nonisolated static func standbyPresentation(
        for supervisionState: AdapterLinkSupervisionState?,
        availability: DefaultAdapterAvailability,
        linkState: AdapterLinkState? = nil,
        connectionTransport: OBDConnectionEndpoint.Transport? = nil
    ) -> Presentation {
        guard let supervisionState else {
            return fallbackPresentation(
                for: availability,
                linkState: linkState,
                connectionTransport: connectionTransport
            )
        }
        switch supervisionState {
        case .standby:
            return fallbackPresentation(
                for: availability,
                linkState: linkState,
                connectionTransport: connectionTransport
            )
        case .initializing:
            return Presentation(
                kind: .initializing,
                statusKey: "home.connection_status.initializing",
                symbolName: "antenna.radiowaves.left.and.right",
                tone: .accent
            )
        case let .confirmingVehicle(confirmation):
            return confirmationPresentation(for: confirmation)
        case let .vehicleDetected(_, phase: phase):
            return detectedVehiclePresentation(for: phase)
        case .recording:
            return connectingPresentation()
        case .finishing:
            return disconnectingPresentation()
        case .heldAfterUserStop:
            return Presentation(
                kind: .heldAfterUserStop,
                statusKey: "home.connection_status.held_after_user_stop",
                symbolName: "hand.raised.fill",
                tone: .warning
            )
        }
    }

    /// 接続中フェーズを優先して表示内容を解決します。
    ///
    /// 責務: `telemetry.isConnectionActive` が真の間は `telemetry.phase` に従い、偽の間は常駐監視と既定アダプター可否へ委譲します。
    private static func resolvePresentation(
        telemetry: LiveTelemetryState,
        availability: DefaultAdapterAvailability,
        supervisionState: AdapterLinkSupervisionState?,
        defaultAdapterTransport: OBDConnectionEndpoint.Transport?,
        linkState: AdapterLinkState?
    ) -> Presentation {
        guard telemetry.isConnectionActive else {
            return standbyPresentation(
                for: supervisionState,
                availability: availability,
                linkState: linkState,
                connectionTransport: defaultAdapterTransport
            )
        }
        switch telemetry.phase {
        case .loaded:
            return Presentation(
                kind: .connected,
                statusKey: "home.connection_status.connected",
                symbolName: "checkmark.circle.fill",
                tone: .connected
            )
        case .reading:
            return connectingPresentation()
        case .paused:
            return pausedPresentation(pauseStatus: telemetry.pauseStatus)
        case .stopping:
            return disconnectingPresentation()
        case .idle, .failed:
            return standbyPresentation(
                for: supervisionState,
                availability: availability,
                linkState: linkState,
                connectionTransport: defaultAdapterTransport
            )
        }
    }

    /// ツールバーの主要アクションを決定します。
    ///
    /// 責務: 接続中なら切断、未接続で検出済みなら接続、それ以外はアダプター設定へ振り分けます。
    private static func resolveToolbarAction(
        telemetry: LiveTelemetryState,
        availability: DefaultAdapterAvailability,
        connectionEndpoint: OBDConnectionEndpoint?
    ) -> ToolbarAction {
        if telemetry.isConnectionActive {
            return .disconnect(isEnabled: !telemetry.isDisconnecting)
        }
        if availability.isDetected {
            return .connect(connectionEndpoint)
        }
        return .setupAdapter
    }

    /// 接続中状態の表示表現を返します。
    ///
    /// 責務: 読取開始中および記録開始要求直後の共通表現を返します。
    nonisolated private static func connectingPresentation() -> Presentation {
        Presentation(
            kind: .connecting,
            statusKey: "home.connection_status.connecting",
            symbolName: "dot.radiowaves.left.and.right",
            tone: .accent
        )
    }

    /// 切断中状態の表示表現を返します。
    ///
    /// 責務: セッション終了待ちおよび常駐リンク終了直前の共通表現を返します。
    nonisolated private static func disconnectingPresentation() -> Presentation {
        Presentation(
            kind: .disconnecting,
            statusKey: "home.connection_status.disconnecting",
            symbolName: "stop.circle.fill",
            tone: .warning
        )
    }

    /// 一時停止・自動回復中の表示表現を返します。
    ///
    /// 責務: 回復実行中と猶予待機中を区別した表示表現を返します。
    private static func pausedPresentation(pauseStatus: LiveTelemetryPauseStatus?) -> Presentation {
        if pauseStatus?.isRecovering == true {
            return Presentation(
                kind: .recovering,
                statusKey: "home.connection_status.recovering",
                symbolName: "arrow.clockwise.circle.fill",
                tone: .warning
            )
        }
        return Presentation(
            kind: .paused,
            statusKey: "home.connection_status.paused",
            symbolName: "pause.circle.fill",
            tone: .warning
        )
    }

    /// 車両確認中の表示表現を返します。
    ///
    /// 責務: 低頻度確認中と試行上限休止中を区別した表示表現を返します。
    nonisolated private static func confirmationPresentation(
        for confirmation: AdapterLinkVehicleConfirmation
    ) -> Presentation {
        switch confirmation.phase {
        case .probing:
            Presentation(
                kind: .confirmingVehicle,
                statusKey: "home.connection_status.confirming_vehicle",
                symbolName: "magnifyingglass",
                tone: .accent
            )
        case .paused:
            Presentation(
                kind: .confirmationPaused,
                statusKey: "home.connection_status.confirmation_paused",
                symbolName: "pause.circle.fill",
                tone: .warning
            )
        }
    }

    /// 車両検知後の段階に対応する表示表現を返します。
    ///
    /// 責務: VIN 読取中と記録開始待ちを区別した表示表現を返します。
    nonisolated private static func detectedVehiclePresentation(
        for phase: AdapterLinkVehicleDetectionPhase
    ) -> Presentation {
        switch phase {
        case .readingVIN:
            Presentation(
                kind: .readingVIN,
                statusKey: "home.connection_status.reading_vin",
                symbolName: "car.side.fill",
                tone: .accent
            )
        case .awaitingRecordingStart:
            Presentation(
                kind: .awaitingRecordingStart,
                statusKey: "home.connection_status.awaiting_recording_start",
                symbolName: "car.side.fill",
                tone: .accent
            )
        }
    }

    /// 常駐監視が待機中または非存在時のフォールバック表示表現を返します。
    ///
    /// 責務: 既定アダプターの検出状態・接続方式・常駐リンク状態に応じた未接続表示表現を返します。
    nonisolated private static func fallbackPresentation(
        for availability: DefaultAdapterAvailability,
        linkState: AdapterLinkState?,
        connectionTransport: OBDConnectionEndpoint.Transport?
    ) -> Presentation {
        switch availability {
        case .detected:
            detectedFallbackPresentation(linkState: linkState, connectionTransport: connectionTransport)
        case .notDetected:
            notDetectedFallbackPresentation(linkState: linkState, connectionTransport: connectionTransport)
        case .notConfigured:
            Presentation(
                kind: .adapterNotConfigured,
                statusKey: "home.adapter.setup_required",
                symbolName: "exclamationmark.circle.fill",
                tone: .neutral
            )
        }
    }

    /// 検出済みアダプター時のフォールバック表示表現を返します。
    ///
    /// 責務: Bluetooth Classic 手動接続や常駐リンクの接続/探索中状態を反映した表示表現を返します。
    nonisolated private static func detectedFallbackPresentation(
        linkState: AdapterLinkState?,
        connectionTransport: OBDConnectionEndpoint.Transport?
    ) -> Presentation {
        if connectionTransport == .bluetoothClassic {
            return Presentation(
                kind: .readyToConnect,
                statusKey: "home.connection_status.classic_manual_ready",
                symbolName: "checkmark.circle.fill",
                tone: .neutral
            )
        }
        if connectionTransport == .bluetoothLowEnergy,
           let linkState,
           linkState == .connecting || linkState == .discovering,
           let activePresentation = linkPresentation(for: linkState) {
            return activePresentation
        }
        return Presentation(
            kind: .readyToConnect,
            statusKey: "home.adapter.detected",
            symbolName: "checkmark.circle.fill",
            tone: .neutral
        )
    }

    /// 未検出アダプター時のフォールバック表示表現を返します。
    ///
    /// 責務: Bluetooth Classic 手動専用表示または常駐BLEリンクの現在状態・停止理由を返します。
    nonisolated private static func notDetectedFallbackPresentation(
        linkState: AdapterLinkState?,
        connectionTransport: OBDConnectionEndpoint.Transport?
    ) -> Presentation {
        if connectionTransport == .bluetoothClassic {
            return Presentation(
                kind: .adapterNotDetected,
                statusKey: "home.connection_status.classic_manual_not_detected",
                symbolName: "exclamationmark.circle.fill",
                tone: .neutral
            )
        }
        if connectionTransport == .bluetoothLowEnergy,
           let linkState,
           let linkPresentation = linkPresentation(for: linkState) {
            return linkPresentation
        }
        return Presentation(
            kind: .adapterNotDetected,
            statusKey: "home.adapter.not_detected",
            symbolName: "exclamationmark.circle.fill",
            tone: .neutral
        )
    }
}
