import Foundation

/// システムのデバイス情報から検出したアダプター候補を表します。
public struct DiscoveredAdapter: Equatable, Identifiable, Sendable {
    /// 同一候補を探索結果間で識別する安定識別子です。
    public let id: String

    /// 候補を検出した物理接続方式です。
    public let transportMode: AdapterTransportMode

    /// OBDコマンド通信で使用する物理終端の種類です。
    public let connectionTransport: OBDConnectionEndpoint.Transport

    /// 一覧で優先表示する名称または代替識別子です。
    public let displayName: String

    /// システムから取得できたメーカー名称です。
    public let manufacturerName: String?

    /// システムから取得できた製品名称です。
    public let productName: String?

    /// Bluetoothアドバタイズメントから取得できたローカル名称です。
    public let advertisementLocalName: String?

    /// BluetoothアドバタイズメントにManufacturer Dataが含まれていたかどうかです。
    public let hasManufacturerData: Bool?

    /// Bluetoothアドバタイズメントから取得できたService UUID一覧です。
    public let bluetoothServiceIdentifiers: [String]

    /// システムが候補へ割り当てた識別子です。
    public let systemIdentifier: String

    /// システムから取得できたシリアル番号です。
    public let serialNumber: String?

    /// システムから取得できたベンダー識別値です。
    public let vendorIdentifier: String?

    /// システムから取得できた製品識別値です。
    public let productIdentifier: String?

    /// 検出時点で接続済みと確認できたかどうかです。
    public let isConnected: Bool

    /// 検出時点でシステムから取得できた接続状態です。
    public let connectionState: DiscoveredAdapterConnectionState

    /// システム由来の各項目を保持するアダプター候補を生成します。
    ///
    /// 責務: 1件の検出結果を表示と後続設定に利用できる不変値へまとめます。
    /// - Parameters:
    ///   - id: 同一候補を識別する安定識別子。
    ///   - transportMode: 候補を検出した物理接続方式。
    ///   - connectionTransport: OBDコマンド通信で使用する物理終端。省略時は探索方式から解決します。
    ///   - displayName: 一覧で優先表示する名称または代替識別子。
    ///   - manufacturerName: システムから取得できたメーカー名称。
    ///   - productName: システムから取得できた製品名称。
    ///   - advertisementLocalName: Bluetoothアドバタイズメントから取得できたローカル名称。
    ///   - hasManufacturerData: BluetoothアドバタイズメントにManufacturer Dataが含まれていたかどうか。
    ///   - bluetoothServiceIdentifiers: Bluetooth広告から取得できたService UUID一覧。
    ///   - systemIdentifier: システムが候補へ割り当てた識別子。
    ///   - serialNumber: システムから取得できたシリアル番号。
    ///   - vendorIdentifier: システムから取得できたベンダー識別値。
    ///   - productIdentifier: システムから取得できた製品識別値。
    ///   - isConnected: 検出時点で接続済みと確認できたかどうか。
    ///   - connectionState: 検出時点でシステムから取得できた接続状態。省略時は `isConnected` から解決します。
    nonisolated public init(
        id: String,
        transportMode: AdapterTransportMode,
        connectionTransport: OBDConnectionEndpoint.Transport? = nil,
        displayName: String,
        manufacturerName: String? = nil,
        productName: String? = nil,
        advertisementLocalName: String? = nil,
        hasManufacturerData: Bool? = nil,
        bluetoothServiceIdentifiers: [String] = [],
        systemIdentifier: String,
        serialNumber: String? = nil,
        vendorIdentifier: String? = nil,
        productIdentifier: String? = nil,
        isConnected: Bool,
        connectionState: DiscoveredAdapterConnectionState? = nil
    ) {
        self.id = id
        self.transportMode = transportMode
        self.connectionTransport = connectionTransport
            ?? (transportMode == .usb ? .serial : .bluetoothLowEnergy)
        self.displayName = displayName
        self.manufacturerName = manufacturerName
        self.productName = productName
        self.advertisementLocalName = advertisementLocalName
        self.hasManufacturerData = hasManufacturerData
        self.bluetoothServiceIdentifiers = bluetoothServiceIdentifiers
        self.systemIdentifier = systemIdentifier
        self.serialNumber = serialNumber
        self.vendorIdentifier = vendorIdentifier
        self.productIdentifier = productIdentifier
        self.isConnected = isConnected
        self.connectionState = connectionState ?? (isConnected ? .connected : .disconnected)
    }
}
