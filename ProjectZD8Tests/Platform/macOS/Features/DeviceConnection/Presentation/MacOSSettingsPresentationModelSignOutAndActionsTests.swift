#if os(macOS)
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// macOS設定プレゼンテーションモデルのサインアウト初期化および分割されたアクション分岐を検証します。
@MainActor
final class MacOSSettingsPresentationModelSignOutAndActionsTests: XCTestCase {
    /// サインアウト初期化で進行中探索を停止し、削除済み既定設定を再読込せず全表示状態を初期化することを検証します。
    ///
    /// 責務: `resetForSignOut()` が選択状態・接続方式・注目要求・モーダル・競合状態を初期値へ戻すことを確認します。
    func testResetForSignOutClearsStateAndCancelsInflightDiscoveryWhenPreferenceDeleted() async {
        let primary = makeAdapter(id: "primary", name: "Primary", mode: .bluetooth)
        let secondary = makeAdapter(id: "secondary", name: "Secondary", mode: .usb)
        let discoveryPort = ControlledSignOutMacOSDiscoveryPortFake()
        let preferencePort = MutableMacOSPreferencePortFake(
            loadedPreference: DefaultAdapterPreference(adapter: primary)
        )
        let model = makeModel(discoveryPort: discoveryPort, preferencePort: preferencePort)
        await waitForRequestCount(1, in: discoveryPort)
        discoveryPort.complete(at: 0, with: [primary])
        await waitForDiscovery(in: model)

        model.send(.adapterAttentionRequested)
        model.send(.adapterAttentionConsumed(1))
        model.send(.adapterAttentionRequested)
        model.send(.adapterSelectionRequested(.secondary))
        await waitForRequestCount(2, in: discoveryPort)
        model.send(.adapterCandidateSelected(secondary))
        model.state.selectedAdapters[.secondary] = secondary
        model.state.hasAdapterAssignmentConflict = true

        preferencePort.loadedPreference = nil
        model.resetForSignOut()
        discoveryPort.complete(at: 1, with: [secondary])
        await Task.yield()

        XCTAssertEqual(model.state, MacOSSettingsState())
        XCTAssertEqual(discoveryPort.cancelledRequestIndices, [1])
    }

    /// 端末設定が残存している場合のサインアウト初期化で保存済み方式と既定アダプターを再読込・再探索することを検証します。
    ///
    /// 責務: `resetForSignOut()` 内の `restoreDefaultAdapter()` が残存設定の接続方式で再探索することを確認します。
    func testResetForSignOutReloadsRemainingPreferenceAndStartsDiscovery() async {
        let saved = makeAdapter(id: "saved-ble", name: "Saved BLE", mode: .bluetooth)
        let discoveryPort = ControlledSignOutMacOSDiscoveryPortFake()
        let preferencePort = MutableMacOSPreferencePortFake(
            loadedPreference: DefaultAdapterPreference(adapter: saved)
        )
        let model = makeModel(discoveryPort: discoveryPort, preferencePort: preferencePort)
        await waitForRequestCount(1, in: discoveryPort)
        discoveryPort.complete(at: 0, with: [saved])
        await waitForDiscovery(in: model)

        model.send(.adapterTransportModeSelected(.usb))
        await waitForRequestCount(2, in: discoveryPort)
        discoveryPort.complete(at: 1, with: [])
        await waitForDiscovery(in: model)

        model.resetForSignOut()

        XCTAssertEqual(model.state.adapterTransportMode, .bluetooth)
        XCTAssertEqual(model.state.defaultAdapterPreference, DefaultAdapterPreference(adapter: saved))
        XCTAssertEqual(model.state.adapterDiscoveryStatus, .searching)
        await waitForRequestCount(3, in: discoveryPort)
        discoveryPort.complete(at: 2, with: [saved])
        await waitForDiscovery(in: model)
        XCTAssertEqual(model.state.selectedAdapters[.primary], saved)
    }

    /// 同じ接続方式の再選択では再探索を抑止し、異なる接続方式を選んだ時だけ再探索を開始することを検証します。
    ///
    /// 責務: `selectTransportMode(_:)` のガード条件が不要な重複探索を防ぐことを確認します。
    func testAdapterTransportModeSelectedOnlyRestartsDiscoveryWhenChanged() async {
        let discoveryPort = ControlledSignOutMacOSDiscoveryPortFake()
        let model = makeModel(discoveryPort: discoveryPort)

        model.send(.adapterTransportModeSelected(.usb))
        await Task.yield()
        XCTAssertEqual(discoveryPort.requestCount, 0)
        XCTAssertEqual(model.state.adapterDiscoveryStatus, .idle)

        model.send(.adapterTransportModeSelected(.bluetooth))
        await waitForRequestCount(1, in: discoveryPort)
        XCTAssertEqual(model.state.adapterTransportMode, .bluetooth)
        XCTAssertEqual(discoveryPort.requestedModes, [.bluetooth])
        XCTAssertEqual(model.state.adapterDiscoveryStatus, .searching)

        discoveryPort.complete(at: 0, with: [])
        await waitForDiscovery(in: model)
        model.send(.adapterTransportModeSelected(.bluetooth))
        await Task.yield()
        XCTAssertEqual(discoveryPort.requestCount, 1)
    }

    /// スロットまたは確認中候補が欠けている確定要求を安全に無視することを検証します。
    ///
    /// 責務: `confirmInspectedAdapter()` のガード条件が不完全な確定操作で保存やシート閉鎖を起こさないことを確認します。
    func testInspectedAdapterConfirmedIgnoresMissingSlotOrInspectedAdapter() {
        let adapter = makeAdapter(id: "a1", name: "A1")
        let preferencePort = MutableMacOSPreferencePortFake()

        var missingAdapterState = MacOSSettingsState()
        missingAdapterState.presentedAdapterSlot = .primary
        let missingAdapterModel = makeModel(
            state: missingAdapterState,
            discoveryPort: ControlledSignOutMacOSDiscoveryPortFake(),
            preferencePort: preferencePort
        )
        missingAdapterModel.send(.inspectedAdapterConfirmed)
        XCTAssertEqual(missingAdapterModel.state.presentedAdapterSlot, .primary)
        XCTAssertNil(preferencePort.savedPreference)
        XCTAssertTrue(missingAdapterModel.state.selectedAdapters.isEmpty)

        var missingSlotState = MacOSSettingsState()
        missingSlotState.inspectedAdapter = adapter
        let missingSlotModel = makeModel(
            state: missingSlotState,
            discoveryPort: ControlledSignOutMacOSDiscoveryPortFake(),
            preferencePort: preferencePort
        )
        missingSlotModel.send(.inspectedAdapterConfirmed)
        XCTAssertEqual(missingSlotModel.state.inspectedAdapter, adapter)
        XCTAssertNil(preferencePort.savedPreference)
        XCTAssertTrue(missingSlotModel.state.selectedAdapters.isEmpty)
    }

    /// 候補再選択と詳細閉鎖（スワイプ／辞退）で確認中候補と競合フラグだけを解除し候補一覧を維持することを検証します。
    ///
    /// 責務: `.adapterCandidateSelected`・`.adapterDetailsDismissed`・`.inspectedAdapterDeclined` が候補一覧を維持しつつ安全に詳細状態を閉じることを確認します。
    func testCandidateSelectedClearsConflictAndDetailsDismissedKeepsSlot() {
        let other = makeAdapter(id: "other", name: "Other")
        var state = MacOSSettingsState()
        state.presentedAdapterSlot = .secondary
        state.hasAdapterAssignmentConflict = true
        let model = makeModel(
            state: state,
            discoveryPort: ControlledSignOutMacOSDiscoveryPortFake()
        )

        model.send(.adapterCandidateSelected(other))
        XCTAssertEqual(model.state.inspectedAdapter, other)
        XCTAssertFalse(model.state.hasAdapterAssignmentConflict)
        XCTAssertEqual(model.state.presentedAdapterSlot, .secondary)

        model.state.hasAdapterAssignmentConflict = true
        model.send(.adapterDetailsDismissed)
        XCTAssertNil(model.state.inspectedAdapter)
        XCTAssertFalse(model.state.hasAdapterAssignmentConflict)
        XCTAssertEqual(model.state.presentedAdapterSlot, .secondary)

        model.send(.inspectedAdapterDeclined)
        model.send(.adapterDetailsDismissed)
        XCTAssertNil(model.state.inspectedAdapter)
        XCTAssertEqual(model.state.presentedAdapterSlot, .secondary)
    }

    /// 詳細シートの「設定しない」押下時は詳細表示だけ閉じ、候補一覧と進行中探索を維持したまま別候補を確定できることを検証します。
    ///
    /// 責務: `.inspectedAdapterDeclined` が `dismissInspectedAdapterDetails()` を通じて探索を継続し再選択を許可することを確認します。
    func testInspectedAdapterDeclinedKeepsSelectionSheetAndContinuesDiscovery() async {
        let first = makeAdapter(id: "c1", name: "C1")
        let second = makeAdapter(id: "c2", name: "C2")
        let discoveryPort = ControlledSignOutMacOSDiscoveryPortFake()
        let model = makeModel(discoveryPort: discoveryPort)

        model.send(.adapterSelectionRequested(.primary))
        await waitForRequestCount(1, in: discoveryPort)
        model.send(.adapterCandidateSelected(first))
        model.state.hasAdapterAssignmentConflict = true
        model.send(.inspectedAdapterDeclined)
        await Task.yield()

        XCTAssertTrue(discoveryPort.cancelledRequestIndices.isEmpty)
        XCTAssertEqual(model.state.presentedAdapterSlot, .primary)
        XCTAssertNil(model.state.inspectedAdapter)
        XCTAssertFalse(model.state.hasAdapterAssignmentConflict)
        XCTAssertEqual(model.state.adapterDiscoveryStatus, .searching)

        discoveryPort.complete(at: 0, with: [first, second])
        await waitForDiscovery(in: model)
        XCTAssertEqual(model.state.discoveredAdapters, [first, second])

        model.send(.adapterCandidateSelected(second))
        model.send(.inspectedAdapterConfirmed)
        XCTAssertEqual(model.state.selectedAdapters[.primary], second)
        XCTAssertNil(model.state.presentedAdapterSlot)
        XCTAssertNil(model.state.inspectedAdapter)
    }

    /// 候補一覧のキャンセル時のみ進行中探索を停止しモーダル関連状態をすべて閉じることを検証します。
    ///
    /// 責務: `.adapterSelectionCancelled` が `closeAdapterSelection()` を通じて探索をキャンセルすることを確認します。
    func testAdapterSelectionCancelledStopsDiscoveryAndClearsSelectionState() async {
        let candidate = makeAdapter(id: "c1", name: "C1")
        let discoveryPort = ControlledSignOutMacOSDiscoveryPortFake()
        let model = makeModel(discoveryPort: discoveryPort)

        model.send(.adapterSelectionRequested(.secondary))
        await waitForRequestCount(1, in: discoveryPort)
        model.send(.adapterCandidateSelected(candidate))
        model.state.hasAdapterAssignmentConflict = true
        model.send(.adapterSelectionCancelled)
        await waitForCancelledCount(1, in: discoveryPort)

        XCTAssertEqual(discoveryPort.cancelledRequestIndices, [0])
        XCTAssertNil(model.state.presentedAdapterSlot)
        XCTAssertNil(model.state.inspectedAdapter)
        XCTAssertFalse(model.state.hasAdapterAssignmentConflict)
    }

    /// 注目要求番号の境界（初期0・不一致番号・一致番号）で消費判定が正しく動作することを検証します。
    ///
    /// 責務: `consumeAdapterAttention` が現在の要求番号と厳密一致する場合だけ消費済みへ進めることを確認します。
    func testAdapterAttentionConsumedRespectsSequenceBoundaries() {
        let model = makeModel(discoveryPort: ControlledSignOutMacOSDiscoveryPortFake())

        model.send(.adapterAttentionConsumed(1))
        XCTAssertEqual(model.state.consumedAdapterAttentionSequence, 0)
        XCTAssertFalse(model.state.hasPendingAdapterAttention)

        model.send(.adapterAttentionRequested)
        model.send(.adapterAttentionConsumed(0))
        model.send(.adapterAttentionConsumed(2))
        XCTAssertEqual(model.state.consumedAdapterAttentionSequence, 0)
        XCTAssertTrue(model.state.hasPendingAdapterAttention)

        model.send(.adapterAttentionConsumed(1))
        XCTAssertEqual(model.state.consumedAdapterAttentionSequence, 1)
        XCTAssertFalse(model.state.hasPendingAdapterAttention)
    }

    /// テスト対象モデルを生成します。
    ///
    /// 責務: 制御可能Fakeを注入したmacOS設定プレゼンテーションモデルを構築します。
    private func makeModel(
        state: MacOSSettingsState = MacOSSettingsState(),
        discoveryPort: ControlledSignOutMacOSDiscoveryPortFake,
        preferencePort: MutableMacOSPreferencePortFake = MutableMacOSPreferencePortFake()
    ) -> MacOSSettingsPresentationModel {
        MacOSSettingsPresentationModel(
            state: state,
            latestDiscovery: LatestAdapterDiscoveryUseCase(
                discoverAdapters: DiscoverAdaptersUseCase(discoveryPort: discoveryPort)
            ),
            defaultAdapterPreference: DefaultAdapterPreferenceUseCase(
                preferencePort: preferencePort
            )
        )
    }

    /// テスト用アダプター候補を生成します。
    ///
    /// 責務: 指定ID・表示名・接続方式を持つ候補を返します。
    private func makeAdapter(
        id: String,
        name: String,
        mode: AdapterTransportMode = .usb
    ) -> DiscoveredAdapter {
        DiscoveredAdapter(
            id: id,
            transportMode: mode,
            displayName: name,
            systemIdentifier: id,
            isConnected: true
        )
    }

    /// 指定件数の探索要求が届くまで待機します。
    ///
    /// 責務: 非同期タスクが探索ポートへ到達するまで決定的回数だけ譲ります。
    private func waitForRequestCount(
        _ count: Int,
        in port: ControlledSignOutMacOSDiscoveryPortFake
    ) async {
        for _ in 0..<40 where port.requestCount < count {
            await Task.yield()
        }
        XCTAssertEqual(port.requestCount, count)
    }

    /// 指定件数の探索キャンセルが記録されるまで待機します。
    ///
    /// 責務: キャンセルハンドラ内のMainActor記録が完了するまで決定的回数だけ譲ります。
    private func waitForCancelledCount(
        _ count: Int,
        in port: ControlledSignOutMacOSDiscoveryPortFake
    ) async {
        for _ in 0..<40 where port.cancelledRequestIndices.count < count {
            await Task.yield()
        }
        XCTAssertEqual(port.cancelledRequestIndices.count, count)
    }

    /// 探索中状態が終了するまで待機します。
    ///
    /// 責務: 完了後の状態が反映されるまで決定的回数だけ譲ります。
    private func waitForDiscovery(in model: MacOSSettingsPresentationModel) async {
        for _ in 0..<40 where model.state.adapterDiscoveryStatus == .searching {
            await Task.yield()
        }
    }
}

/// キャンセル検知と完了順序制御が可能なmacOS探索Fakeです。
@MainActor
private final class ControlledSignOutMacOSDiscoveryPortFake: AdapterDiscoveryPort {
    /// 保留中の継続一覧です。
    private var continuations: [CheckedContinuation<[DiscoveredAdapter], Never>?] = []

    /// 要求された接続方式の履歴です。
    private(set) var requestedModes: [AdapterTransportMode] = []

    /// キャンセルされた要求番号一覧です。
    private(set) var cancelledRequestIndices: [Int] = []

    /// 受け付けた探索要求総数です。
    var requestCount: Int { continuations.count }

    /// 探索要求を保留し、接続方式とキャンセル時インデックスを記録します。
    ///
    /// 責務: 探索キャンセルの実動作と接続方式切替時の呼出しを観測可能にします。
    func discoverAdapters(for mode: AdapterTransportMode) async throws -> [DiscoveredAdapter] {
        let index = continuations.count
        requestedModes.append(mode)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                continuations.append(continuation)
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelledRequestIndices.append(index)
                self?.complete(at: index, with: [])
            }
        }
    }

    /// 指定した要求へ結果を返して再開します。
    ///
    /// 責務: テストから任意タイミングで探索結果を返します。
    func complete(at index: Int, with adapters: [DiscoveredAdapter]) {
        guard index < continuations.count, let continuation = continuations[index] else { return }
        continuations[index] = nil
        continuation.resume(returning: adapters)
    }
}

/// 読込設定を動的に変更できるmacOS既定アダプター設定Fakeです。
private final class MutableMacOSPreferencePortFake: DefaultAdapterPreferencePort {
    /// 読込時に返す設定です。
    var loadedPreference: DefaultAdapterPreference?

    /// 最後に保存された設定です。
    private(set) var savedPreference: DefaultAdapterPreference?

    /// 初期読込設定を指定して生成します。
    ///
    /// 責務: サインアウト前後の設定変化をテストから注入可能にします。
    init(loadedPreference: DefaultAdapterPreference? = nil) {
        self.loadedPreference = loadedPreference
    }

    /// 現在のテスト用既定設定を返します。
    ///
    /// 責務: `load()` 呼び出しへ最新設定で応答します。
    func load() -> DefaultAdapterPreference? {
        loadedPreference
    }

    /// 保存された設定を記録します。
    ///
    /// 責務: `save(_:)` 呼び出し内容を観測可能にします。
    func save(_ preference: DefaultAdapterPreference) {
        savedPreference = preference
    }
}
#endif
