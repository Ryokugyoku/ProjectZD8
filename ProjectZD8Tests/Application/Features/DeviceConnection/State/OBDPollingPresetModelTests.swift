import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `OBDPollingPresetModel` の初期表示と、選択による保存・再読込・外部更新の再同期を検証します。
@MainActor
final class OBDPollingPresetModelTests: XCTestCase {
    /// 初期の section は保存済みの値の選択状態です。
    ///
    /// 責務: 3つの保存値それぞれで、生成直後の `section.selectedPreset` が保存値になり保存が起きないことを確認します。
    func testInitialSectionReflectsStoredValue() {
        for preset in OBDPollingPreset.allCases {
            let port = OBDPollingPresetPreferencePortFake(initial: preset)

            let model = makeModel(port: port)

            XCTAssertEqual(model.section.selectedPreset, preset)
            XCTAssertEqual(port.saved, [], "生成だけでは保存しない")
            XCTAssertEqual(port.loadCount, 1)
        }
    }

    /// 選択すると保存後に再読込し、section が保存境界の値へ更新されます。
    ///
    /// 責務: 3つの選択肢それぞれで `send(.presetSelected)` が保存と再読込を行い表示を更新することを確認します。
    func testSelectingSavesAndReloadsSection() {
        for preset in OBDPollingPreset.allCases {
            let port = OBDPollingPresetPreferencePortFake(initial: .balanced)
            let model = makeModel(port: port)

            model.send(.presetSelected(preset))

            XCTAssertEqual(port.saved, [preset])
            XCTAssertEqual(port.loadCount, 2)
            XCTAssertEqual(model.section.selectedPreset, preset)
        }
    }

    /// 保存境界が保存内容を反映しない場合でも、表示は再読込した値のみを採用します。
    ///
    /// 責務: `presetSelected` が引数ではなく `preference.load()` の戻り値を `section` へ反映することを確認します。
    func testPresetSelectedUsesReloadedValueFromPort() {
        let port = SaveIgnoringOBDPollingPresetPortStub(fixedLoadValue: .fast)
        let model = OBDPollingPresetModel(preference: OBDPollingPresetPreferenceUseCase(preferencePort: port))

        model.send(.presetSelected(.comprehensive))

        XCTAssertEqual(port.saved, [.comprehensive])
        XCTAssertEqual(port.loadCount, 2)
        XCTAssertEqual(model.section.selectedPreset, .fast)
    }

    /// 続けて選ぶと、保存は選んだ順で、表示は最後の選択です。
    ///
    /// 責務: 連続した選択の保存順と最終表示を確認します。
    func testConsecutiveSelectionsKeepOrderAndLastWins() {
        let port = OBDPollingPresetPreferencePortFake()
        let model = makeModel(port: port)

        model.send(.presetSelected(.fast))
        model.send(.presetSelected(.comprehensive))

        XCTAssertEqual(port.saved, [.fast, .comprehensive])
        XCTAssertEqual(model.section.selectedPreset, .comprehensive)
    }

    /// 保存先が消去された後に `.reloadPreference` を送ると表示上の選択が既定の `.balanced` へ戻ることを検証します。
    ///
    /// 責務: 外部の `remove()` 後に `section.selectedPreset` が `.balanced` へ再同期されることを確認します。
    func testReloadPreferenceResetsSectionAfterPortRemoval() {
        let port = OBDPollingPresetPreferencePortFake(initial: .comprehensive)
        let model = makeModel(port: port)
        XCTAssertEqual(model.section.selectedPreset, .comprehensive)

        port.remove()
        model.send(.reloadPreference)

        XCTAssertEqual(port.loadCount, 2)
        XCTAssertEqual(model.section.selectedPreset, .balanced)
    }

    /// 保存先が外部で書き換わった後に `.reloadPreference` を送ると最新の保存値へ同期することを検証します。
    ///
    /// 責務: `.reloadPreference` が保存境界から再読込して `section` を更新することを確認します。
    func testReloadPreferenceReflectsExternalPortUpdate() {
        let port = OBDPollingPresetPreferencePortFake(initial: .fast)
        let model = makeModel(port: port)
        port.save(.comprehensive)
        XCTAssertEqual(model.section.selectedPreset, .fast)

        model.send(.reloadPreference)

        XCTAssertEqual(port.loadCount, 2)
        XCTAssertEqual(model.section.selectedPreset, .comprehensive)
    }

    /// 保存ポートを使うモデルを生成します。
    ///
    /// 責務: テスト用のモデルを組み立てます。
    /// - Parameter port: 保存ポートのフェイク。
    /// - Returns: モデル。
    private func makeModel(port: OBDPollingPresetPreferencePortFake) -> OBDPollingPresetModel {
        OBDPollingPresetModel(preference: OBDPollingPresetPreferenceUseCase(preferencePort: port))
    }
}

/// 保存を受け取っても読込値を固定で返すテスト用ポートです。
nonisolated private final class SaveIgnoringOBDPollingPresetPortStub: OBDPollingPresetPreferencePort, @unchecked Sendable {
    /// 記録保護用のロックです。
    private let lock = NSLock()
    /// 常に返す読込値です。
    private let fixedLoadValue: OBDPollingPreset
    /// 保存を受け取った履歴です。
    private var savedValues: [OBDPollingPreset] = []
    /// 読み出し回数です。
    private var storedLoadCount = 0

    /// 固定の読込値を指定して生成します。
    ///
    /// 責務: 保存結果を反映しない保存境界のスタブを初期化します。
    /// - Parameter fixedLoadValue: `load()` が常に返す値。
    init(fixedLoadValue: OBDPollingPreset) {
        self.fixedLoadValue = fixedLoadValue
    }

    /// 保存要求を受けたプリセット一覧です。
    var saved: [OBDPollingPreset] {
        lock.withLock { savedValues }
    }

    /// 読み出し回数です。
    var loadCount: Int {
        lock.withLock { storedLoadCount }
    }

    /// 固定の読込値を返します。
    ///
    /// 責務: 読み出し回数を記録し、固定値を返します。
    /// - Returns: 初期化時に指定した固定値。
    func load() -> OBDPollingPreset {
        lock.withLock {
            storedLoadCount += 1
            return fixedLoadValue
        }
    }

    /// 保存要求だけを記録します。
    ///
    /// 責務: 保存引数を記録し、読込値は変更しません。
    /// - Parameter preset: 保存要求されたプリセット。
    func save(_ preset: OBDPollingPreset) {
        lock.withLock {
            savedValues.append(preset)
        }
    }

    /// 何もしません。
    ///
    /// 責務: 削除境界を満たします。
    func remove() {}
}
