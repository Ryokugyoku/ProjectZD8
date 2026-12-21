import Foundation
import ZD8Domain

/// OBDLink EXまたはMX+でPID定義DB由来のService 01要求を読み取り、途絶時の回復操作を提供します。
///
/// 要求が期限切れになった場合は応答境界を失ったチャネルだけを捨て、トランスポートは開いたまま保持します。
/// 次の通常の要求は従来どおりトランスポートを開き直して初期化し、回復操作のプロンプト再同期と
/// `ATZ` 再初期化は保持したトランスポートを使います。
actor OBDLinkEXPIDTelemetryAdapter: OBDPIDTelemetryPort, LiveTelemetryLinkRecoveryPort {
    /// ELM/STNバイトストリームTransportを生成するFactoryです。
    private let makeTransport: @MainActor @Sendable (OBDConnectionEndpoint) throws -> any OBDCommandTransport
    /// 現在開いているELM/STNバイトストリームTransportです。
    private var activeTransport: (any OBDCommandTransport)?
    /// 現在の単一inflightコマンドチャネルです。
    private var activeChannel: SerializedELMCommandChannel?
    /// 現在の接続資源が属するOBD終端です。
    private var activeEndpoint: OBDConnectionEndpoint?
    /// 現在ELMへ設定している11bit送信ヘッダーです。
    private var activeTransmitHeader: UInt16?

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

    /// 型式確認済み定義を指定ECUへ1件ずつ送信します。
    ///
    /// 責務: 車種専用PID定義群をヘッダー切替済みの応答辞書へ変換します。
    /// - Parameters:
    ///   - definitions: 11bitヘッダーと型式を持つ専用PID定義。
    ///   - endpoint: EXが公開するUSBシリアル終端。
    /// - Returns: 正応答を確認できたService/PIDごとのデータバイト。
    /// - Throws: 定義、ヘッダー、接続、または応答処理に失敗した場合のエラー。
    func readVehicleSpecific(
        _ definitions: [OBDPIDDefinition],
        using endpoint: OBDConnectionEndpoint
    ) async throws -> [OBDPIDRequest: [UInt8]] {
        guard endpoint.transport.supportsELMByteStream else { throw OBDPIDTelemetryError.unavailable }
        let prepared = try definitions.map { definition -> (UInt16, ELM327VehicleSpecificPIDCommand) in
            guard let header = definition.header,
                  let command = ELM327VehicleSpecificPIDCommand(definition: definition) else {
                throw OBDPIDTelemetryError.unsupportedPID
            }
            return (header, command)
        }
        guard !prepared.isEmpty else { return [:] }
        do {
            let channel = try await channel(for: endpoint)
            var result: [OBDPIDRequest: [UInt8]] = [:]
            for (header, command) in prepared {
                try await setTransmitHeader(header, using: channel)
                let response = try await channel.execute(command)
                if let payload = try? ELM327PIDResponseParser().parse(response, request: command.request) {
                    result[command.request] = payload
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

    /// 必要な場合だけELM送信ヘッダーを切り替えます。
    ///
    /// 責務: 現在値と異なる1件の11bit CAN IDをELMへ設定します。
    /// - Parameters:
    ///   - header: 設定する11bit CAN ID。
    ///   - channel: 初期化済みELMチャネル。
    /// - Throws: ヘッダー範囲不正またはELM拒否時のエラー。
    private func setTransmitHeader(_ header: UInt16, using channel: SerializedELMCommandChannel) async throws {
        guard activeTransmitHeader != header,
              let command = ELM327TransmitHeaderCommand(header: header) else {
            if activeTransmitHeader == header { return }
            throw OBDPIDTelemetryError.unsupportedPID
        }
        let response = try await channel.execute(command)
        guard isAccepted(response) else { throw OBDPIDTelemetryError.commandRejected }
        activeTransmitHeader = header
    }

    /// ELM設定応答が既知の拒否文字列を含まないか判定します。
    ///
    /// 責務: 1件のELM設定応答を受理可否へ変換します。
    /// - Parameter response: プロンプトを除いたELM設定応答。
    /// - Returns: 空でなく既知の拒否文字列を含まない場合は `true`。
    private func isAccepted(_ response: String) -> Bool {
        let normalized = response.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let rejected = ["?", "ERROR", "UNABLE", "OUT OF MEMORY", "NO DATA", "STOPPED", "BUFFER FULL"]
        return !normalized.isEmpty && !rejected.contains(where: normalized.contains)
    }

    /// 指定終端の再利用可能なコマンドチャネルを返します。
    ///
    /// 責務: 1件のOBD終端を初期化済みの継続シリアルセッションへ変換します。
    /// - Parameter endpoint: PID取得に使用するシリアル終端。
    /// - Returns: 同一終端で再利用する単一inflightコマンドチャネル。
    /// - Throws: Transport生成、接続、またはELM初期化に失敗した場合のエラー。
    private func channel(for endpoint: OBDConnectionEndpoint) async throws -> SerializedELMCommandChannel {
        if activeEndpoint == endpoint, let activeChannel { return activeChannel }
        await closeActiveSession()
        let transport = try await makeTransport(endpoint)
        try await transport.open()
        let channel = SerializedELMCommandChannel(transport: transport)
        do {
            try await initialize(channel)
        } catch {
            await transport.close()
            throw error
        }
        activeTransport = transport
        activeChannel = channel
        activeEndpoint = endpoint
        return channel
    }

    /// `ATZ` から始まるELM327初期化手順を実行します。
    ///
    /// 責務: 接続開始と回復の両方で使う初期化コマンド列を1か所で実行します。
    /// - Parameter channel: 初期化するELMチャネル。
    /// - Throws: 送受信失敗、または初期化コマンドを拒否された場合は `OBDPIDTelemetryError.commandRejected`。
    private func initialize(_ channel: SerializedELMCommandChannel) async throws {
        for command in [ELM327Command.reset, .echoOff, .linefeedsOff, .spacesOn, .headersOff, .automaticProtocol] {
            let response = try await channel.execute(command)
            guard isAccepted(response) else { throw OBDPIDTelemetryError.commandRejected }
        }
    }

    /// リンクを保ったまま、次のプロンプトまで読み捨てて応答の境界を合わせ直します。
    ///
    /// 責務: 保持中のトランスポートで `ATI` の応答まで読み、新しい応答境界のチャネルへ置き換えます。
    /// - Parameter endpoint: 取得に使っているOBD終端。
    /// - Throws: 保持中のトランスポートが無い場合は `.linkUnavailable`、期限切れは `.timedOut`、取消は `CancellationError`。
    func promptResync(using endpoint: OBDConnectionEndpoint) async throws {
        guard activeEndpoint == endpoint, let transport = activeTransport else {
            throw LiveTelemetryLinkRecoveryError.linkUnavailable
        }
        activeChannel = nil
        do {
            try await ELM327PromptResynchronizer().resync(transport)
        } catch {
            throw recoveryError(from: error)
        }
        activeChannel = SerializedELMCommandChannel(transport: transport)
    }

    /// リンクを保ったまま、`ATZ` からアダプターを初期化し直します。
    ///
    /// 責務: 保持中のトランスポートの新しいチャネルで初期化手順を実行し、送信ヘッダーを未設定へ戻します。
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
        activeTransmitHeader = nil
        do {
            try await initialize(channel)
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
    /// 責務: 次の通常の要求では開き直させ、回復操作では保持したトランスポートを使えるようにします。
    private func abandonChannelKeepingTransport() {
        activeChannel = nil
    }

    /// 保持中のTransportを閉じて再利用状態を解除します。
    ///
    /// 責務: 現在のPID接続資源を閉じた空状態へ遷移させます。
    private func closeActiveSession() async {
        await activeTransport?.close()
        activeTransport = nil
        activeChannel = nil
        activeEndpoint = nil
        activeTransmitHeader = nil
    }
}
