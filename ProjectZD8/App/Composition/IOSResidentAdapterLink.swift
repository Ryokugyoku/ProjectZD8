#if os(iOS)
import Foundation

/// iOSプロセスに1本だけ存在する常駐Bluetoothリンク（BLE・Bluetooth Classic）と、その受信を引き受ける唯一のバイトストリームです。
///
/// 監視・車両識別・テレメトリは、すべてこの値が保持するストリームとトランスポート選択を共有します。
@MainActor
struct IOSResidentAdapterLink {
    /// 登録済みアダプターへ常駐接続・待機を行うBLE／Bluetooth Classic統合リンクルーターです。
    let link: RoutingAdapterLink

    /// 常駐リンクの受信を占有し、排他リースで分配するバイトストリームです(リンク1本につき1個)。
    let stream: AdapterLinkByteStream

    /// Bluetooth終端への接続で常駐リンク上のトランスポートを使うかどうかを選ぶ型です。
    let transportSelector: AdapterLinkOBDTransportSelector

    /// 常駐リンクが接続・探索・接続試行中のアダプターを探索候補へ統合するための読み取り境界です。
    let discoveryState: any ResidentAdapterDiscoveryStatePort

    /// BLEとBluetooth Classicの常駐リンクを束ねたルーター一式を1本だけ生成します。
    ///
    /// 責務: BLEリンク・ExternalAccessoryリンク・ルーター・バイトストリーム・トランスポート選択・探索状態参照を1組だけ組み立てます。起動時に1回だけ呼びます。
    /// - Returns: 未開始(`idle`)の常駐リンク一式。開始は常駐リンク監視が行います。
    static func make() -> IOSResidentAdapterLink {
        let externalAccessoryConfiguration = IOSExternalAccessoryProtocolConfiguration()
        let bleLink = BLEAdapterLink(central: AppleCoreBluetoothCentralRole())
        let classicLink = ExternalAccessoryAdapterLink(
            role: AppleExternalAccessoryLinkRole(),
            matchingProtocol: { protocolStrings in
                externalAccessoryConfiguration.matchingProtocol(in: protocolStrings)
            }
        )
        let link = RoutingAdapterLink(
            bleLink: bleLink,
            classicLink: classicLink,
            bleTargetSystemIdentifier: { [weak bleLink] in bleLink?.targetIdentifier?.uuidString },
            classicTargetSystemIdentifier: { [weak classicLink] in classicLink?.targetIdentifier },
            bleActivePreference: { [weak bleLink] in bleLink?.activePreference },
            classicActivePreference: { [weak classicLink] in classicLink?.activePreference }
        )
        let stream = AdapterLinkByteStream(link: link)
        let transportSelector = AdapterLinkOBDTransportSelector(
            stream: stream,
            linkTargetSystemIdentifier: { [weak link] in link?.targetSystemIdentifier }
        )
        let discoveryState = BLEAdapterLinkResidentDiscoveryState(link: link)
        return IOSResidentAdapterLink(
            link: link,
            stream: stream,
            transportSelector: transportSelector,
            discoveryState: discoveryState
        )
    }
}
#endif
