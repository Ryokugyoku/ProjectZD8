import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 本番の取得証拠契約versionを検証します。
final class ProductionConnectionSessionAcquisitionConfigurationTests: XCTestCase {
    /// polling policy契約versionは応答駆動の周回番号を表す2です。
    ///
    /// 責務: 本番構成のpolling policy versionが2であることを確認します。
    func testPollingPolicyVersionIsTwo() {
        XCTAssertEqual(ProductionConnectionSessionAcquisitionConfiguration.phase4G.pollingPolicyVersion, 2)
    }

    /// phase5契約のpolling policy versionは3であり、旧version 2と3の双方を互換対象に含みます。
    ///
    /// 責務: 拡張PID対応後のphase5契約と互換version集合 `[2, 3]` を確認します。
    func testPhase5PollingPolicyVersionIsThreeAndSupportsV2AndV3() {
        XCTAssertEqual(ProductionConnectionSessionAcquisitionConfiguration.phase5.pollingPolicyVersion, 3)
        XCTAssertEqual(
            ProductionConnectionSessionAcquisitionConfiguration.supportedContractVersions.pollingPolicyVersions,
            [2, 3]
        )
    }
}
