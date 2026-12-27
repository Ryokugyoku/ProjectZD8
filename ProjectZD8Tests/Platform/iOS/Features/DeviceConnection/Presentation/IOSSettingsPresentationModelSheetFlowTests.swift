#if os(iOS)
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// iOS設定シートの開閉・起点管理・プライマリー確定時の自動閉鎖フローを検証します。
@MainActor
final class IOSSettingsPresentationModelSheetFlowTests: XCTestCase {
    /// ホーム起点で開いた設定シートからプライマリーを確定すると設定シートまで自動で閉じることを検証します。
    ///
    /// 責務: `.settingsOpened(.homeAdapterSetup)` から `.primary` 確定で保存・選択終了・設定シート閉鎖まで完了することを確認します。
    func testHomeAdapterSetupOriginClosesSettingsWhenPrimaryConfirmed() {
        let primary = makeAdapter(id: "primary", name: "Primary")
        let preferencePort = SheetFlowPreferencePortFake()
        let model = makeModel(
            discoveryPort: ControlledSheetFlowDiscoveryPortFake(),
            preferencePort: preferencePort
        )

        model.send(.settingsOpened(.homeAdapterSetup))
        XCTAssertTrue(model.state.isSettingsPresented)
        XCTAssertEqual(model.state.settingsPresentationOrigin, .homeAdapterSetup)
        XCTAssertEqual(model.state.adapterAttentionSequence, 1)
        XCTAssertTrue(model.state.hasPendingAdapterAttention)

        model.send(.adapterSelectionRequested(.primary))
        model.send(.adapterCandidateSelected(primary))
        model.send(.inspectedAdapterConfirmed)

        XCTAssertEqual(model.state.selectedAdapters[.primary], primary)
        XCTAssertEqual(preferencePort.savedPreference, DefaultAdapterPreference(adapter: primary))
        XCTAssertEqual(model.state.defaultAdapterPreference, DefaultAdapterPreference(adapter: primary))
        XCTAssertNil(model.state.presentedAdapterSlot)
        XCTAssertNil(model.state.inspectedAdapter)
        XCTAssertFalse(model.state.isSettingsPresented)
        XCTAssertNil(model.state.settingsPresentationOrigin)
    }

    /// 歯車ボタンなど手動起点で開いた設定シートはプライマリー確定後も開いたまま維持されることを検証します。
    ///
    /// 責務: `.settingsOpened(.manual)` 時の `.primary` 確定が選択シートだけを閉じ、他設定を続けられることを確認します。
    func testManualOriginKeepsSettingsOpenWhenPrimaryConfirmed() {
        let primary = makeAdapter(id: "primary", name: "Primary")
        let preferencePort = SheetFlowPreferencePortFake()
        let model = makeModel(
            discoveryPort: ControlledSheetFlowDiscoveryPortFake(),
            preferencePort: preferencePort
        )

        model.send(.settingsOpened(.manual))
        XCTAssertTrue(model.state.isSettingsPresented)
        XCTAssertEqual(model.state.settingsPresentationOrigin, .manual)
        XCTAssertEqual(model.state.adapterAttentionSequence, 0)
        XCTAssertFalse(model.state.hasPendingAdapterAttention)

        model.send(.adapterSelectionRequested(.primary))
        model.send(.adapterCandidateSelected(primary))
        model.send(.inspectedAdapterConfirmed)

        XCTAssertEqual(model.state.selectedAdapters[.primary], primary)
        XCTAssertEqual(preferencePort.savedPreference, DefaultAdapterPreference(adapter: primary))
        XCTAssertNil(model.state.presentedAdapterSlot)
        XCTAssertNil(model.state.inspectedAdapter)
        XCTAssertTrue(model.state.isSettingsPresented)
        XCTAssertEqual(model.state.settingsPresentationOrigin, .manual)
    }

    /// ホーム起点でもセカンダリー確定時は設定シートを維持し、続くプライマリー確定時に自動で閉じることを検証します。
    ///
    /// 責務: 自動閉鎖条件が `.primary` 確定かつ `.homeAdapterSetup` 起点に厳密限定されることを確認します。
    func testHomeAdapterSetupOriginKeepsSettingsOpenOnSecondaryThenClosesOnPrimary() {
        let secondary = makeAdapter(id: "secondary", name: "Secondary")
        let primary = makeAdapter(id: "primary", name: "Primary")
        let model = makeModel(discoveryPort: ControlledSheetFlowDiscoveryPortFake())

        model.send(.settingsOpened(.homeAdapterSetup))
        model.send(.adapterSelectionRequested(.secondary))
        model.send(.adapterCandidateSelected(secondary))
        model.send(.inspectedAdapterConfirmed)

        XCTAssertEqual(model.state.selectedAdapters[.secondary], secondary)
        XCTAssertNil(model.state.presentedAdapterSlot)
        XCTAssertTrue(model.state.isSettingsPresented)
        XCTAssertEqual(model.state.settingsPresentationOrigin, .homeAdapterSetup)

        model.send(.adapterSelectionRequested(.primary))
        model.send(.adapterCandidateSelected(primary))
        model.send(.inspectedAdapterConfirmed)

        XCTAssertEqual(model.state.selectedAdapters[.primary], primary)
        XCTAssertFalse(model.state.isSettingsPresented)
        XCTAssertNil(model.state.settingsPresentationOrigin)
    }

    /// ホーム起点でプライマリー確定時に役割競合が発生した場合はどのシートも閉じず競合状態を維持することを検証します。
    ///
    /// 責務: 競合エラー時に設定シートの自動閉鎖や保存が誤発火しないことを確認します。
    func testHomeAdapterSetupOriginKeepsAllSheetsOpenOnAssignmentConflict() {
        let shared = makeAdapter(id: "shared", name: "Shared")
        let preferencePort = SheetFlowPreferencePortFake()
        var initialState = IOSSettingsState()
        initialState.selectedAdapters[.secondary] = shared
        let model = makeModel(
            state: initialState,
            discoveryPort: ControlledSheetFlowDiscoveryPortFake(),
            preferencePort: preferencePort
        )

        model.send(.settingsOpened(.homeAdapterSetup))
        model.send(.adapterSelectionRequested(.primary))
        model.send(.adapterCandidateSelected(shared))
        model.send(.inspectedAdapterConfirmed)

        XCTAssertTrue(model.state.hasAdapterAssignmentConflict)
        XCTAssertNil(model.state.selectedAdapters[.primary])
        XCTAssertNil(preferencePort.savedPreference)
        XCTAssertEqual(model.state.presentedAdapterSlot, .primary)
        XCTAssertEqual(model.state.inspectedAdapter, shared)
        XCTAssertTrue(model.state.isSettingsPresented)
        XCTAssertEqual(model.state.settingsPresentationOrigin, .homeAdapterSetup)
    }

    /// ホーム起点で開いた設定シートを確定せずに閉じると次回の手動起動に起点が残留しないことを検証します。
    ///
    /// 責務: `.settingsDismissed` が `settingsPresentationOrigin` を必ず `nil` へ戻すことを確認します。
    func testSettingsDismissedResetsOriginBeforeNextManualOpen() {
        let primary = makeAdapter(id: "primary", name: "Primary")
        let model = makeModel(discoveryPort: ControlledSheetFlowDiscoveryPortFake())

        model.send(.settingsOpened(.homeAdapterSetup))
        model.send(.settingsDismissed)

        XCTAssertFalse(model.state.isSettingsPresented)
        XCTAssertNil(model.state.settingsPresentationOrigin)

        model.send(.settingsOpened(.manual))
        model.send(.adapterSelectionRequested(.primary))
        model.send(.adapterCandidateSelected(primary))
        model.send(.inspectedAdapterConfirmed)

        XCTAssertTrue(model.state.isSettingsPresented)
        XCTAssertEqual(model.state.settingsPresentationOrigin, .manual)
    }

    /// 候補選択中に親の設定シートが閉じられた場合は進行中探索を停止し選択状態も一括クリアすることを検証します。
    ///
    /// 責務: `.settingsDismissed` 受信時に `presentedAdapterSlot` / `inspectedAdapter` が残っていれば `closeAdapterSelection()` が走ることを確認します。
    func testSettingsDismissedWhileSelectingCancelsInflightDiscovery() async {
        let candidate = makeAdapter(id: "candidate", name: "Candidate")
        let discoveryPort = ControlledSheetFlowDiscoveryPortFake()
        let model = makeModel(discoveryPort: discoveryPort)

        model.send(.settingsOpened(.homeAdapterSetup))
        model.send(.adapterSelectionRequested(.primary))
        await waitForRequestCount(1, in: discoveryPort)
        model.send(.adapterCandidateSelected(candidate))
        model.state.hasAdapterAssignmentConflict = true

        model.send(.settingsDismissed)
        await waitForCancelledCount(1, in: discoveryPort)

        XCTAssertFalse(model.state.isSettingsPresented)
        XCTAssertNil(model.state.settingsPresentationOrigin)
        XCTAssertNil(model.state.presentedAdapterSlot)
        XCTAssertNil(model.state.inspectedAdapter)
        XCTAssertFalse(model.state.hasAdapterAssignmentConflict)
        XCTAssertEqual(discoveryPort.cancelledRequestIndices, [0])
    }

    /// 候補選択を開いていない状態での設定シート閉鎖は探索停止を伴わず提示状態だけを閉じることを検証します。
    ///
    /// 責務: `.settingsDismissed` が選択状態不在時に安全にシート状態のみリセットすることを確認します。
    func testSettingsDismissedWhileIdleOnlyClearsSheetPresentation() {
        let discoveryPort = ControlledSheetFlowDiscoveryPortFake()
        let model = makeModel(discoveryPort: discoveryPort)

        model.send(.settingsOpened(.manual))
        model.send(.settingsDismissed)

        XCTAssertFalse(model.state.isSettingsPresented)
        XCTAssertNil(model.state.settingsPresentationOrigin)
        XCTAssertTrue(discoveryPort.cancelledRequestIndices.isEmpty)
    }

    /// サインアウト初期化で表示中の設定シートと起点状態も初期値へ戻ることを検証します。
    ///
    /// 責務: `resetForSignOut()` が `isSettingsPresented` と `settingsPresentationOrigin` を残留させないことを確認します。
    func testResetForSignOutClearsSettingsPresentationAndOrigin() {
        let model = makeModel(discoveryPort: ControlledSheetFlowDiscoveryPortFake())

        model.send(.settingsOpened(.homeAdapterSetup))
        model.resetForSignOut()

        XCTAssertEqual(model.state, IOSSettingsState())
        XCTAssertFalse(model.state.isSettingsPresented)
        XCTAssertNil(model.state.settingsPresentationOrigin)
    }

    /// 設定画面表示通知は設定シートの提示状態や起点を意図せず変更しないことを検証します。
    ///
    /// 責務: `.settingsAppeared` 受信時も開いている設定シートの状態が保持されることを確認します。
    func testSettingsAppearedDoesNotDismissOpenSheet() {
        let model = makeModel(discoveryPort: ControlledSheetFlowDiscoveryPortFake())

        model.send(.settingsOpened(.manual))
        model.send(.settingsAppeared)

        XCTAssertTrue(model.state.isSettingsPresented)
        XCTAssertEqual(model.state.settingsPresentationOrigin, .manual)
    }

    /// テスト対象モデルを生成します。
    ///
    /// 責務: シートフロー検証用のiOS設定プレゼンテーションモデルを構築します。
    private func makeModel(
        state: IOSSettingsState = IOSSettingsState(),
        discoveryPort: ControlledSheetFlowDiscoveryPortFake,
        preferencePort: SheetFlowPreferencePortFake = SheetFlowPreferencePortFake()
    ) -> IOSSettingsPresentationModel {
        IOSSettingsPresentationModel(
            state: state,
            latestDiscovery: LatestAdapterDiscoveryUseCase(
                discoverAdapters: DiscoverAdaptersUseCase(discoveryPort: discoveryPort)
            ),
            defaultAdapterPreference: DefaultAdapterPreferenceUseCase(
                preferencePort: preferencePort
            )
        )
    }

    /// テスト用Bluetooth候補を生成します。
    ///
    /// 責務: 指定IDと表示名のBLE候補を構築します。
    private func makeAdapter(id: String, name: String) -> DiscoveredAdapter {
        DiscoveredAdapter(
            id: id,
            transportMode: .bluetooth,
            displayName: name,
            systemIdentifier: id,
            isConnected: true
        )
    }

    /// 指定件数の探索要求が届くまで待機します。
    ///
    /// 責務: 非同期タスクが探索ポートへ到達するまで決定的回数だけ待機します。
    private func waitForRequestCount(
        _ count: Int,
        in port: ControlledSheetFlowDiscoveryPortFake
    ) async {
        for _ in 0..<40 where port.requestCount < count {
            await Task.yield()
        }
        XCTAssertEqual(port.requestCount, count)
    }

    /// 指定件数の探索キャンセルが記録されるまで待機します。
    ///
    /// 責務: キャンセルハンドラ内のMainActor記録が完了するまで決定的回数だけ待機します。
    private func waitForCancelledCount(
        _ count: Int,
        in port: ControlledSheetFlowDiscoveryPortFake
    ) async {
        for _ in 0..<40 where port.cancelledRequestIndices.count < count {
            await Task.yield()
        }
        XCTAssertEqual(port.cancelledRequestIndices.count, count)
    }
}

/// キャンセル検知が可能なシートフロー検証用iOS探索Fakeです。
@MainActor
private final class ControlledSheetFlowDiscoveryPortFake: AdapterDiscoveryPort {
    /// 保留中の継続一覧です。
    private var continuations: [CheckedContinuation<[DiscoveredAdapter], Never>?] = []

    /// キャンセルされた要求番号一覧です。
    private(set) var cancelledRequestIndices: [Int] = []

    /// 受け付けた探索要求総数です。
    var requestCount: Int { continuations.count }

    /// 探索要求を保留し、キャンセル時にインデックスを記録します。
    ///
    /// 責務: 設定シート閉鎖時の探索キャンセル動作を観測可能にします。
    func discoverAdapters(for mode: AdapterTransportMode) async throws -> [DiscoveredAdapter] {
        let index = continuations.count
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                continuations.append(continuation)
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelledRequestIndices.append(index)
                guard let self, index < self.continuations.count, let continuation = self.continuations[index] else {
                    return
                }
                self.continuations[index] = nil
                continuation.resume(returning: [])
            }
        }
    }
}

/// 既定アダプター設定を保持するシートフロー検証用Fakeです。
private final class SheetFlowPreferencePortFake: DefaultAdapterPreferencePort {
    /// 最後に保存された設定です。
    private(set) var savedPreference: DefaultAdapterPreference?

    /// 保存済み設定がない初期状態として `nil` を返します。
    ///
    /// 責務: 初回設定フロー再現のため既定設定未登録で応答します。
    func load() -> DefaultAdapterPreference? {
        nil
    }

    /// 保存された設定を記録します。
    ///
    /// 責務: プライマリー確定時の保存呼出しを観測可能にします。
    func save(_ preference: DefaultAdapterPreference) {
        savedPreference = preference
    }
}
#endif
