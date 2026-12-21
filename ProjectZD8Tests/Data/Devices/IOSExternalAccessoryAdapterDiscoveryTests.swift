#if os(iOS)
import XCTest
import ZD8Domain
@testable import ProjectZD8

/// iOS ExternalAccessoryの構成、候補判定、識別値保護を検証します。
@MainActor
final class IOSExternalAccessoryAdapterDiscoveryTests: XCTestCase {
    /// 製品用Info.plistが実機試験対象のOBDLinkプロトコルだけを許可することを検証します。
    ///
    /// 責務: iOS製品構成のExternalAccessory許可値を実験対象の `com.obdlink` へ固定します。
    func testProductInfoPlistAllowsExperimentalOBDLinkProtocol() throws {
        let dictionary = try productInfoPlist()

        XCTAssertEqual(
            dictionary[IOSExternalAccessoryProtocolConfiguration.infoPlistKey] as? [String],
            ["com.obdlink"]
        )
    }

    /// 製品用Info.plistがBLEとExternalAccessoryの接続中取得をバックグラウンドで許可することを検証します。
    ///
    /// 責務: iOS製品構成のバックグラウンドモードを2種類のBluetooth通信経路へ固定します。
    func testProductInfoPlistAllowsBackgroundBluetoothAcquisition() throws {
        let dictionary = try productInfoPlist()
        let modes = try XCTUnwrap(dictionary["UIBackgroundModes"] as? [String])

        XCTAssertEqual(Set(modes), ["bluetooth-central", "external-accessory"])
    }

    /// プロトコル構成が空白と重複を除くことを検証します。
    ///
    /// 責務: Info.plist相当の入力が比較可能な許可集合へ正規化されることを確認します。
    func testProtocolConfigurationNormalizesValues() {
        let configuration = IOSExternalAccessoryProtocolConfiguration(
            protocolStrings: [" com.obdlink ", "com.obdlink", "   "]
        )

        XCTAssertEqual(configuration.protocolStrings, ["com.obdlink"])
        XCTAssertEqual(
            configuration.matchingProtocol(in: ["unrelated", "com.obdlink"]),
            "com.obdlink"
        )
    }

    /// 許可済みプロトコルを持つ接続済みMX+候補がClassic終端になることを検証します。
    ///
    /// 責務: 接続済みExternalAccessory検出値が選択可能なBluetooth Classic候補へ変換されることを確認します。
    func testConnectedMatchingAccessoryBecomesBluetoothClassicCandidate() async throws {
        let snapshot = makeSnapshot()
        let discovery = IOSExternalAccessoryAdapterDiscovery(
            configuration: IOSExternalAccessoryProtocolConfiguration(
                protocolStrings: ["com.obdlink"]
            ),
            loadSnapshots: { [snapshot] }
        )

        let adapters = try await discovery.discoverAdapters(for: .bluetooth)
        let adapter = try XCTUnwrap(adapters.first)

        XCTAssertEqual(adapter.displayName, "OBDLink MX+")
        XCTAssertEqual(adapter.transportMode, .bluetooth)
        XCTAssertEqual(adapter.connectionTransport, .bluetoothClassic)
        XCTAssertTrue(adapter.isConnected)
        XCTAssertEqual(adapter.connectionState, .connected)
        XCTAssertNil(adapter.serialNumber)
        XCTAssertFalse(adapter.systemIdentifier.contains("MXPLUS-SERIAL"))
        XCTAssertTrue(adapter.systemIdentifier.hasPrefix("external-accessory:"))
    }

    /// 許可プロトコルがない場合に接続済み候補を公開しないことを検証します。
    ///
    /// 責務: 未確認プロトコルのExternalAccessoryがOBD候補へ混入しないことを確認します。
    func testUnconfiguredProtocolDoesNotExposeAccessory() async throws {
        let snapshot = makeSnapshot()
        let discovery = IOSExternalAccessoryAdapterDiscovery(
            configuration: IOSExternalAccessoryProtocolConfiguration(protocolStrings: []),
            loadSnapshots: { [snapshot] }
        )

        let adapters = try await discovery.discoverAdapters(for: .bluetooth)

        XCTAssertTrue(adapters.isEmpty)
    }

    /// 不一致プロトコルまたは未接続アクセサリーを候補から除外することを検証します。
    ///
    /// 責務: ExternalAccessory候補が接続状態とプロトコル許可の両条件を要求することを確認します。
    func testDiscoveryRejectsDisconnectedAndMismatchedAccessories() async throws {
        let disconnected = makeSnapshot(isConnected: false)
        let mismatched = IOSExternalAccessorySnapshot(
            connectionID: 43,
            name: "Other",
            manufacturer: "Other",
            modelNumber: "Other",
            serialNumber: "OTHER-SERIAL",
            protocolStrings: ["com.example.other"],
            isConnected: true
        )
        let discovery = IOSExternalAccessoryAdapterDiscovery(
            configuration: IOSExternalAccessoryProtocolConfiguration(
                protocolStrings: ["com.obdlink"]
            ),
            loadSnapshots: { [disconnected, mismatched] }
        )

        let adapters = try await discovery.discoverAdapters(for: .bluetooth)

        XCTAssertTrue(adapters.isEmpty)
    }

    /// `connectedAdapters()` が `CoreBluetooth` を介さず同期で Bluetooth Classic 候補を返すことを検証します。
    ///
    /// 責務: 前面復帰や設定画面起動時の軽量同期取得経路を確認します。
    func testConnectedAdaptersReturnsMatchingClassicAdaptersSynchronously() throws {
        let snapshot = makeSnapshot()
        let discovery = IOSExternalAccessoryAdapterDiscovery(
            configuration: IOSExternalAccessoryProtocolConfiguration(protocolStrings: ["com.obdlink"]),
            loadSnapshots: { [snapshot] }
        )

        let adapters = discovery.connectedAdapters()
        let adapter = try XCTUnwrap(adapters.first)
        XCTAssertEqual(adapters.count, 1)
        XCTAssertEqual(adapter.connectionTransport, .bluetoothClassic)
        XCTAssertEqual(adapter.displayName, "OBDLink MX+")
    }

    /// テスト共通のMX+検出値を生成します。
    ///
    /// 責務: 接続状態だけを変更可能なExternalAccessoryテスト入力を構築します。
    /// - Parameter isConnected: iOSが報告する接続状態。
    /// - Returns: 許可プロトコルを公開するMX+相当スナップショット。
    private func makeSnapshot(isConnected: Bool = true) -> IOSExternalAccessorySnapshot {
        IOSExternalAccessorySnapshot(
            connectionID: 42,
            name: "OBDLink MX+",
            manufacturer: "OBD Solutions",
            modelNumber: "MX+",
            serialNumber: "MXPLUS-SERIAL",
            protocolStrings: ["com.obdlink"],
            isConnected: isConnected
        )
    }

    /// 現在のテストファイル位置からリポジトリルートURLを解決します。
    ///
    /// 責務: 製品Info.plist検証が参照するProjectZD8リポジトリルートを一意に返します。
    /// - Returns: `ProjectZD8Tests` の親ディレクトリURL。
    /// - Throws: テストファイルパスから `ProjectZD8Tests` を特定できない場合のエラー。
    private func repositoryRootURL() throws -> URL {
        let components = URL(filePath: #filePath).pathComponents
        guard let testsIndex = components.firstIndex(of: "ProjectZD8Tests") else {
            throw IOSExternalAccessoryAdapterDiscoveryTestError.repositoryRootNotFound
        }
        return URL(filePath: NSString.path(withComponents: Array(components[..<testsIndex])))
    }

    /// 製品用Info.plistを比較可能な辞書として読み込みます。
    ///
    /// 責務: リポジトリ内のiOS製品構成を1件のProperty List辞書へ変換します。
    /// - Returns: `ProjectZD8/Info.plist` のルート辞書。
    /// - Throws: リポジトリルート解決、ファイル読込、Property List変換、または辞書変換に失敗した場合のエラー。
    private func productInfoPlist() throws -> [String: Any] {
        let infoPlistURL = try repositoryRootURL()
            .appending(path: "ProjectZD8/Info.plist")
        let data = try Data(contentsOf: infoPlistURL)
        let propertyList = try PropertyListSerialization.propertyList(
            from: data,
            format: nil
        )
        return try XCTUnwrap(propertyList as? [String: Any])
    }
}

/// iOS ExternalAccessory構成テストのパス解決エラーです。
private enum IOSExternalAccessoryAdapterDiscoveryTestError: Error {
    /// テストファイル位置からリポジトリルートを特定できませんでした。
    case repositoryRootNotFound
}
#endif
