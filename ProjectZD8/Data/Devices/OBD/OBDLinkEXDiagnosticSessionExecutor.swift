import Foundation
import ZD8Domain

/// OBDLink EX/MX+ 上で Service 03 / 07 / 0A と Service 02（フレーム 0）を安全に単発実行する値型セッション実行器です。
///
/// actor 境界でチャネル・トランスポート・ヘッダー状態を受け取り、`ATDPN` 判定・`0x7DF`/`ATCRA` 適用・
/// `ATH1` 切替・故障コード/フリーズフレーム取得・`ATH0` 復帰を実行し、更新後のヘッダー状態とチャネル処遇を返します。
nonisolated struct OBDLinkEXDiagnosticSessionExecutor: Sendable {
    /// 診断セッション完了後の共有チャネル処遇です。
    enum SessionDisposition: Sendable {
        /// `ATH0`・`0x7DF`・`ATCRA` 復帰が完了し、通常取得へそのまま再利用できる状態です。
        case keepActive(SerializedELMCommandChannel)
        /// タイムアウト・キャンセル・終了時復帰失敗によりチャネル境界またはヘッダー保証を失ったため、チャネルのみ放棄します。
        case abandonChannel
        /// 物理トランスポート障害によりセッション全体を閉じるべき状態です。
        case closeSession
    }

    /// 診断セッション実行の actor 境界向け戻り値です。
    struct ExecutionResult: Sendable {
        /// 終了時復帰を含む処理後のヘッダー・受信フィルタ状態です。
        let headerState: ELM327ChannelHeaderState
        /// 共有チャネルの最終処遇です。
        let sessionDisposition: SessionDisposition
        /// 生スナップショット取得結果または送出エラーです。
        let outcome: Result<DiagnosticTroubleCodeRawSnapshot, any Error>
    }

    /// 診断セッション実行中の可変コンテキストです。
    private struct SessionContext {
        var channel: SerializedELMCommandChannel?
        var headerState: ELM327ChannelHeaderState
        var transportLost = false
        var channelAbandoned = false
        var wasCancelled = false
    }

    /// Service 02 フリーズフレーム収集の中間状態です。
    private struct FreezeFrameCollectionState {
        var triggerDTCCode: String?
        var entries: [FreezeFrameRawReading] = []
        var consecutiveTimeouts = 0
        var timedOutBudgetExceeded = false
        var hadTransportError = false
    }

    /// コマンド送受信エラーの共通分類です。
    private enum CommandFailureDisposition {
        case timedOut
        case transportFailure
        case cancelled
        case malformed
    }

    /// Service 02 割り込み収集の全体時間予算（8 秒）です。
    static let freezeFrameBudgetNanoseconds: UInt64 = 8_000_000_000
    /// Service 02 割り込み収集を打ち切る連続タイムアウト回数の上限です。
    static let maxConsecutiveFreezeFrameTimeouts = 2

    /// 経過時間予算計測用の単調時計です。
    private let clock: any MonotonicClockPort
    /// スキャン完了時刻の生成処理です。
    private let now: @Sendable () -> Date
    /// チャネル設定・ヘッダー復帰実行器です。
    private let configurator = ELM327ChannelConfigurator()
    /// Service 03 / 07 / 0A 応答パーサです。
    private let dtcParser = ELM327DTCResponseParser()
    /// Service 02 応答パーサです。
    private let freezeFrameParser = ELM327FreezeFrameResponseParser()

    /// 診断セッション実行器を生成します。
    ///
    /// 責務: 時間予算計測用の単調時計とスキャン時刻生成境界を注入して実行器を構築します。
    /// - Parameters:
    ///   - clock: 単調時計（既定は `ContinuousMonotonicClock`）。
    ///   - now: スキャン時刻生成クロージャ（既定は `Date.init`）。
    init(
        clock: any MonotonicClockPort = ContinuousMonotonicClock(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.clock = clock
        self.now = now
    }

    /// 診断スキャンを実行し、復帰後のヘッダー状態・チャネル処遇・取得結果を返します。
    ///
    /// 責務: `0x7DF`/`ATCRA` 初期化、`ATDPN` 判定、`ATH1` 切替、03/07/0A・02 実行、終了時 `ATH0` 復帰を一貫実行します。
    /// - Parameters:
    ///   - channel: 初期化済みの直列コマンドチャネル。
    ///   - transport: 開いている物理またはモックトランスポート。
    ///   - initialHeaderState: セッション開始時点のヘッダー状態。
    /// - Returns: 更新済みヘッダー状態、チャネル処遇、およびスナップショットまたはエラー。
    func execute(
        channel: SerializedELMCommandChannel,
        transport: any OBDCommandTransport,
        initialHeaderState: ELM327ChannelHeaderState
    ) async -> ExecutionResult {
        var context = SessionContext(channel: channel, headerState: initialHeaderState)
        if let setupError = await prepareStandardRouting(context: &context, transport: transport) {
            let disposition = await finalizeSession(context: &context)
            return ExecutionResult(headerState: context.headerState, sessionDisposition: disposition, outcome: .failure(setupError))
        }

        let detected = await detectProtocol(context: &context, transport: transport)
        await enableHeadersIfSupported(for: detected.family, context: &context, transport: transport)

        let outcomes = await readAllTroubleCodeServices(protocolFamily: detected.family, context: &context, transport: transport)
        let freezeFrame = await readFreezeFrameIfNeeded(serviceOutcomes: outcomes, context: &context, transport: transport)
        let disposition = await finalizeSession(context: &context)
        if context.wasCancelled {
            return ExecutionResult(headerState: context.headerState, sessionDisposition: disposition, outcome: .failure(CancellationError()))
        }
        let allCodes = DiagnosticTroubleCodeKind.allCases.flatMap { outcomes[$0]?.codes ?? [] }
        let snapshot = DiagnosticTroubleCodeRawSnapshot(
            scannedAt: now(),
            protocolLabel: detected.label,
            serviceOutcomes: outcomes,
            codes: allCodes,
            rawFreezeFrame: freezeFrame
        )
        return ExecutionResult(headerState: context.headerState, sessionDisposition: disposition, outcome: .success(snapshot))
    }

    /// 診断コマンド送信前に送信ヘッダー `0x7DF` と `ATCRA` 解除を適用します。
    ///
    /// 責務: 車種専用 PID 読取後の残留ヘッダー・受信フィルタを診断開始前に必ず標準状態へ戻します。
    private func prepareStandardRouting(
        context: inout SessionContext,
        transport: any OBDCommandTransport
    ) async -> (any Error)? {
        guard let activeChannel = context.channel else { return OBDPIDTelemetryError.connectionLost }
        do {
            context.headerState = try await configurator.applyTransmitHeader(0x7DF, currentState: context.headerState, using: activeChannel)
            context.headerState = try await configurator.applyReceiveHeader(nil, currentState: context.headerState, using: activeChannel)
            return nil
        } catch OBDPIDTelemetryError.commandRejected {
            context.channelAbandoned = true
            return OBDPIDTelemetryError.commandRejected
        } catch {
            switch await handleCommandError(error, context: &context, transport: transport) {
            case .timedOut:
                context.channelAbandoned = true
                return OBDPIDTelemetryError.noVehicleResponse
            case .transportFailure:
                return OBDPIDTelemetryError.connectionLost
            case .cancelled:
                return CancellationError()
            case .malformed:
                context.channelAbandoned = true
                return error
            }
        }
    }

    /// `ATDPN` を実行してプロトコル系統と表示用ラベルを判定します。
    ///
    /// 責務: CAN / 非 CAN / 不明の分類と `protocolLabel` 生成を行い、通信異常時は安全にチャネル保護します。
    private func detectProtocol(
        context: inout SessionContext,
        transport: any OBDCommandTransport
    ) async -> (family: ELM327ProtocolFamily, label: String?) {
        guard !context.wasCancelled, !context.transportLost, let activeChannel = context.channel else {
            return (.unknown, nil)
        }
        do {
            let response = try await activeChannel.execute(ELM327Command.protocolDescriptionNumber)
            let family = ELM327ProtocolFamily.classify(atdpnResponse: response)
            return (family, Self.formatProtocolLabel(atdpnResponse: response, family: family))
        } catch {
            _ = await handleCommandError(error, context: &context, transport: transport)
            return (.unknown, nil)
        }
    }

    /// CAN または不明プロトコル時に `ATH1` を有効化し、拒否時は `ATH0` のまま継続します。
    ///
    /// 責務: ECU CAN ID 分離のためのヘッダー有効化を試み、クローン機での拒否時は安全にフォールバックします。
    private func enableHeadersIfSupported(
        for family: ELM327ProtocolFamily,
        context: inout SessionContext,
        transport: any OBDCommandTransport
    ) async {
        guard family == .can || family == .unknown,
              !context.wasCancelled,
              !context.transportLost,
              let activeChannel = context.channel else {
            return
        }
        let wasHeadersDisabled = context.headerState.isHeadersEnabled == false
            && !context.headerState.requiresHeadersOffOnResync
        context.headerState.markHeadersOnAttempted()
        do {
            context.headerState = try await configurator.applyHeadersEnabled(true, currentState: context.headerState, using: activeChannel)
        } catch OBDPIDTelemetryError.commandRejected {
            if wasHeadersDisabled {
                context.headerState.clearHeadersOnResyncRequirement()
            }
            return
        } catch {
            _ = await handleCommandError(error, context: &context, transport: transport)
        }
    }

    /// Service 03 / 07 / 0A を順番に実行し、サービス種別ごとの明示的な読取結果を返します。
    ///
    /// 責務: 全 3 種の DTC サービスを実行し、キャンセル・タイムアウト・切断を個別結果およびコンテキストへ反映します。
    private func readAllTroubleCodeServices(
        protocolFamily: ELM327ProtocolFamily,
        context: inout SessionContext,
        transport: any OBDCommandTransport
    ) async -> [DiagnosticTroubleCodeKind: DiagnosticServiceReadOutcome] {
        var outcomes: [DiagnosticTroubleCodeKind: DiagnosticServiceReadOutcome] = [:]
        for kind in DiagnosticTroubleCodeKind.allCases {
            if Task.isCancelled {
                context.wasCancelled = true
                break
            }
            if context.transportLost {
                outcomes[kind] = .transportFailure
                continue
            }
            guard let activeChannel = context.channel else {
                outcomes[kind] = .timedOut
                continue
            }
            outcomes[kind] = await readSingleTroubleCodeService(
                kind,
                protocolFamily: protocolFamily,
                using: activeChannel,
                context: &context,
                transport: transport
            )
        }
        return outcomes
    }

    /// 単一の DTC サービスコマンドを実行して応答を解析します。
    ///
    /// 責務: 1 サービスの送受信とタイムアウト時のプロンプト再同期・異常分類を行います。
    private func readSingleTroubleCodeService(
        _ kind: DiagnosticTroubleCodeKind,
        protocolFamily: ELM327ProtocolFamily,
        using channel: SerializedELMCommandChannel,
        context: inout SessionContext,
        transport: any OBDCommandTransport
    ) async -> DiagnosticServiceReadOutcome {
        do {
            let response = try await channel.execute(ELM327DiagnosticCommand.troubleCodes(kind))
            return dtcParser.parse(response, kind: kind, protocolFamily: protocolFamily)
        } catch {
            switch await handleCommandError(error, context: &context, transport: transport) {
            case .timedOut, .cancelled: return .timedOut
            case .transportFailure: return .transportFailure
            case .malformed: return .malformed
            }
        }
    }

    /// 確定（03）または保留（07）DTC 検出時のみ Service 02（フレーム 0）を時間予算内で収集します。
    ///
    /// 責務: `02 02 00` と標準 PID 10 件を全体 8 秒予算・連続 2 回タイムアウト上限付きで取得します。
    private func readFreezeFrameIfNeeded(
        serviceOutcomes: [DiagnosticTroubleCodeKind: DiagnosticServiceReadOutcome],
        context: inout SessionContext,
        transport: any OBDCommandTransport
    ) async -> FreezeFrameRawSnapshot? {
        let hasConfirmedOrPending = !(serviceOutcomes[.confirmed]?.codes.isEmpty ?? true)
            || !(serviceOutcomes[.pending]?.codes.isEmpty ?? true)
        guard hasConfirmedOrPending, !context.wasCancelled else { return nil }
        if context.transportLost {
            return FreezeFrameRawSnapshot(entries: [], hadTransportError: true)
        }
        guard context.channel != nil else {
            return FreezeFrameRawSnapshot(entries: [], timedOutBudgetExceeded: true)
        }

        let startNanoseconds = clock.nowNanoseconds()
        var state = FreezeFrameCollectionState()
        await readFreezeFrameTriggerDTC(state: &state, context: &context, transport: transport)
        await readFreezeFrameStandardPIDs(startNanoseconds: startNanoseconds, state: &state, context: &context, transport: transport)
        guard !context.wasCancelled else { return nil }
        return FreezeFrameRawSnapshot(
            frameNumber: ELM327DiagnosticCommand.defaultFreezeFrameNumber,
            triggerDTCCode: state.triggerDTCCode,
            entries: state.entries,
            timedOutBudgetExceeded: state.timedOutBudgetExceeded,
            hadTransportError: state.hadTransportError
        )
    }

    /// `02 02 00` を送信してフリーズフレームのトリガー故障コードを取得します。
    ///
    /// 責務: トリガー DTC 取得の送受信、連続タイムアウト計数、およびタイムアウト時の再同期を行います。
    private func readFreezeFrameTriggerDTC(
        state: inout FreezeFrameCollectionState,
        context: inout SessionContext,
        transport: any OBDCommandTransport
    ) async {
        guard let activeChannel = context.channel else { return }
        let command = ELM327DiagnosticCommand.freezeFrame(pid: ELM327DiagnosticCommand.freezeFrameTriggerDTCPID)
        do {
            let response = try await activeChannel.execute(command)
            state.triggerDTCCode = freezeFrameParser.parseTriggerDTCCode(response)
            state.consecutiveTimeouts = 0
        } catch {
            switch await handleCommandError(error, context: &context, transport: transport) {
            case .timedOut: state.consecutiveTimeouts += 1
            case .transportFailure: state.hadTransportError = true
            case .cancelled: break
            case .malformed: state.consecutiveTimeouts = 0
            }
        }
    }

    /// 標準フリーズフレーム PID 10 件を予算と連続タイムアウト上限を監視しながら順次取得します。
    ///
    /// 責務: 全体 8 秒予算超過・連続 2 回タイムアウト・通信切断・キャンセルを検知して安全に早期打ち切りします。
    private func readFreezeFrameStandardPIDs(
        startNanoseconds: UInt64,
        state: inout FreezeFrameCollectionState,
        context: inout SessionContext,
        transport: any OBDCommandTransport
    ) async {
        for pid in ELM327DiagnosticCommand.defaultFreezeFramePIDs {
            if Task.isCancelled {
                context.wasCancelled = true
                return
            }
            if context.transportLost {
                state.hadTransportError = true
                return
            }
            guard let activeChannel = context.channel else {
                state.timedOutBudgetExceeded = true
                return
            }
            if shouldAbortFreezeFrameLoop(state: state, startNanoseconds: startNanoseconds) {
                state.timedOutBudgetExceeded = true
                return
            }
            await readSingleFreezeFramePID(pid, using: activeChannel, state: &state, context: &context, transport: transport)
        }
    }

    /// 1 件の標準フリーズフレーム PID を取得して結果配列へ記録します。
    ///
    /// 責務: 1 PID 分の Service 02 送受信と連続タイムアウト計数・再同期を実行します。
    private func readSingleFreezeFramePID(
        _ pid: UInt8,
        using channel: SerializedELMCommandChannel,
        state: inout FreezeFrameCollectionState,
        context: inout SessionContext,
        transport: any OBDCommandTransport
    ) async {
        let command = ELM327DiagnosticCommand.freezeFrame(pid: pid)
        do {
            let response = try await channel.execute(command)
            state.entries.append(freezeFrameParser.parseReading(response, pid: pid))
            state.consecutiveTimeouts = 0
        } catch {
            switch await handleCommandError(error, context: &context, transport: transport) {
            case .timedOut:
                state.entries.append(FreezeFrameRawReading(pid: pid, status: .timedOut))
                state.consecutiveTimeouts += 1
            case .transportFailure:
                state.hadTransportError = true
            case .cancelled:
                break
            case .malformed:
                state.entries.append(FreezeFrameRawReading(pid: pid, status: .malformed))
                state.consecutiveTimeouts = 0
            }
        }
    }

    /// フリーズフレーム収集の継続可否（時間予算と連続タイムアウト上限）を判定します。
    ///
    /// 責務: 連続 2 回タイムアウトまたは 8 秒予算超過時に `true` を返します。
    private func shouldAbortFreezeFrameLoop(
        state: FreezeFrameCollectionState,
        startNanoseconds: UInt64
    ) -> Bool {
        if state.consecutiveTimeouts >= Self.maxConsecutiveFreezeFrameTimeouts {
            return true
        }
        return clock.nowNanoseconds() &- startNanoseconds >= Self.freezeFrameBudgetNanoseconds
    }

    /// コマンド送受信中に発生したエラーを分類し、必要に応じて再同期・状態更新を行います。
    ///
    /// 責務: タイムアウト再同期・物理切断判定・キャンセル境界放棄を 1 か所で統一処理します。
    private func handleCommandError(
        _ error: any Error,
        context: inout SessionContext,
        transport: any OBDCommandTransport
    ) async -> CommandFailureDisposition {
        switch error {
        case VehicleIdentificationError.responseTimedOut:
            await resyncAfterTimeout(context: &context, transport: transport)
            return .timedOut
        case VehicleIdentificationError.connectionFailed:
            context.transportLost = true
            context.channel = nil
            return .transportFailure
        case is CancellationError:
            context.wasCancelled = true
            context.channelAbandoned = true
            context.channel = nil
            return .cancelled
        default:
            await resyncAfterTimeout(context: &context, transport: transport)
            return .malformed
        }
    }

    /// 応答タイムアウト時にトランスポートを閉じず `ATI` 再同期で新しいコマンドチャネルを復元します。
    ///
    /// 責務: タイムアウトによるライブチャネル巻き添え破棄を防ぎつつ、再同期不能時はチャネル放棄フラグを立てます。
    private func resyncAfterTimeout(
        context: inout SessionContext,
        transport: any OBDCommandTransport
    ) async {
        context.channel = nil
        context.headerState.resetForResyncOrAbandon()
        do {
            try await ELM327PromptResynchronizer().resync(transport)
            context.channel = SerializedELMCommandChannel(transport: transport)
        } catch VehicleIdentificationError.connectionFailed {
            context.transportLost = true
        } catch is CancellationError {
            context.wasCancelled = true
            context.channelAbandoned = true
        } catch {
            context.channelAbandoned = true
        }
    }

    /// 診断セッション終了時に `ATH0`・`0x7DF`・`ATCRA` 復帰を試み、最終的なチャネル処遇を確定します。
    ///
    /// 責務: 復帰コマンドが 1 つでも失敗・拒否・タイムアウト・キャンセルされた場合は絶対にチャネルを維持せず放棄または切断します。
    private func finalizeSession(context: inout SessionContext) async -> SessionDisposition {
        if context.transportLost {
            context.headerState.resetForFullAdapterReset()
            return .closeSession
        }
        guard !context.channelAbandoned, let activeChannel = context.channel else {
            context.headerState.resetForResyncOrAbandon()
            return .abandonChannel
        }
        do {
            context.headerState = try await configurator.applyHeadersEnabled(false, currentState: context.headerState, using: activeChannel)
            context.headerState = try await configurator.applyTransmitHeader(0x7DF, currentState: context.headerState, using: activeChannel)
            context.headerState = try await configurator.applyReceiveHeader(nil, currentState: context.headerState, using: activeChannel)
            return .keepActive(activeChannel)
        } catch VehicleIdentificationError.connectionFailed {
            context.headerState.resetForFullAdapterReset()
            return .closeSession
        } catch {
            context.headerState.resetForResyncOrAbandon()
            return .abandonChannel
        }
    }

    /// `ATDPN` の応答文字列と判定済み系統からスナップショット用のプロトコル表記を組み立てます。
    ///
    /// 責務: 判別不能な場合は `nil` とし、判別できた場合のみ系統名とプロトコル番号の表記を返します。
    private static func formatProtocolLabel(
        atdpnResponse: String,
        family: ELM327ProtocolFamily
    ) -> String? {
        guard family != .unknown else { return nil }
        let token = ELM327ResponseLines.normalizedLines(of: atdpnResponse)
            .first { $0 != ELM327Command.protocolDescriptionNumber.rawValue }
        switch family {
        case .can:
            return token.map { "CAN (\($0))" } ?? "CAN"
        case .nonCAN:
            return token.map { "Non-CAN (\($0))" } ?? "Non-CAN"
        case .unknown:
            return nil
        }
    }
}
