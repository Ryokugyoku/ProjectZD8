import Foundation
import ZD8Domain

/// OBDLink EXまたはMX+でPID定義DB由来のService 01および車種専用拡張PID要求を読み取り、途絶時の回復操作を提供します。
///
/// 要求が期限切れになった場合は応答境界を失ったチャネルだけを捨て、トランスポートは開いたまま保持します。
/// 次の通常の要求は従来どおりトランスポートを開き直して初期化し、回復操作のプロンプト再同期と
/// `ATZ` 再初期化は保持したトランスポートを使います。
actor OBDLinkEXPIDTelemetryAdapter: OBDPIDTelemetryPort, LiveTelemetryLinkRecoveryPort, PIDDiscoverySamplingPort {
    /// 車種専用または選択サンプリングPIDの検証済み送信単位です。
    private struct PreparedVehicleSpecificRequest {
        /// 11bit送信CANヘッダーです。
        let header: UInt16
        /// 11bit受信CANヘッダーフィルタです。未指定時は `nil`。
        let responseHeader: UInt16?
        /// 応答解析に使用する要求識別子です。
        let request: OBDPIDRequest
        /// 送信するELMコマンドです。
        let command: any ELM327CommandEncoding
    }

    /// 1件の拡張PID観測ループ継続指示です。
    private enum ObservationStepResult {
        case continueWith(OBDPIDSpecificTransportObservation)
        case stopWith(OBDPIDSpecificTransportObservation)
    }

    /// ELM/STNバイトストリームTransportを生成するFactoryです。
    private let makeTransport: @MainActor @Sendable (OBDConnectionEndpoint) throws -> any OBDCommandTransport
    /// チャネル初期化とヘッダー設定を実行します。
    let configurator = ELM327ChannelConfigurator()
    /// 現在開いているELM/STNバイトストリームTransportです。
    var activeTransport: (any OBDCommandTransport)?
    /// 現在の単一inflightコマンドチャネルです。
    var activeChannel: SerializedELMCommandChannel?
    /// 現在の接続資源が属するOBD終端です。
    var activeEndpoint: OBDConnectionEndpoint?
    /// 現在のチャネルの送受信ヘッダーおよび受信フィルタ状態です。
    var headerState = ELM327ChannelHeaderState()

    /// Transport Factoryを固定して生成します。
    ///
    /// 責務: 主要PID読取を物理Transport生成境界へ結び付けます。
    /// - Parameter makeTransport: 接続終端に対応するTransport生成処理。
    init(makeTransport: @escaping @MainActor @Sendable (OBDConnectionEndpoint) throws -> any OBDCommandTransport) {
        self.makeTransport = makeTransport
    }

    /// 指定PIDを順番に送信し、要求単位の直接観測結果を返します。
    ///
    /// 責務: Service 01要求群を正応答、期限切れ、取消、通信失敗、未分類応答へ変換します。
    /// - Parameters:
    ///   - requests: 固定許可リストと照合するService/PID要求。
    ///   - endpoint: ELM/STNバイトストリーム終端。
    /// - Returns: 実際に送信を開始した要求ごとの入力順観測。
    /// - Throws: 要求送信前の終端、Service、接続、初期化、またはヘッダー設定失敗。
    func readObservations(
        _ requests: [OBDPIDRequest],
        using endpoint: OBDConnectionEndpoint
    ) async throws -> [OBDPIDRequestTransportObservation] {
        guard endpoint.transport.supportsELMByteStream else { throw OBDPIDTelemetryError.unavailable }
        let commands = try requests.map { request -> ELM327CurrentDataCommand in
            guard let command = ELM327CurrentDataCommand(request: request) else {
                throw OBDPIDTelemetryError.unsupportedPID
            }
            return command
        }
        guard !commands.isEmpty else { return [] }
        let channel = try await channel(for: endpoint)
        try await setTransmitHeader(0x7DF, using: channel)
        try await setReceiveHeader(nil, using: channel)
        var observations: [OBDPIDRequestTransportObservation] = []
        for command in commands {
            do {
                let response = try await channel.execute(command)
                do {
                    let payload = try ELM327PIDResponseParser().parse(response, request: command.request)
                    observations.append(.init(request: command.request, outcome: .responded(payload)))
                } catch OBDPIDTelemetryError.commandRejected {
                    observations.append(.init(request: command.request, outcome: .unclassifiedResponse))
                } catch OBDPIDTelemetryError.malformedResponse {
                    observations.append(.init(request: command.request, outcome: .unclassifiedResponse))
                }
            } catch VehicleIdentificationError.responseTimedOut {
                observations.append(.init(request: command.request, outcome: .timedOut))
                abandonChannelKeepingTransport()
                break
            } catch VehicleIdentificationError.connectionFailed {
                observations.append(.init(request: command.request, outcome: .transportFailure))
                await closeActiveSession()
                break
            } catch is CancellationError {
                observations.append(.init(request: command.request, outcome: .cancelled))
                await closeActiveSession()
                break
            } catch {
                await closeActiveSession()
                throw error
            }
        }
        return observations
    }

    /// 指定PIDを同じEXシリアル接続で順番に読み取ります。
    ///
    /// 責務: PID定義DB由来のService 01要求群を1回のEX接続で応答済みバイト辞書へ変換します。
    /// - Parameters:
    ///   - requests: 固定許可リストと照合するService/PID要求。
    ///   - endpoint: EXが公開するUSBシリアル終端。
    /// - Returns: 各要求に対応する未加工データバイト。
    /// - Throws: 非シリアル終端、Service非対応、接続、または初期化に失敗した場合のエラー。
    func read(_ requests: [OBDPIDRequest], using endpoint: OBDConnectionEndpoint) async throws -> [OBDPIDRequest: [UInt8]] {
        guard endpoint.transport.supportsELMByteStream else { throw OBDPIDTelemetryError.unavailable }
        let commands = try requests.map { request -> ELM327CurrentDataCommand in
            guard let command = ELM327CurrentDataCommand(request: request) else {
                throw OBDPIDTelemetryError.unsupportedPID
            }
            return command
        }
        guard !commands.isEmpty else { return [:] }
        do {
            let activeChannel = try await channel(for: endpoint)
            try await setTransmitHeader(0x7DF, using: activeChannel)
            try await setReceiveHeader(nil, using: activeChannel)
            return try await read(commands, using: activeChannel)
        } catch VehicleIdentificationError.responseTimedOut {
            await closeActiveSession()
            throw OBDPIDTelemetryError.noVehicleResponse
        } catch VehicleIdentificationError.connectionFailed {
            await closeActiveSession()
            throw OBDPIDTelemetryError.connectionLost
        } catch {
            await closeActiveSession()
            throw error
        }
    }

    /// 型式確認済み専用PID定義を順番に送信し、要求単位の構造化観測結果を返します。
    ///
    /// 責務: 車種専用・拡張PID定義群を正応答、NRC、NO DATA、拒否、タイムアウト等の詳細観測へ変換します。
    /// - Parameters:
    ///   - definitions: 11bit送信ヘッダーと型式を持つ専用PID定義。
    ///   - endpoint: ELM/STNバイトストリーム終端。
    /// - Returns: 実際に送信開始した要求ごとの入力順観測。
    /// - Throws: 要求送信前の終端、定義、接続、または初期化失敗。
    func readVehicleSpecificObservations(
        _ definitions: [OBDPIDDefinition],
        using endpoint: OBDConnectionEndpoint
    ) async throws -> [OBDPIDSpecificTransportObservation] {
        guard endpoint.transport.supportsELMByteStream else { throw OBDPIDTelemetryError.unavailable }
        let prepared = try prepareVehicleSpecificRequests(definitions)
        guard !prepared.isEmpty else { return [] }
        let channel = try await channel(for: endpoint)
        var observations: [OBDPIDSpecificTransportObservation] = []
        for item in prepared {
            switch try await executeVehicleSpecificObservation(item, using: channel) {
            case .continueWith(let observation):
                observations.append(observation)
            case .stopWith(let observation):
                observations.append(observation)
                return observations
            }
        }
        return observations
    }

    /// 型式確認済み定義を指定ECUへ1件ずつ送信します。
    ///
    /// 責務: 車種専用PID定義群をヘッダー切替済みの応答辞書へ変換します。
    /// - Parameters:
    ///   - definitions: 11bitヘッダーと型式を持つ専用PID定義。
    ///   - endpoint: EXが公開するUSBシリアル終端。
    /// - Returns: 正応答を確認できたService/PID/ヘッダーごとのデータバイト。
    /// - Throws: 定義、ヘッダー、接続、または応答処理に失敗した場合のエラー。
    func readVehicleSpecific(
        _ definitions: [OBDPIDDefinition],
        using endpoint: OBDConnectionEndpoint
    ) async throws -> [OBDPIDRequest: [UInt8]] {
        guard endpoint.transport.supportsELMByteStream else { throw OBDPIDTelemetryError.unavailable }
        let prepared = try prepareVehicleSpecificRequests(definitions)
        guard !prepared.isEmpty else { return [:] }
        do {
            let channel = try await channel(for: endpoint)
            var result: [OBDPIDRequest: [UInt8]] = [:]
            for item in prepared {
                try await setTransmitHeader(item.header, using: channel)
                try await setReceiveHeader(item.responseHeader, using: channel)
                let response = try await channel.execute(item.command)
                let outcome = ELM327PIDResponseParser().parseDetailed(
                    response,
                    request: item.request,
                    expectedResponseHeader: item.responseHeader
                )
                if case .responded(let payload) = outcome {
                    result[item.request] = payload
                }
            }
            return result
        } catch VehicleIdentificationError.responseTimedOut {
            await closeActiveSession()
            throw OBDPIDTelemetryError.noVehicleResponse
        } catch VehicleIdentificationError.connectionFailed {
            await closeActiveSession()
            throw OBDPIDTelemetryError.connectionLost
        } catch {
            await closeActiveSession()
            throw error
        }
    }

    /// 検証済み選択サンプリング計画を1周回分実行し、各対象の構造化観測結果を返します。
    ///
    /// 責務: `0x01`（`0x7DF` 標準経路）と `0x21`/`0x22`（11bitヘッダー指定経路）を分岐実行し、観測列を返します。
    func sample(_ plan: PIDDiscoverySamplingPlan, using endpoint: OBDConnectionEndpoint) async throws -> [PIDDiscoverySamplingObservation] {
        guard endpoint.transport.supportsELMByteStream else { throw OBDPIDTelemetryError.unavailable }
        let prepared = try prepareSamplingSteps(plan.targets)
        guard !prepared.isEmpty else { return [] }
        let channel = try await channel(for: endpoint)
        var observations: [PIDDiscoverySamplingObservation] = []
        for entry in prepared {
            switch try await executeVehicleSpecificObservation(entry.step, using: channel) {
            case .continueWith(let obs): observations.append(.init(target: entry.target, outcome: obs.outcome))
            case .stopWith(let obs):
                observations.append(.init(target: entry.target, outcome: obs.outcome))
                return observations
            }
        }
        return observations
    }

    /// 選択サンプリング対象を `0x01`（`0x7DF`）または `0x21`/`0x22`（車種専用ヘッダー）の送信ステップへ変換します。
    ///
    /// 責務: Service種別・PIDバイト幅・11bitヘッダーを送信前に検証し、ELMコマンドと送受信ヘッダーへ割り当てます。
    private func prepareSamplingSteps(
        _ targets: [PIDDiscoverySamplingTarget]
    ) throws -> [(target: PIDDiscoverySamplingTarget, step: PreparedVehicleSpecificRequest)] {
        try targets.map { target in
            if target.service == 0x01 {
                guard target.header == nil, target.responseHeader == nil,
                      let command = ELM327CurrentDataCommand(request: target.request) else {
                    throw OBDPIDTelemetryError.unsupportedPID
                }
                return (target, PreparedVehicleSpecificRequest(header: 0x7DF, responseHeader: nil, request: command.request, command: command))
            }
            guard let header = target.header else { throw OBDPIDTelemetryError.unsupportedPID }
            let synthetic = OBDPIDDefinition(
                service: target.service, pid: target.pid, header: header, responseHeader: target.responseHeader, vehicleModelCode: "DISCOVERY",
                nameKey: "obd.pid.custom.local", requiredByteCount: nil, formula: nil, unit: "", minimumValue: nil, maximumValue: nil,
                sourceURI: "projectzd8://custom-local", revision: 1
            )
            guard let command = ELM327VehicleSpecificPIDCommand(definition: synthetic) else { throw OBDPIDTelemetryError.unsupportedPID }
            return (target, PreparedVehicleSpecificRequest(header: header, responseHeader: target.responseHeader, request: command.request, command: command))
        }
    }

    /// 専用PID定義列を検証済み送信単位へ変換します。
    ///
    /// 責務: 全定義の送信ヘッダー、応答ヘッダー、読取専用Service範囲を送信前に検証します。
    private func prepareVehicleSpecificRequests(
        _ definitions: [OBDPIDDefinition]
    ) throws -> [PreparedVehicleSpecificRequest] {
        try definitions.map { definition in
            guard let header = definition.header,
                  let command = ELM327VehicleSpecificPIDCommand(definition: definition) else {
                throw OBDPIDTelemetryError.unsupportedPID
            }
            return PreparedVehicleSpecificRequest(header: header, responseHeader: definition.responseHeader, request: command.request, command: command)
        }
    }

    /// 1件の拡張PIDまたは選択サンプリング要求をヘッダー・フィルタ切替付きで実行し、構造化観測を返します。
    ///
    /// 責務: 1要求の送受信とタイムアウト時のチャネル放棄（トランスポート維持）を実行します。
    private func executeVehicleSpecificObservation(
        _ item: PreparedVehicleSpecificRequest,
        using channel: SerializedELMCommandChannel
    ) async throws -> ObservationStepResult {
        let request = item.request
        do {
            try await setTransmitHeader(item.header, using: channel)
            try await setReceiveHeader(item.responseHeader, using: channel)
            let response = try await channel.execute(item.command)
            let parsed = ELM327PIDResponseParser().parseDetailed(
                response,
                request: request,
                expectedResponseHeader: item.responseHeader
            )
            return .continueWith(.init(request: request, outcome: parsed.specificTransportOutcome))
        } catch OBDPIDTelemetryError.commandRejected {
            if activeChannel == nil {
                return .stopWith(.init(request: request, outcome: .rejected))
            }
            return .continueWith(.init(request: request, outcome: .rejected))
        } catch VehicleIdentificationError.responseTimedOut {
            abandonChannelKeepingTransport()
            return .stopWith(.init(request: request, outcome: .timedOut))
        } catch VehicleIdentificationError.connectionFailed {
            await closeActiveSession()
            return .stopWith(.init(request: request, outcome: .transportFailure))
        } catch is CancellationError {
            await closeActiveSession()
            return .stopWith(.init(request: request, outcome: .cancelled))
        } catch {
            await closeActiveSession()
            throw error
        }
    }

    /// 必要な場合だけELM送信ヘッダーを切り替えます。
    ///
    /// 責務: 現在値と異なる11bit CAN IDをELMへ設定し、ヘッダー状態を更新します。
    /// - Parameters:
    ///   - header: 設定する11bit CAN ID。
    ///   - channel: 初期化済みELMチャネル。
    /// - Throws: ヘッダー範囲不正、ELM拒否、または通信失敗時のエラー。
    private func setTransmitHeader(_ header: UInt16, using channel: SerializedELMCommandChannel) async throws {
        headerState = try await configurator.applyTransmitHeader(header, currentState: headerState, using: channel)
    }

    /// 必要な場合だけELM受信CAN IDフィルタを設定または解除します。
    ///
    /// 責務: `ATCRA` 送信前の追跡記録と設定・解除（クローン拒否時はフォールバック）を行います。
    /// - Parameters:
    ///   - targetHeader: 設定する11bit応答CAN ID。解除する場合は `nil`。
    ///   - channel: 初期化済みELMチャネル。
    /// - Throws: ヘッダー範囲不正またはチャネル通信エラー。
    private func setReceiveHeader(_ targetHeader: UInt16?, using channel: SerializedELMCommandChannel) async throws {
        if targetHeader != nil && !headerState.isReceiveFilterUnsupported {
            headerState.markReceiveFilterAttempted()
        }
        do {
            headerState = try await configurator.applyReceiveHeader(
                targetHeader,
                currentState: headerState,
                using: channel
            )
        } catch OBDPIDTelemetryError.commandRejected {
            await closeActiveSession()
            throw OBDPIDTelemetryError.commandRejected
        }
    }

    /// 指定終端の再利用可能なコマンドチャネルを返します。
    ///
    /// 責務: 1件のOBD終端を初期化済みの継続シリアルセッションへ変換します。
    /// - Parameter endpoint: PID取得に使用するシリアル終端。
    /// - Returns: 同一終端で再利用する単一inflightコマンドチャネル。
    /// - Throws: Transport生成、接続、またはELM初期化に失敗した場合のエラー。
    func channel(for endpoint: OBDConnectionEndpoint) async throws -> SerializedELMCommandChannel {
        if activeEndpoint == endpoint, let activeChannel { return activeChannel }
        await closeActiveSession()
        let transport = try await makeTransport(endpoint)
        try await transport.open()
        let channel = SerializedELMCommandChannel(transport: transport)
        do {
            headerState = try await configurator.initialize(channel)
        } catch {
            await transport.close()
            throw error
        }
        activeTransport = transport
        activeChannel = channel
        activeEndpoint = endpoint
        return channel
    }

    /// リンクを保ったまま、次のプロンプトまで読み捨てて応答の境界を合わせ直します。
    ///
    /// 責務: 保持中のトランスポートで `ATI` の応答まで読み、必要に応じて `ATH0` を防御的に再適用して応答境界を再同期します。
    /// - Parameter endpoint: 取得に使っているOBD終端。
    /// - Throws: 保持中のトランスポートが無い場合は `.linkUnavailable`、期限切れは `.timedOut`、取消は `CancellationError`。
    func promptResync(using endpoint: OBDConnectionEndpoint) async throws {
        guard activeEndpoint == endpoint, let transport = activeTransport else {
            throw LiveTelemetryLinkRecoveryError.linkUnavailable
        }
        activeChannel = nil
        headerState.resetForResyncOrAbandon()
        let resyncedChannel = SerializedELMCommandChannel(transport: transport)
        do {
            try await ELM327PromptResynchronizer().resync(transport)
            try await ensureHeadersDisabledAfterResyncIfNeeded(using: resyncedChannel)
        } catch {
            if error as? VehicleIdentificationError == .connectionFailed { await closeActiveSession() }
            throw recoveryError(from: error)
        }
        activeChannel = resyncedChannel
    }

    /// リンクを保ったまま、`ATZ` からアダプターを初期化し直します。
    ///
    /// 責務: 保持中のトランスポートの新しいチャネルで初期化手順を実行し、送受信ヘッダー状態を完全初期化します。
    /// 初期化に失敗した場合は壊れたトランスポートを残さないようセッションを閉じてからエラーを返します。
    /// 保持中のトランスポートが無い場合はトランスポートを開いて初期化します。
    /// - Parameter endpoint: 取得に使っているOBD終端。
    /// - Throws: 初期化できない場合の `LiveTelemetryLinkRecoveryError`、取消は `CancellationError`。
    func reinitializeFromReset(using endpoint: OBDConnectionEndpoint) async throws {
        guard activeEndpoint == endpoint, let transport = activeTransport else {
            try await reconnectLink(using: endpoint)
            return
        }
        let channel = SerializedELMCommandChannel(transport: transport)
        activeChannel = nil
        headerState.resetForFullAdapterReset()
        do {
            headerState = try await configurator.initialize(channel)
        } catch {
            await closeActiveSession()
            throw recoveryError(from: error)
        }
        activeChannel = channel
    }

    /// リンクを切断して接続し直し、アダプターを初期化します。
    ///
    /// 責務: 保持中のトランスポートを閉じてから、接続開始と同じ手順で開き直して初期化します。
    /// - Parameter endpoint: 取得に使っているOBD終端。
    /// - Throws: 接続または初期化できない場合の `LiveTelemetryLinkRecoveryError`、取消は `CancellationError`。
    func reconnectLink(using endpoint: OBDConnectionEndpoint) async throws {
        guard endpoint.transport.supportsELMByteStream else { throw LiveTelemetryLinkRecoveryError.linkUnavailable }
        await closeActiveSession()
        do {
            _ = try await channel(for: endpoint)
        } catch {
            throw recoveryError(from: error)
        }
    }

    /// 回復操作中のエラーを回復操作の失敗理由へ変換します。
    ///
    /// 責務: 取消はそのまま返し、期限切れ・拒否・それ以外の通信失敗を区別します。
    /// - Parameter error: 回復操作中に送出されたエラー。
    /// - Returns: 送出し直すエラー。
    private func recoveryError(from error: Error) -> Error {
        switch error {
        case is CancellationError: error
        case let error as LiveTelemetryLinkRecoveryError: error
        case VehicleIdentificationError.responseTimedOut: LiveTelemetryLinkRecoveryError.timedOut
        case OBDPIDTelemetryError.commandRejected: LiveTelemetryLinkRecoveryError.rejected
        default: LiveTelemetryLinkRecoveryError.linkUnavailable
        }
    }

    /// 開かれたチャネルでPIDを読み取ります。
    ///
    /// 責務: 1件の初期化済みELMチャネルへPID要求を順番に適用します。
    /// - Parameters:
    ///   - commands: 実行する固定許可済みPIDコマンド。
    ///   - channel: 単一inflightを保つELMチャネル。
    /// - Returns: Service/PIDごとの未加工データバイト。
    /// - Throws: 初期化、読取、または応答解析に失敗した場合のエラー。
    private func read(
        _ commands: [ELM327CurrentDataCommand],
        using channel: SerializedELMCommandChannel
    ) async throws -> [OBDPIDRequest: [UInt8]] {
        var result: [OBDPIDRequest: [UInt8]] = [:]
        for command in commands {
            let response = try await channel.execute(command)
            do {
                result[command.request] = try ELM327PIDResponseParser().parse(
                    response,
                    request: command.request
                )
            } catch OBDPIDTelemetryError.commandRejected {
                continue
            } catch OBDPIDTelemetryError.malformedResponse {
                continue
            }
        }
        return result
    }

    /// 現在の継続取得セッションを終了します。
    ///
    /// 責務: 保持中のシリアルTransportを1回だけ閉じて接続状態を消去します。
    func endSession() async {
        await closeActiveSession()
    }

    /// 応答境界を失ったチャネルだけを捨て、トランスポートは開いたまま保持します。
    ///
    /// 責務: 送受信ヘッダー状態をリセットし、次の通常要求や回復処理でヘッダー・フィルタを再同期できるようにします。
    func abandonChannelKeepingTransport() {
        activeChannel = nil
        headerState.resetForResyncOrAbandon()
    }

    /// 保持中のTransportを閉じて再利用状態を解除します。
    ///
    /// 責務: 現在のPID接続資源を閉じた空状態へ遷移させます。
    func closeActiveSession() async {
        await activeTransport?.close()
        activeTransport = nil
        activeChannel = nil
        activeEndpoint = nil
        headerState.resetForFullAdapterReset()
    }
}
