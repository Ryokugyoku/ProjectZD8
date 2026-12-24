import Foundation
import XCTest
@testable import ProjectZD8

/// `OSLogPublicPIDMasterSyncDiagnosticsAdapter` が `PublicPIDMasterSyncDiagnosticsPort` 契約を満たし、例外やクラッシュなくログ出力することを検証します。
@MainActor
final class OSLogPublicPIDMasterSyncDiagnosticsAdapterTests: XCTestCase {
    private struct StubPersistenceError: Error {}

    /// 同期状態書込み失敗時に `syncStatePersistenceFailed` が通常エラー・`NSError` を安全に処理できることを検証します。
    ///
    /// 責務: アダプターの `PublicPIDMasterSyncDiagnosticsPort` 準拠および実 `Logger` 出力の非投下完了を確認します。
    func testLogsPersistenceFailureForSwiftAndNSErrorWithoutThrowing() {
        let adapter: any PublicPIDMasterSyncDiagnosticsPort = OSLogPublicPIDMasterSyncDiagnosticsAdapter()
        let nsError = NSError(domain: "ProjectZD8.PublicPIDMasterTest", code: 42, userInfo: nil)

        adapter.syncStatePersistenceFailed(vehicleModelCode: "ZD8", error: StubPersistenceError())
        adapter.syncStatePersistenceFailed(vehicleModelCode: "ZN8", error: nsError)

        XCTAssertTrue(adapter is OSLogPublicPIDMasterSyncDiagnosticsAdapter)
    }
}
