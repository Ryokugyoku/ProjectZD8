#if os(iOS) || os(macOS)
import Foundation
import ZD8Domain

/// BLEとBluetooth Classicの常駐リンクを切り替え、単一の `AdapterLinkPort` として提供するルーターです。
///
/// 接続方式が切り替わる際は必ず旧リンクの `stop()` を同期完了させてから新リンクを開始し、
/// 非アクティブ側リンクからの遅延イベントを遮断します。
@MainActor
final class RoutingAdapterLink: AdapterLinkPort {
    /// 現在のリンク状態です。
    private(set) var state: AdapterLinkState = .idle
    /// リンク状態が変化したときに新しい状態を受け取る処理です。
    var stateDidChange: (@MainActor (AdapterLinkState) -> Void)?
    /// アダプターから受信したバイトを届いた順にそのまま受け取る処理です。
    var dataDidReceive: (@MainActor (Data) -> Void)?

    /// 常駐BLEリンクです。
    private let bleLink: any AdapterLinkPort
    /// 常駐Bluetooth Classicリンクです。
    private let classicLink: any AdapterLinkPort
    /// BLEリンクの接続対象システム識別子を返す処理です。
    private let bleTargetSystemIdentifier: @MainActor () -> String?
    /// Bluetooth Classicリンクの接続対象システム識別子を返す処理です。
    private let classicTargetSystemIdentifier: @MainActor () -> String?
    /// BLEリンクが保持中の既定アダプター設定を返す任意の処理です。
    private let bleActivePreference: (@MainActor () -> DefaultAdapterPreference?)?
    /// Bluetooth Classicリンクが保持中の既定アダプター設定を返す任意の処理です。
    private let classicActivePreference: (@MainActor () -> DefaultAdapterPreference?)?

    /// 現在アクティブな物理通信方式です。
    private(set) var activeTransport: OBDConnectionEndpoint.Transport?
    /// 最後に開始した有効な既定アダプター設定です。
    private var currentPreference: DefaultAdapterPreference?
    /// アプリが前面にいるかどうかです。切替後の新リンクにも引き継ぎます。
    private var isForeground = false

    /// 手動接続との競合回避のために現在一時休止中かどうかです。
    ///
    /// 責務: 現在アクティブなリンクの休止状態を返し、アクティブリンクがなければ `false` を返します。
    var isSuspendedForExternalUse: Bool {
        activeLink?.isSuspendedForExternalUse ?? false
    }

    /// 現在アクティブなリンクの接続対象システム識別子です。
    ///
    /// 責務: トランスポート選択や監視向けに、現在アクティブなリンクの識別子を返します。
    var targetSystemIdentifier: String? {
        switch activeTransport {
        case .bluetoothLowEnergy:
            bleTargetSystemIdentifier()
        case .bluetoothClassic:
            classicTargetSystemIdentifier()
        case .serial, nil:
            nil
        }
    }

    /// 現在アクティブなリンクに設定されている既定アダプター設定です。
    ///
    /// 責務: 注入された設定参照またはルーターが保持する開始済み設定を返します。
    var activePreference: DefaultAdapterPreference? {
        switch activeTransport {
        case .bluetoothLowEnergy:
            if let bleActivePreference { return bleActivePreference() }
            return currentPreference
        case .bluetoothClassic:
            if let classicActivePreference { return classicActivePreference() }
            return currentPreference
        case .serial, nil:
            return nil
        }
    }

    /// BLEとClassicの常駐リンクおよび識別子参照を注入して生成します。
    ///
    /// 責務: 両リンクの通知先をルーターへ接続し、アクティブ側のみを外側へ中継できる状態にします。
    /// - Parameters:
    ///   - bleLink: 常駐BLEリンク。
    ///   - classicLink: 常駐Bluetooth Classicリンク。
    ///   - bleTargetSystemIdentifier: BLEリンクの接続対象システム識別子を返す処理。
    ///   - classicTargetSystemIdentifier: Classicリンクの接続対象システム識別子を返す処理。
    ///   - bleActivePreference: BLEリンクの現在設定を返す任意の処理。省略時はルーター保持値を返します。
    ///   - classicActivePreference: Classicリンクの現在設定を返す任意の処理。省略時はルーター保持値を返します。
    init(
        bleLink: any AdapterLinkPort,
        classicLink: any AdapterLinkPort,
        bleTargetSystemIdentifier: @escaping @MainActor () -> String?,
        classicTargetSystemIdentifier: @escaping @MainActor () -> String?,
        bleActivePreference: (@MainActor () -> DefaultAdapterPreference?)? = nil,
        classicActivePreference: (@MainActor () -> DefaultAdapterPreference?)? = nil
    ) {
        self.bleLink = bleLink
        self.classicLink = classicLink
        self.bleTargetSystemIdentifier = bleTargetSystemIdentifier
        self.classicTargetSystemIdentifier = classicTargetSystemIdentifier
        self.bleActivePreference = bleActivePreference
        self.classicActivePreference = classicActivePreference

        bleLink.stateDidChange = { [weak self] newState in
            self?.handleStateChange(newState, from: .bluetoothLowEnergy)
        }
        bleLink.dataDidReceive = { [weak self] data in
            self?.handleDataReceive(data, from: .bluetoothLowEnergy)
        }
        classicLink.stateDidChange = { [weak self] newState in
            self?.handleStateChange(newState, from: .bluetoothClassic)
        }
        classicLink.dataDidReceive = { [weak self] data in
            self?.handleDataReceive(data, from: .bluetoothClassic)
        }
    }

    /// 指定された登録済みアダプターへのリンクを開始します。
    ///
    /// 責務: 通信方式の切替時は旧リンクを遮断・停止完了してから新リンクを開始し、非対象設定では待機状態へ戻します。
    /// - Parameter preference: 接続対象の登録済みアダプター設定。
    func start(preference: DefaultAdapterPreference) {
        guard let nextTransport = Self.supportedTransport(for: preference) else {
            deactivateCurrentLink()
            transition(to: .idle)
            return
        }
        if activeTransport != nextTransport {
            deactivateCurrentLink()
        }
        currentPreference = preference
        activeTransport = nextTransport
        let targetLink = link(for: nextTransport)
        targetLink.setForeground(isForeground)
        targetLink.start(preference: preference)
        transition(to: targetLink.state)
    }

    /// 現在のリンクを停止して `idle` へ戻します。
    ///
    /// 責務: アクティブなリンクを遮断して同期停止させ、公開状態が `idle` でない場合のみ1回だけ `idle` を通知します。
    func stop() {
        deactivateCurrentLink()
        transition(to: .idle)
    }

    /// アプリが前面にいるかどうかを常駐リンクへ伝えます。
    ///
    /// 責務: 最新の前面状態を保持し、アクティブリンクへの即時適用と将来の切替先への引き継ぎを行います。
    /// - Parameter isForeground: 前面なら `true`、背面なら `false`。
    func setForeground(_ isForeground: Bool) {
        self.isForeground = isForeground
        activeLink?.setForeground(isForeground)
    }

    /// 手動接続との競合回避のために非 `ready` のアクティブリンクを一時休止します。
    ///
    /// 責務: 現在アクティブなリンクへ休止要求を委譲します。
    func suspendForExternalUse() {
        activeLink?.suspendForExternalUse()
    }

    /// 手動接続の使用終了後に一時休止していたリンクを再開します。
    ///
    /// 責務: 現在アクティブなリンクへ再開要求を委譲します。
    func resumeFromExternalUse() {
        activeLink?.resumeFromExternalUse()
    }

    /// アダプターへバイト列を送信します。
    ///
    /// 責務: 現在アクティブなリンクへ書き込みを委譲し、アクティブリンクがなければ `.notReady` を投げます。
    /// - Parameter data: 送信するバイト列。
    /// - Throws: アクティブリンク未設定時の `AdapterLinkWriteError.notReady`、または委譲先リンクが投げたエラー。
    func write(_ data: Data) async throws {
        guard let activeLink else { throw AdapterLinkWriteError.notReady }
        try await activeLink.write(data)
    }

    /// 現在アクティブなリンクです。
    private var activeLink: (any AdapterLinkPort)? {
        activeTransport.map(link(for:))
    }

    /// 現在のアクティブリンクを遮断して停止させます。
    ///
    /// 責務: 旧リンクのイベント転送を先に止めた上で `stop()` を同期完了させ、二重通知や遅延通知を防ぎます。
    private func deactivateCurrentLink() {
        guard let previousTransport = activeTransport else {
            currentPreference = nil
            return
        }
        activeTransport = nil
        currentPreference = nil
        link(for: previousTransport).stop()
    }

    /// 指定された通信方式に対応するリンク実装を返します。
    ///
    /// 責務: 常駐対応方式に対応するリンク実装へ写像します。
    /// - Parameter transport: 通信方式。
    /// - Returns: 対応するリンク実装。
    private func link(for transport: OBDConnectionEndpoint.Transport) -> any AdapterLinkPort {
        switch transport {
        case .bluetoothLowEnergy:
            bleLink
        case .bluetoothClassic:
            classicLink
        case .serial:
            // `supportedTransport(for:)` が `.serial` を `nil` として除外するため通常到達しない。
            classicLink
        }
    }

    /// 設定が常駐リンクの対象であれば対応する通信方式を返します。
    ///
    /// 責務: 非デモのBLEまたはBluetooth Classicだけを有効なルーティング対象として判定します。
    /// - Parameter preference: 既定アダプター設定。
    /// - Returns: 常駐対象なら通信方式、対象外（シリアルまたはデモ）なら `nil`。
    private static func supportedTransport(
        for preference: DefaultAdapterPreference
    ) -> OBDConnectionEndpoint.Transport? {
        guard !preference.isDemoAdapter else { return nil }
        switch preference.connectionTransport {
        case .bluetoothLowEnergy:
            return .bluetoothLowEnergy
        case .bluetoothClassic:
            return .bluetoothClassic
        case .serial:
            return nil
        }
    }

    /// 配下リンクからの状態変化イベントをアクティブ側のみ転送します。
    ///
    /// 責務: 非アクティブ側リンクからの遅延イベントを遮断し、アクティブ側のみ公開状態を更新します。
    /// - Parameters:
    ///   - newState: 通知された新しい状態。
    ///   - source: 通知元の通信方式。
    private func handleStateChange(_ newState: AdapterLinkState, from source: OBDConnectionEndpoint.Transport) {
        guard activeTransport == source else { return }
        transition(to: newState)
    }

    /// 配下リンクからの受信データをアクティブ側のみ転送します。
    ///
    /// 責務: 非アクティブ側リンクからの受信を遮断し、アクティブ側のバイト列だけを上流へ渡します。
    /// - Parameters:
    ///   - data: 受信したバイト列。
    ///   - source: 通知元の通信方式。
    private func handleDataReceive(_ data: Data, from source: OBDConnectionEndpoint.Transport) {
        guard activeTransport == source else { return }
        dataDidReceive?(data)
    }

    /// 公開状態を変化時のみ更新して通知します。
    ///
    /// 責務: 同値遷移を抑止し、`idle` などの状態通知が重複発火しないことを保証します。
    /// - Parameter newState: 新しいリンク状態。
    private func transition(to newState: AdapterLinkState) {
        guard newState != state else { return }
        state = newState
        stateDidChange?(newState)
    }
}
#endif
