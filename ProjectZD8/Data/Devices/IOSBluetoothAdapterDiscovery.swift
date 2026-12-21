import ZD8Domain
#if os(iOS)
/// iOSのBluetooth Classic接続一覧とBluetooth Low Energyスキャンを統合します。
@MainActor
final class IOSBluetoothAdapterDiscovery: AdapterDiscoveryPort {
    /// 接続済みExternalAccessory候補の取得境界です。
    private let externalAccessoryDiscovery: any AdapterDiscoveryPort
    /// 周辺Bluetooth Low Energy候補のスキャン境界です。
    private let lowEnergyDiscovery: any AdapterDiscoveryPort
    /// 常駐リンクが接続中のBluetoothアダプターを参照する境界です。
    private let residentAdapterState: (any ResidentAdapterDiscoveryStatePort)?

    /// 製品用のBluetooth探索境界を生成します。
    ///
    /// 責務: ExternalAccessory・CoreBluetooth・常駐リンク状態を1件のiOS Bluetooth探索へ結合します。
    /// - Parameters:
    ///   - externalAccessoryConfiguration: メーカー確認済みExternalAccessoryプロトコル許可集合。
    ///   - residentAdapterState: 常駐リンクの接続中アダプター参照境界。省略時は参照しません。
    convenience init(
        externalAccessoryConfiguration: IOSExternalAccessoryProtocolConfiguration,
        residentAdapterState: (any ResidentAdapterDiscoveryStatePort)? = nil
    ) {
        self.init(
            externalAccessoryDiscovery: IOSExternalAccessoryAdapterDiscovery(
                configuration: externalAccessoryConfiguration
            ),
            lowEnergyDiscovery: AppleCoreBluetoothAdapterDiscovery(),
            residentAdapterState: residentAdapterState
        )
    }

    /// Bluetooth探索境界と常駐リンク状態参照を注入して生成します。
    ///
    /// 責務: Bluetooth Classic・Low Energy・常駐リンク候補の統合順序をテスト可能な境界へ固定します。
    /// - Parameters:
    ///   - externalAccessoryDiscovery: 接続済みExternalAccessory候補の取得境界。
    ///   - lowEnergyDiscovery: 周辺Bluetooth Low Energy候補のスキャン境界。
    ///   - residentAdapterState: 常駐リンクの接続中アダプター参照境界。省略時は参照しません。
    init(
        externalAccessoryDiscovery: any AdapterDiscoveryPort,
        lowEnergyDiscovery: any AdapterDiscoveryPort,
        residentAdapterState: (any ResidentAdapterDiscoveryStatePort)? = nil
    ) {
        self.externalAccessoryDiscovery = externalAccessoryDiscovery
        self.lowEnergyDiscovery = lowEnergyDiscovery
        self.residentAdapterState = residentAdapterState
    }

    /// Bluetooth Classic接続一覧とLow Energyスキャン結果を重複なく返します。
    ///
    /// 責務: 1回のBluetooth探索要求を2種類のiOS Bluetooth候補へ統合します。
    /// - Parameter mode: 探索対象の物理接続方式。
    /// - Returns: ExternalAccessoryを優先し識別子で重複を除いた候補一覧。
    /// - Throws: Bluetooth以外、または候補を取得できない状態での下位探索エラー。
    func discoverAdapters(for mode: AdapterTransportMode) async throws -> [DiscoveredAdapter] {
        guard mode == .bluetooth else {
            throw AdapterDiscoveryError.transportUnsupported
        }
        let externalAccessories = try await externalAccessoryDiscovery.discoverAdapters(for: mode)
        let residentAdapter = residentAdapterState?.connectedBluetoothAdapter()
        do {
            let lowEnergyAdapters = try await lowEnergyDiscovery.discoverAdapters(for: mode)
            let mergedLowEnergy = mergedLowEnergyAdapters(lowEnergyAdapters, residentAdapter: residentAdapter)
            return unique(externalAccessories + mergedLowEnergy)
        } catch where !externalAccessories.isEmpty || residentAdapter != nil {
            let fallbackResident = residentAdapter.map { [$0] } ?? []
            return unique(externalAccessories + fallbackResident)
        }
    }

    /// BLEスキャン候補へ常駐リンク接続中のアダプターを重複なく統合します。
    ///
    /// 責務: スキャンに現れない常駐接続中アダプターを末尾へ補い、同IDの未接続候補は接続中状態で置き換えます。
    /// - Parameters:
    ///   - lowEnergyAdapters: スキャンおよびシステム接続済み取得で得たBLE候補一覧。
    ///   - residentAdapter: 常駐リンクが接続中として扱っている候補。
    /// - Returns: 統合後のBLE候補一覧。
    private func mergedLowEnergyAdapters(
        _ lowEnergyAdapters: [DiscoveredAdapter],
        residentAdapter: DiscoveredAdapter?
    ) -> [DiscoveredAdapter] {
        guard let residentAdapter else { return lowEnergyAdapters }
        if let existingIndex = lowEnergyAdapters.firstIndex(where: { $0.id == residentAdapter.id }) {
            var merged = lowEnergyAdapters
            if !merged[existingIndex].isConnected {
                merged[existingIndex] = residentAdapter
            }
            return merged
        }
        return lowEnergyAdapters + [residentAdapter]
    }

    /// 識別子が重複する探索候補を先着優先で除外します。
    ///
    /// 責務: 複数Bluetooth境界の候補列を1件の識別子につき最初の候補へ縮約します。
    /// - Parameter adapters: 統合前の探索候補列。
    /// - Returns: 入力順を維持した重複なし候補列。
    private func unique(_ adapters: [DiscoveredAdapter]) -> [DiscoveredAdapter] {
        var identifiers: Set<String> = []
        return adapters.filter { identifiers.insert($0.id).inserted }
    }
}
#endif
