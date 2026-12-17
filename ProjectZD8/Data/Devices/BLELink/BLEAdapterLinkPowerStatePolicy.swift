#if os(iOS) || os(macOS)
/// Bluetooth中央役の電源状態と現在のリンク段階から、接続手順の開始・電源回復待機・再開を判定します。
nonisolated struct BLEAdapterLinkPowerStatePolicy: Sendable {
    /// 現在のリンク段階から抽出した電源制御用の要約状態です。
    enum LinkPhase: Equatable, Sendable {
        /// 未開始です。
        case inactive
        /// 電源投入を待っています。
        case waitingForPower
        /// 再試行上限超過により停止しています（電源喪失→回復で再開可能）。
        case recoverableTerminal
        /// 恒久エラーにより停止しています（電源変化でも再開しません）。
        case permanentTerminal
        /// 探索・接続・送受信のアクティブ段階です。
        case active
    }

    /// 電源状態変化に対して `BLEAdapterLink` が取るべき行動です。
    enum Action: Equatable, Sendable {
        /// 状態を変えません。
        case ignore
        /// `poweredOn` に応じて接続手順を始めます。
        case beginConnection
        /// 利用不可電源のため進行中手順を破棄し、電源回復待ちへ移ります。
        case interruptForUnavailablePower(AdapterLinkState)
        /// 回復可能終端中に電源喪失を検知したため、再試行回数をリセットして電源回復待ちへ移ります。
        case enterPowerRecoveryWait(AdapterLinkState)
    }

    /// 現在の状態と新しい電源状態から次の行動を決めます。
    ///
    /// 責務: `retryLimitExceeded` 中の電源喪失だけを回復待ちへ移し、恒久終端と既知電源下の重複通知は無視します。
    /// - Parameters:
    ///   - hasTargetIdentifier: 対象UUIDが設定済みかどうか。
    ///   - isInactive: リンクが未開始段階かどうか。
    ///   - isWaitingForPower: リンクが電源投入待ち段階かどうか。
    ///   - isTerminal: リンクが終端段階かどうか。
    ///   - currentState: 現在の公開リンク状態。
    ///   - powerState: 通知されたBluetooth電源状態。
    /// - Returns: `BLEAdapterLink` が実行すべき行動。
    func action(
        hasTargetIdentifier: Bool,
        isInactive: Bool,
        isWaitingForPower: Bool,
        isTerminal: Bool,
        currentState: AdapterLinkState,
        powerState: BLECentralPowerState
    ) -> Action {
        let linkPhase: LinkPhase = if isInactive {
            .inactive
        } else if isTerminal {
            currentState == .disconnected(.retryLimitExceeded) ? .recoverableTerminal : .permanentTerminal
        } else if isWaitingForPower {
            .waitingForPower
        } else {
            .active
        }
        return action(hasTargetIdentifier: hasTargetIdentifier, linkPhase: linkPhase, powerState: powerState)
    }

    /// 現在の要約段階と新しい電源状態から次の行動を決めます。
    ///
    /// 責務: `retryLimitExceeded` 中の電源喪失だけを回復待ちへ移し、恒久終端と既知電源下の重複通知は無視します。
    /// - Parameters:
    ///   - hasTargetIdentifier: 対象UUIDが設定済みかどうか。
    ///   - linkPhase: 現在のリンク段階。
    ///   - powerState: 通知されたBluetooth電源状態。
    /// - Returns: `BLEAdapterLink` が実行すべき行動。
    func action(
        hasTargetIdentifier: Bool,
        linkPhase: LinkPhase,
        powerState: BLECentralPowerState
    ) -> Action {
        guard hasTargetIdentifier else { return .ignore }
        switch linkPhase {
        case .inactive, .permanentTerminal:
            return .ignore
        case .recoverableTerminal:
            guard let unavailable = Self.unavailableState(for: powerState, includeTransient: false) else {
                return .ignore
            }
            return .enterPowerRecoveryWait(unavailable)
        case .waitingForPower, .active:
            if powerState == .poweredOn {
                return linkPhase == .waitingForPower ? .beginConnection : .ignore
            }
            guard let unavailable = Self.unavailableState(for: powerState, includeTransient: true) else {
                return .ignore
            }
            return .interruptForUnavailablePower(unavailable)
        }
    }

    /// 電源状態に対応する利用不可リンク状態を返します。
    ///
    /// 責務: 電源オフ・未許可・非対応と、必要時のみ一時状態（`unknown`/`resetting`）をリンク状態へ写像します。
    /// - Parameters:
    ///   - powerState: Bluetooth電源状態。
    ///   - includeTransient: `.unknown` / `.resetting` を `.idle` へ写像するかどうか。
    /// - Returns: 対応するリンク状態。対象外なら `nil`。
    private static func unavailableState(
        for powerState: BLECentralPowerState,
        includeTransient: Bool
    ) -> AdapterLinkState? {
        switch powerState {
        case .poweredOff:
            .disconnected(.bluetoothPoweredOff)
        case .unauthorized:
            .disconnected(.bluetoothUnauthorized)
        case .unsupported:
            .disconnected(.bluetoothUnsupported)
        case .unknown, .resetting:
            includeTransient ? .idle : nil
        case .poweredOn:
            nil
        }
    }
}
#endif
