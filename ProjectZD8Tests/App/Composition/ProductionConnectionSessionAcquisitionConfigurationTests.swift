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

    /// phase5契約のpolling policy versionは3、phase6契約は4であり、互換version集合は `[2, 3, 4]` です。
    ///
    /// 責務: 拡張PID対応後のphase5契約・phase6契約と互換version集合 `[2, 3, 4]` を確認します。
    func testPhase5AndPhase6PollingPolicyVersionsAndSupportedVersions() {
        XCTAssertEqual(ProductionConnectionSessionAcquisitionConfiguration.phase5.pollingPolicyVersion, 3)
        XCTAssertEqual(ProductionConnectionSessionAcquisitionConfiguration.phase6.pollingPolicyVersion, 4)
        XCTAssertEqual(
            ProductionConnectionSessionAcquisitionConfiguration.supportedContractVersions.pollingPolicyVersions,
            [2, 3, 4]
        )
    }
}
