import Foundation
import ZD8Domain

/// 車両別の共通指標採用元設定および手動 PID 再プローブポートの組み立てを集約します。
///
/// `IOSApplicationComposition` / `MacOSApplicationComposition` 等の 500 行上限を維持しつつ、
/// iOS / macOS およびフォアグラウンド / バックグラウンド起動経路で同一の DI 配線を共有します。
@MainActor
enum VehiclePIDPreferenceComposition {
    /// 共有製品 DB 接続から共通指標手動採用元の保存先を生成します。
    ///
    /// 責務: `ProductDatabaseRepositoryFactory` 経由で GRDB 実装または利用不能代替を返します。
    /// - Parameter database: プロセス内で共有する製品 DB 接続。
    /// - Returns: 手動採用元 Repository。DB 準備失敗時は `UnavailableVehiclePIDMetricPreferenceRepository`。
    static func makeMetricPreferenceRepository(
        database: ApplicationDatabaseConnection
    ) -> any VehiclePIDMetricPreferenceRepository {
        ProductDatabaseRepositoryFactory().makeVehiclePIDMetricPreferenceRepository(database: database)
    }

    /// 共通の再プローブポートを組み立てます。
    ///
    /// 責務: 車両別対応 PID・定義・プローブ状態・PID 通信境界・終端解決クロージャを `VehiclePIDReprobeAdapter` へ統合します。
    /// - Parameters:
    ///   - database: プロセス内で共有する製品 DB 接続。
    ///   - pidCapabilityRepository: 車両別対応 PID 保存先。
    ///   - pidDefinitionRepository: PID 定義カタログ。
    ///   - telemetry: 再プローブ通信を実行する PID 取得境界。
    ///   - resolveEndpoint: 接続終端を解決する狭いクロージャ。
    ///   - isConnectionActive: 記録中・接続中を判定するガードクロージャ。
    /// - Returns: `VehicleManagement` へ注入する手動再プローブポート。
    static func makeReprobePort(
        database: ApplicationDatabaseConnection,
        pidCapabilityRepository: any VehiclePIDCapabilityRepository,
        pidDefinitionRepository: any OBDPIDDefinitionRepository,
        telemetry: any OBDPIDTelemetryPort,
        resolveEndpoint: @escaping @Sendable () async -> OBDConnectionEndpoint?,
        isConnectionActive: @escaping @Sendable () async -> Bool = { false }
    ) -> any VehiclePIDReprobePort {
        let probeStateRepository = ProductDatabaseRepositoryFactory()
            .makeVehiclePIDProbeStateRepository(database: database)
        let loadCapabilities = LoadVehiclePIDCapabilitiesUseCase(
            repository: pidCapabilityRepository,
            telemetry: telemetry,
            definitionRepository: pidDefinitionRepository,
            probeStateRepository: probeStateRepository,
            clock: ContinuousMonotonicClock()
        )
        return VehiclePIDReprobeAdapter(
            loadVehicleCapabilities: loadCapabilities,
            resolveEndpoint: resolveEndpoint,
            isConnectionActive: isConnectionActive,
            endSession: { await telemetry.endSession() }
        )
    }

    /// 保存済み既定アダプター設定から接続終端を解決します。
    ///
    /// 責務: プライマリーアダプター設定が存在する場合はデモ識別子を含めて `OBDConnectionEndpoint` へ変換します。
    /// - Parameter preferencePort: プライマリーアダプター設定の読込元。
    /// - Returns: 解決できた OBD 接続終端。設定が存在しない場合は `nil`。
    static func resolvePreferredAdapterEndpoint(
        preferencePort: any DefaultAdapterPreferencePort = UserDefaultsDefaultAdapterPreferenceStore()
    ) -> OBDConnectionEndpoint? {
        guard let preference = preferencePort.load() else { return nil }
        return endpoint(from: preference)
    }

    /// 既定アダプター設定を通信層へ渡す `OBDConnectionEndpoint` へ変換します。
    ///
    /// 責務: 物理方式・システム識別子・表示名を保った終端値オブジェクトを生成します。
    /// - Parameter preference: 保存済みのプライマリーアダプター設定。
    /// - Returns: 変換された OBD 接続終端。
    static func endpoint(from preference: DefaultAdapterPreference) -> OBDConnectionEndpoint {
        OBDConnectionEndpoint(
            transport: preference.connectionTransport,
            systemIdentifier: preference.systemIdentifier,
            displayName: preference.displayName
        )
    }

    #if os(iOS)
    /// iOS 向けの手動 PID 再プローブポートを生成します。
    ///
    /// 責務: 常駐 Bluetooth リンク共有・デモ切替・iOS 終端解決クロージャを `VehiclePIDReprobeAdapter` へ結び付けます。
    static func makeIOSReprobePort(
        database: ApplicationDatabaseConnection,
        pidCapabilityRepository: any VehiclePIDCapabilityRepository,
        pidDefinitionRepository: any OBDPIDDefinitionRepository,
        residentLink: IOSResidentAdapterLink,
        isConnectionActive: @escaping @MainActor () -> Bool = { false }
    ) -> any VehiclePIDReprobePort {
        let externalAccessoryConfiguration = IOSExternalAccessoryProtocolConfiguration()
        let live = OBDLinkEXPIDTelemetryAdapter { endpoint in
            try IOSApplicationComposition.makeBluetoothOBDTransport(
                for: endpoint,
                configuration: externalAccessoryConfiguration,
                residentLink: residentLink,
                isTelemetry: false
            )
        }
        let telemetry = DemoAwareOBDPIDTelemetryAdapter(live: live, demo: DemoOBDPIDTelemetryAdapter())
        return makeReprobePort(
            database: database,
            pidCapabilityRepository: pidCapabilityRepository,
            pidDefinitionRepository: pidDefinitionRepository,
            telemetry: telemetry,
            resolveEndpoint: {
                await MainActor.run {
                    resolveIOSReprobeEndpoint(residentLink: residentLink)
                }
            },
            isConnectionActive: {
                await MainActor.run { isConnectionActive() }
            }
        )
    }

    /// iOS のプライマリーアダプター設定・常駐リンク・接続済み Classic 機器から再プローブ終端を解決します。
    ///
    /// 責務: デモ設定時はデモ終端を返し、実機設定時は常駐リンクや Classic 接続候補、または保存済み設定終端を返します。
    static func resolveIOSReprobeEndpoint(
        residentLink: IOSResidentAdapterLink,
        preferencePort: any DefaultAdapterPreferencePort = UserDefaultsDefaultAdapterPreferenceStore(),
        discoverClassicAdapters: (() -> [DiscoveredAdapter])? = nil
    ) -> OBDConnectionEndpoint? {
        guard let preference = preferencePort.load() else { return nil }
        if preference.isDemoAdapter {
            return endpoint(from: preference)
        }
        if let connected = residentLink.discoveryState.connectedBluetoothAdapter(),
           preference.matches(connected) {
            return OBDConnectionEndpoint(adapter: connected)
        }
        if preference.connectionTransport == .bluetoothClassic {
            let accessories = discoverClassicAdapters?()
                ?? IOSExternalAccessoryAdapterDiscovery(
                    configuration: IOSExternalAccessoryProtocolConfiguration()
                ).connectedAdapters()
            if let matched = accessories.first(where: { preference.matches($0) }) {
                return OBDConnectionEndpoint(adapter: matched)
            }
        }
        return endpoint(from: preference)
    }
    #endif

    #if os(macOS)
    /// macOS 向けの手動 PID 再プローブポートを生成します。
    ///
    /// 責務: USB シリアル / Bluetooth / デモ切替・プライマリーアダプター終端解決を `VehiclePIDReprobeAdapter` へ結び付けます。
    static func makeMacOSReprobePort(
        database: ApplicationDatabaseConnection,
        pidCapabilityRepository: any VehiclePIDCapabilityRepository,
        pidDefinitionRepository: any OBDPIDDefinitionRepository,
        isConnectionActive: @escaping @MainActor () -> Bool = { false }
    ) -> any VehiclePIDReprobePort {
        let live = OBDLinkEXPIDTelemetryAdapter { endpoint in
            try MacOSApplicationComposition.makeOBDCommandTransport(for: endpoint)
        }
        let telemetry = DemoAwareOBDPIDTelemetryAdapter(live: live, demo: DemoOBDPIDTelemetryAdapter())
        return makeReprobePort(
            database: database,
            pidCapabilityRepository: pidCapabilityRepository,
            pidDefinitionRepository: pidDefinitionRepository,
            telemetry: telemetry,
            resolveEndpoint: {
                await MainActor.run {
                    resolvePreferredAdapterEndpoint()
                }
            },
            isConnectionActive: {
                await MainActor.run { isConnectionActive() }
            }
        )
    }
    #endif
}
