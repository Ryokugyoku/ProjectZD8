import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `OBDPollingPresetPreferenceUseCase` が保存ポートへ読み書きを委ねることを検証します。
@MainActor
final class OBDPollingPresetPreferenceUseCaseTests: XCTestCase {
    /// 読み出しは保存ポートの値をそのまま返します。
    ///
    /// 責務: 3つのプリセットそれぞれで `load()` がポートの値を返し、読み出し回数が1増えることを確認します。
    func testLoadReturnsPortValue() {
        for preset in OBDPollingPreset.allCases {
            let port = OBDPollingPresetPreferencePortFake(initial: preset)
            let useCase = OBDPollingPresetPreferenceUseCase(preferencePort: port)

            XCTAssertEqual(useCase.load(), preset)
            XCTAssertEqual(port.loadCount, 1)
        }
    }

    /// 保存は選択された値を1回だけポートへ渡します。
    ///
    /// 責務: `save(_:)` が値を変えずに1回保存することと、保存後の読み出しに反映されることを確認します。
    func testSaveDelegatesOnceToPort() {
        for preset in OBDPollingPreset.allCases {
            let port = OBDPollingPresetPreferencePortFake()
            let useCase = OBDPollingPresetPreferenceUseCase(preferencePort: port)

            useCase.save(preset)

            XCTAssertEqual(port.saved, [preset])
            XCTAssertEqual(useCase.load(), preset)
        }
    }

    /// 読み出しだけでは保存や削除を行いません。
    ///
    /// 責務: `load()` が副作用で保存や削除を実行しないことを確認します。
    func testLoadDoesNotSaveOrRemove() {
        let port = OBDPollingPresetPreferencePortFake(initial: .comprehensive)

        _ = OBDPollingPresetPreferenceUseCase(preferencePort: port).load()

        XCTAssertEqual(port.saved, [])
        XCTAssertEqual(port.removeCount, 0)
    }
}
