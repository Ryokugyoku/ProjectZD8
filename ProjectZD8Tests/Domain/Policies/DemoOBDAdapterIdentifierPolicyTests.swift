import XCTest
@testable import ProjectZD8

/// 製品内デモOBDアダプターの予約済みシステム識別子判定を検証します。
final class DemoOBDAdapterIdentifierPolicyTests: XCTestCase {
    /// USBおよびBluetoothの予約済みデモ識別子をすべてデモ扱いすることを検証します。
    ///
    /// 責務: 予約済み一覧および同一スキーム接頭辞の大小文字・空白付き表記を正しく判定できることを確認します。
    func testRecognizesReservedDemoSystemIdentifiers() {
        for identifier in DemoOBDAdapterIdentifierPolicy.allSystemIdentifiers {
            XCTAssertTrue(DemoOBDAdapterIdentifierPolicy.isDemoSystemIdentifier(identifier), identifier)
        }
        XCTAssertTrue(DemoOBDAdapterIdentifierPolicy.isDemoSystemIdentifier("  PROJECTZD8://DEMO-custom "))
        XCTAssertTrue(DemoOBDAdapterIdentifierPolicy.isDemoSystemIdentifier("projectzd8://demo-bluetooth-99"))
    }

    /// 実機シリアル・BLE UUID・空文字をデモ扱いしないことを検証します。
    ///
    /// 責務: 実機終端の識別子が誤ってデモ除外されないことを確認します。
    func testRejectsPhysicalAndEmptyIdentifiers() {
        XCTAssertFalse(DemoOBDAdapterIdentifierPolicy.isDemoSystemIdentifier(""))
        XCTAssertFalse(DemoOBDAdapterIdentifierPolicy.isDemoSystemIdentifier("/dev/cu.OBDLinkEX"))
        XCTAssertFalse(DemoOBDAdapterIdentifierPolicy.isDemoSystemIdentifier("6F1D2C3B-4A59-4E68-8D7C-0123456789AB"))
        XCTAssertFalse(DemoOBDAdapterIdentifierPolicy.isDemoSystemIdentifier("projectzd8://live-bluetooth"))
    }
}
