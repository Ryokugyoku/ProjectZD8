import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `AdapterLinkTransportSelectionPolicy` が、リンクが `ready` で同じ BLE または Classic アダプターを対象にしている時だけ常駐リンクを選ぶことを検証します。
final class AdapterLinkTransportSelectionPolicyTests: XCTestCase {
    /// 検証対象の方針です。
    private let policy = AdapterLinkTransportSelectionPolicy()

    /// 常駐リンクの BLE 接続対象です。
    private static let target = UUID(uuidString: "6F1D2C3B-0000-4000-8000-00000000000A")!

    /// 常駐リンクの Classic 接続対象です。
    private static let classicTarget = "external-accessory:obdlink-mx-plus"

    /// `ready` 以外の全リンク状態です。
    private static let nonReadyStates: [AdapterLinkState] = [
        .idle, .awaitingPeripheral, .connecting, .discovering,
        .disconnected(.peripheralDisconnected(errorDescription: nil)), .disconnected(.retryLimitExceeded),
    ]

    /// 終端を作ります。
    ///
    /// 責務: 指定の方式と識別子の終端を返します。
    /// - Parameters:
    ///   - identifier: システム識別子。
    ///   - transport: 通信方式。
    /// - Returns: 接続終端。
    private func endpoint(_ identifier: String, transport: OBDConnectionEndpoint.Transport = .bluetoothLowEnergy) -> OBDConnectionEndpoint {
        OBDConnectionEndpoint(transport: transport, systemIdentifier: identifier, displayName: "Adapter")
    }

    /// リンクが `ready` で、BLE 終端が同じアダプター(UUID の大文字小文字は問わない)なら常駐リンクを使います。
    ///
    /// 責務: 大文字・小文字の UUID 表記の両方で `true` になることを確認します。
    func testReadyLinkForSameAdapterUsesResidentLink() {
        for identifier in [Self.target.uuidString.uppercased(), Self.target.uuidString.lowercased()] {
            XCTAssertTrue(
                policy.usesResidentLink(for: endpoint(identifier), linkTargetSystemIdentifier: Self.target.uuidString, linkState: .ready),
                identifier
            )
        }
    }

    /// リンクが `ready` で、Classic 終端が同じ識別子(前後空白を除く)なら常駐リンクを使います。
    ///
    /// 責務: Bluetooth Classic での一致・不一致・空白・非 `ready` の各境界を確認します。
    func testReadyLinkForSameClassicAdapterUsesResidentLink() {
        let classic = endpoint(Self.classicTarget, transport: .bluetoothClassic)
        XCTAssertTrue(policy.usesResidentLink(for: classic, linkTargetSystemIdentifier: Self.classicTarget, linkState: .ready))
        XCTAssertTrue(
            policy.usesResidentLink(
                for: endpoint("  \(Self.classicTarget)  ", transport: .bluetoothClassic),
                linkTargetSystemIdentifier: Self.classicTarget,
                linkState: .ready
            )
        )
        XCTAssertTrue(
            policy.usesResidentLink(
                for: classic,
                linkTargetSystemIdentifier: "  \(Self.classicTarget)  ",
                linkState: .ready
            )
        )
        XCTAssertFalse(policy.usesResidentLink(for: classic, linkTargetSystemIdentifier: "external-accessory:other", linkState: .ready))
        XCTAssertFalse(policy.usesResidentLink(for: classic, linkTargetSystemIdentifier: "   ", linkState: .ready))
        XCTAssertFalse(
            policy.usesResidentLink(
                for: endpoint("   ", transport: .bluetoothClassic),
                linkTargetSystemIdentifier: Self.classicTarget,
                linkState: .ready
            )
        )
        XCTAssertFalse(policy.usesResidentLink(for: classic, linkTargetSystemIdentifier: nil, linkState: .ready))
        for state in Self.nonReadyStates {
            XCTAssertFalse(policy.usesResidentLink(for: classic, linkTargetSystemIdentifier: Self.classicTarget, linkState: state), "\(state)")
        }
    }

    /// リンクが `ready` でなければフォールバックします。
    ///
    /// 責務: `ready` 以外の全状態で `false` になることを確認します。
    func testNonReadyLinkFallsBack() {
        for state in Self.nonReadyStates {
            XCTAssertFalse(
                policy.usesResidentLink(for: endpoint(Self.target.uuidString), linkTargetSystemIdentifier: Self.target.uuidString, linkState: state),
                "\(state)"
            )
        }
    }

    /// 別のアダプター・リンクの接続対象なし・UUID でない識別子ならフォールバックします。
    ///
    /// 責務: 対象の不一致と保持なしの各場合で `false` になることを確認します。
    func testOtherAdapterOrNoTargetFallsBack() {
        let other = endpoint("6F1D2C3B-0000-4000-8000-00000000000B")
        XCTAssertFalse(policy.usesResidentLink(for: other, linkTargetSystemIdentifier: Self.target.uuidString, linkState: .ready))
        XCTAssertFalse(policy.usesResidentLink(for: endpoint(Self.target.uuidString), linkTargetSystemIdentifier: nil, linkState: .ready))
        XCTAssertFalse(policy.usesResidentLink(for: endpoint("not-a-uuid"), linkTargetSystemIdentifier: Self.target.uuidString, linkState: .ready))
        XCTAssertFalse(policy.usesResidentLink(for: endpoint(""), linkTargetSystemIdentifier: Self.target.uuidString, linkState: .ready))
    }

    /// シリアル終端および方式違いの終端は、識別子が同じでもフォールバックします。
    ///
    /// 責務: `.serial` と BLE/Classic 方式不一致での `false` を確認します。
    func testSerialOrMismatchedTransportFallsBack() {
        let serial = endpoint(Self.target.uuidString, transport: .serial)
        XCTAssertFalse(policy.usesResidentLink(for: serial, linkTargetSystemIdentifier: Self.target.uuidString, linkState: .ready))
        let bleWithClassicTarget = endpoint(Self.classicTarget, transport: .bluetoothLowEnergy)
        XCTAssertFalse(policy.usesResidentLink(for: bleWithClassicTarget, linkTargetSystemIdentifier: Self.classicTarget, linkState: .ready))
    }

    /// 常駐リンクを使える時は、常駐リンクだけを使うべきかどうかにかかわらず常駐リンクを選びます。
    ///
    /// 責務: BLE と Classic の双方で `requiresResidentLink` の両方の値において `.residentLink` になることを確認します。
    func testSelectionUsesResidentLinkWhenUsable() {
        for requires in [true, false] {
            let bleSelection = policy.selection(
                for: endpoint(Self.target.uuidString),
                linkTargetSystemIdentifier: Self.target.uuidString,
                linkState: .ready,
                requiresResidentLink: requires
            )
            XCTAssertEqual(bleSelection, .residentLink, "ble \(requires)")

            let classicSelection = policy.selection(
                for: endpoint(Self.classicTarget, transport: .bluetoothClassic),
                linkTargetSystemIdentifier: Self.classicTarget,
                linkState: .ready,
                requiresResidentLink: requires
            )
            XCTAssertEqual(classicSelection, .residentLink, "classic \(requires)")
        }
    }

    /// 常駐リンクだけを使うべき BLE / Classic 終端で、常駐リンクを使えない時は接続しません(自前の接続へ落ちません)。
    ///
    /// 責務: リンクが `ready` でない全状態・接続対象なし・別アダプター・不正識別子のすべてで `.residentLinkUnavailable` になることを確認します。
    func testSelectionRefusesFallbackWhenResidentLinkRequiredButUnusable() {
        let bleTarget = endpoint(Self.target.uuidString)
        let classicTargetEndpoint = endpoint(Self.classicTarget, transport: .bluetoothClassic)
        for state in Self.nonReadyStates {
            XCTAssertEqual(
                policy.selection(for: bleTarget, linkTargetSystemIdentifier: Self.target.uuidString, linkState: state, requiresResidentLink: true),
                .residentLinkUnavailable,
                "ble \(state)"
            )
            XCTAssertEqual(
                policy.selection(for: classicTargetEndpoint, linkTargetSystemIdentifier: Self.classicTarget, linkState: state, requiresResidentLink: true),
                .residentLinkUnavailable,
                "classic \(state)"
            )
        }
        let unusable: [(OBDConnectionEndpoint, String?)] = [
            (bleTarget, nil),
            (endpoint("6F1D2C3B-0000-4000-8000-00000000000B"), Self.target.uuidString),
            (endpoint("not-a-uuid"), Self.target.uuidString),
            (classicTargetEndpoint, nil),
            (endpoint("external-accessory:other", transport: .bluetoothClassic), Self.classicTarget)
        ]
        for (candidate, linkTarget) in unusable {
            let selection = policy.selection(
                for: candidate,
                linkTargetSystemIdentifier: linkTarget,
                linkState: .ready,
                requiresResidentLink: true
            )
            XCTAssertEqual(selection, .residentLinkUnavailable, "\(candidate.systemIdentifier)")
        }
    }

    /// 常駐リンクだけを使うべきでない時(手動接続など)は、常駐リンクを使えなければ従来どおり自前の接続です。
    ///
    /// 責務: BLE と Classic の双方で `ready` でない・接続対象なしの時に `.fallback` になることを確認します。
    func testSelectionFallsBackWhenResidentLinkNotRequired() {
        let bleTarget = endpoint(Self.target.uuidString)
        let classicEndpoint = endpoint(Self.classicTarget, transport: .bluetoothClassic)
        for state in Self.nonReadyStates {
            XCTAssertEqual(
                policy.selection(for: bleTarget, linkTargetSystemIdentifier: Self.target.uuidString, linkState: state, requiresResidentLink: false),
                .fallback,
                "ble \(state)"
            )
            XCTAssertEqual(
                policy.selection(for: classicEndpoint, linkTargetSystemIdentifier: Self.classicTarget, linkState: state, requiresResidentLink: false),
                .fallback,
                "classic \(state)"
            )
        }
        XCTAssertEqual(
            policy.selection(for: bleTarget, linkTargetSystemIdentifier: nil, linkState: .ready, requiresResidentLink: false),
            .fallback
        )
        XCTAssertEqual(
            policy.selection(for: classicEndpoint, linkTargetSystemIdentifier: nil, linkState: .ready, requiresResidentLink: false),
            .fallback
        )
    }

    /// シリアルの終端は、常駐リンクだけを使うべき時でも従来どおり自前の接続です。
    ///
    /// 責務: `.serial` の終端で `requiresResidentLink` の両方の値で `.fallback` になることを確認します。
    func testSelectionFallsBackForSerialEndpoint() {
        for requires in [true, false] {
            let candidate = endpoint(Self.target.uuidString, transport: .serial)
            let selection = policy.selection(
                for: candidate,
                linkTargetSystemIdentifier: Self.target.uuidString,
                linkState: .ready,
                requiresResidentLink: requires
            )
            XCTAssertEqual(selection, .fallback, "\(requires)")
        }
    }
}
