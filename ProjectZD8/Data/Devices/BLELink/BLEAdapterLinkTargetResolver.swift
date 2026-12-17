#if os(iOS) || os(macOS)
import Foundation

/// 登録済みアダプターを「復元済み → システム接続済み → 識別子取得 → スキャン」の順で解決し、接続状態に応じた開始行動を決めます。
@MainActor
struct BLEAdapterLinkTargetResolver {
    /// 解決結果に応じた次の進行方法です。
    enum Resolution {
        /// 既に接続済みのため `connect` を再発行せず即座にService探索へ進みます。
        case startDiscovery(any BLEPeripheralRole)
        /// 既にOSが接続処理中のため `connect` を重複発行せず完了通知を待ちます。
        case waitConnecting(any BLEPeripheralRole)
        /// 未接続のため `central.connect` を発行します。
        case connect(any BLEPeripheralRole)
        /// 見つからないため既知UART Service限定スキャンを開始します。
        case startScan
    }

    /// 状態復元で渡され、まだ引き継いでいないペリフェラル一覧です。
    private(set) var restoredPeripherals: [any BLEPeripheralRole] = []

    /// 状態復元されたペリフェラル一覧を記録します。
    ///
    /// 責務: `willRestore` で受け取ったペリフェラル一覧を後続の解決まで保持します。
    /// - Parameter restored: OSが復元したペリフェラル一覧。
    mutating func recordRestored(_ restored: [any BLEPeripheralRole]) {
        restoredPeripherals = restored
    }

    /// 登録済み識別子に一致する未消費の復元済みペリフェラルがあるかを返します。
    ///
    /// 責務: 復元イベント受信時に即時引き継ぎ対象が存在するかを判定します。
    /// - Parameter targetIdentifier: 登録済みアダプターのUUID。
    /// - Returns: 一致する復元済みペリフェラルが含まれていれば `true`。
    func hasRestoredMatch(for targetIdentifier: UUID) -> Bool {
        restoredPeripherals.contains { $0.identifier == targetIdentifier }
    }

    /// 復元済み・システム接続済み・識別子取得の順に対象ペリフェラルを解決します。
    ///
    /// 責務: `connect` 重複発行や状態滞留を防ぐため、取得したペリフェラルの現在状態に応じた開始行動を返します。
    /// - Parameters:
    ///   - targetIdentifier: 登録済みアダプターのUUID。
    ///   - serviceUUIDs: システム接続済み探索に使う既知UART Service UUID一覧。
    ///   - central: ペリフェラル取得に使うBluetooth中央役。
    /// - Returns: 解決結果と次の進行方法。
    mutating func resolve(
        targetIdentifier: UUID,
        serviceUUIDs: [String],
        using central: any BLECentralRole
    ) -> Resolution {
        if let restored = takeRestoredPeripheral(matching: targetIdentifier) {
            return resolution(for: restored)
        }
        let connected = central.retrieveConnectedPeripherals(withServices: serviceUUIDs)
        if let matchedConnected = connected.first(where: { $0.identifier == targetIdentifier }) {
            return resolution(for: matchedConnected)
        }
        let retrieved = central.retrievePeripherals(withIdentifiers: [targetIdentifier])
        if let matchedRetrieved = retrieved.first(where: { $0.identifier == targetIdentifier }) {
            return resolution(for: matchedRetrieved)
        }
        return .startScan
    }

    /// 一致する復元済みペリフェラルを取り出します。
    ///
    /// 責務: 復元一覧から一致する機器を1件返し、消費後に一覧を空にします。
    /// - Parameter identifier: 登録済みアダプターのUUID。
    /// - Returns: 一致したペリフェラル。無ければ `nil`。
    private mutating func takeRestoredPeripheral(matching identifier: UUID) -> (any BLEPeripheralRole)? {
        guard let matched = restoredPeripherals.first(where: { $0.identifier == identifier }) else { return nil }
        restoredPeripherals.removeAll()
        return matched
    }

    /// ペリフェラルの現在接続状態に応じた進行方法を返します。
    ///
    /// 責務: `.connected` は探索へ、`.connecting` は接続待ちへ、その他は新規接続要求へ振り分けます。
    /// - Parameter peripheral: 解決されたペリフェラル。
    /// - Returns: 接続状態に対応する進行方法。
    private func resolution(for peripheral: any BLEPeripheralRole) -> Resolution {
        switch peripheral.connectionState {
        case .connected:
            .startDiscovery(peripheral)
        case .connecting:
            .waitConnecting(peripheral)
        case .disconnected, .disconnecting:
            .connect(peripheral)
        }
    }
}
#endif
