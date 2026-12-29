import Foundation

/// ELM/STN チャネルの初期化および送受信CANヘッダー設定コマンドを実行します。
nonisolated struct ELM327ChannelConfigurator: Sendable {
    /// 設定コマンドの拒否を示す応答キーワードです。
    private static let rejectionKeywords = [
        "?",
        "ERROR",
        "UNABLE",
        "OUT OF MEMORY",
        "NO DATA",
        "STOPPED",
        "BUFFER FULL"
    ]

    /// 状態を持たないチャネル設定実行器を生成します。
    ///
    /// 責務: ELM設定コマンド実行とクローン `ATCRA` 拒否フォールバック処理を構築します。
    init() {}

    /// `ATZ` から始まるELM327初期化手順を実行し、確定したチャネルヘッダー状態を返します。
    ///
    /// 責務: 接続開始と回復の両方で使う初期化コマンド列を1か所で実行し、成功後のみ `isHeadersEnabled = false` を確定して返します。
    /// - Parameter channel: 初期化するELMチャネル。
    /// - Returns: `ATH0` 適用済みが確定した初期チャネルヘッダー状態。
    /// - Throws: 送受信失敗、または初期化コマンドを拒否された場合は `OBDPIDTelemetryError.commandRejected`。
    @discardableResult
    func initialize(_ channel: SerializedELMCommandChannel) async throws -> ELM327ChannelHeaderState {
        let commands: [ELM327Command] = [.reset, .echoOff, .linefeedsOff, .spacesOn, .headersOff, .automaticProtocol]
        for command in commands {
            let response = try await channel.execute(command)
            guard isAccepted(response) else { throw OBDPIDTelemetryError.commandRejected }
        }
        var nextState = ELM327ChannelHeaderState()
        nextState.isHeadersEnabled = false
        return nextState
    }

    /// 必要な場合だけELM応答ヘッダー表示（`ATH1` / `ATH0`）を切り替えます。
    ///
    /// 責務: 現在状態が確定済みで目標値と一致する場合を除き `ATH1` または `ATH0` を送信し、更新後のヘッダー状態を返します。
    /// - Parameters:
    ///   - enabled: ヘッダー表示を有効にする場合は `true`（`ATH1`）、無効にする場合は `false`（`ATH0`）。
    ///   - currentState: 現在のチャネルヘッダー状態。
    ///   - channel: 初期化済みELMチャネル。
    /// - Returns: 更新後のチャネルヘッダー状態。
    /// - Throws: ELM拒否（`OBDPIDTelemetryError.commandRejected`）または通信失敗時のエラー。
    func applyHeadersEnabled(
        _ enabled: Bool,
        currentState: ELM327ChannelHeaderState,
        using channel: SerializedELMCommandChannel
    ) async throws -> ELM327ChannelHeaderState {
        if enabled, currentState.isHeadersEnabled == true {
            return currentState
        }
        if !enabled, currentState.isHeadersEnabled == false, !currentState.requiresHeadersOffOnResync {
            return currentState
        }
        let command: ELM327Command = enabled ? .headersOn : .headersOff
        let response = try await channel.execute(command)
        guard isAccepted(response) else { throw OBDPIDTelemetryError.commandRejected }
        var nextState = currentState
        nextState.isHeadersEnabled = enabled
        if enabled {
            nextState.markHeadersOnAttempted()
        } else {
            nextState.clearHeadersOnResyncRequirement()
        }
        return nextState
    }

    /// 必要な場合だけELM送信ヘッダーを切り替えます。
    ///
    /// 責務: 現在値と異なる11bit CAN IDへ `ATSH` を送信し、更新後のヘッダー状態を返します。
    /// - Parameters:
    ///   - header: 設定する11bit CAN ID。
    ///   - currentState: 現在のチャネルヘッダー状態。
    ///   - channel: 初期化済みELMチャネル。
    /// - Returns: 更新後のチャネルヘッダー状態。
    /// - Throws: ヘッダー範囲不正、ELM拒否、または通信失敗時のエラー。
    func applyTransmitHeader(
        _ header: UInt16,
        currentState: ELM327ChannelHeaderState,
        using channel: SerializedELMCommandChannel
    ) async throws -> ELM327ChannelHeaderState {
        if currentState.activeTransmitHeader == header { return currentState }
        guard let command = ELM327TransmitHeaderCommand(header: header) else {
            throw OBDPIDTelemetryError.unsupportedPID
        }
        let response = try await channel.execute(command)
        guard isAccepted(response) else { throw OBDPIDTelemetryError.commandRejected }
        var nextState = currentState
        nextState.activeTransmitHeader = header
        return nextState
    }

    /// 必要な場合だけELM受信CAN IDフィルタを設定または解除します。
    ///
    /// 責務: `ATCRA` 設定・解除を実行し、クローンELM等で拒否された場合は非対応フラグを立ててエラーなしで継続します。
    /// - Parameters:
    ///   - targetHeader: 設定する11bit受信CAN ID。標準受信へ戻す場合は `nil`。
    ///   - currentState: 現在のチャネルヘッダー状態。
    ///   - channel: 初期化済みELMチャネル。
    /// - Returns: 更新後のチャネルヘッダー状態。
    /// - Throws: ヘッダー範囲不正、またはチャネル通信エラー（`ATCRA` 文字列拒否はエラーにしません）。
    func applyReceiveHeader(
        _ targetHeader: UInt16?,
        currentState: ELM327ChannelHeaderState,
        using channel: SerializedELMCommandChannel
    ) async throws -> ELM327ChannelHeaderState {
        if currentState.isReceiveFilterUnsupported, currentState.receiveFilterState == .cleared {
            return currentState
        }
        guard let targetHeader else {
            return try await clearReceiveHeaderIfNeeded(currentState: currentState, using: channel)
        }
        guard targetHeader <= 0x7FF,
              let command = ELM327CANReceiveAddressCommand(identifier: UInt32(targetHeader)) else {
            throw OBDPIDTelemetryError.unsupportedPID
        }
        if currentState.receiveFilterState == .filtered(targetHeader) { return currentState }
        var nextState = currentState
        nextState.markReceiveFilterAttempted()
        let response = try await channel.execute(command)
        if isAccepted(response) {
            nextState.activeReceiveHeader = targetHeader
            nextState.receiveFilterState = .filtered(targetHeader)
            return nextState
        }
        if currentState.receiveFilterState != .cleared {
            let clearResponse = try await channel.execute(ELM327Command.clearReceiveAddress)
            guard isAccepted(clearResponse) else {
                throw OBDPIDTelemetryError.commandRejected
            }
        }
        nextState.activeReceiveHeader = nil
        nextState.receiveFilterState = .cleared
        nextState.isReceiveFilterUnsupported = true
        return nextState
    }

    /// 受信フィルタが未解除または未確定の場合だけ `ATCRA` を送信して解除します。
    ///
    /// 責務: 残留受信フィルタによる標準PID応答欠落を防ぎ、解除拒否時は `.cleared` へ偽装せずエラーを送出して再初期化を促します。
    /// - Parameters:
    ///   - currentState: 現在のチャネルヘッダー状態。
    ///   - channel: 初期化済みELMチャネル。
    /// - Returns: 更新後のチャネルヘッダー状態。
    /// - Throws: `ATCRA` 解除が拒否された場合は `OBDPIDTelemetryError.commandRejected`。
    private func clearReceiveHeaderIfNeeded(
        currentState: ELM327ChannelHeaderState,
        using channel: SerializedELMCommandChannel
    ) async throws -> ELM327ChannelHeaderState {
        if currentState.receiveFilterState == .cleared { return currentState }
        let response = try await channel.execute(ELM327Command.clearReceiveAddress)
        guard isAccepted(response) else {
            throw OBDPIDTelemetryError.commandRejected
        }
        var nextState = currentState
        nextState.activeReceiveHeader = nil
        nextState.receiveFilterState = .cleared
        return nextState
    }

    /// ELM設定応答が既知の拒否文字列を含まないか判定します。
    ///
    /// 責務: 1件のELM設定応答を受理可否へ変換します。
    /// - Parameter response: プロンプトを除いたELM設定応答。
    /// - Returns: 空でなく既知の拒否文字列を含まない場合は `true`。
    func isAccepted(_ response: String) -> Bool {
        let normalized = response.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return !normalized.isEmpty && !Self.rejectionKeywords.contains(where: normalized.contains)
    }
}
