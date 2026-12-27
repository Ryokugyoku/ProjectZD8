#if os(iOS)
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// iOS設定プレゼンテーションモデルのサインアウト初期化および分割されたアクション分岐を検証します。
@MainActor
final class IOSSettingsPresentationModelSignOutAndActionsTests: XCTestCase {
    /// サインアウト初期化で進行中探索を停止し、削除済み既定設定を再読込せず全表示状態を初期化することを検証します。
    ///
    /// 責務: `resetForSignOut()` が選択状態・注目要求・モーダル・競合状態を初期値へ戻し、既定設定が消えていれば再探索しないことを確認します。
    func testResetForSignOutClearsStateAndCancelsInflightDiscoveryWhenPreferenceDeleted() async {
        let primary = makeAdapter(id: "primary", name: "Primary")
        let secondary = makeAdapter(id: "secondary", name: "Secondary")
        let discoveryPort = ControlledSignOutIOSDiscoveryPortFake()
        let preferencePort = MutableIOSPreferencePortFake(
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

        XCTAssertEqual(model.state, IOSSettingsState())
        XCTAssertEqual(discoveryPort.cancelledRequestIndices, [1])
    }

    /// 端末設定が残存している場合のサインアウト初期化で既定アダプターを再読込・再探索することを検証します。
    ///
    /// 責務: `resetForSignOut()` 内の `restoreDefaultAdapter()` が残存設定を読み直して探索を開始することを確認します。
    func testResetForSignOutReloadsRemainingPreferenceAndStartsDiscovery() async {
        let saved = makeAdapter(id: "saved", name: "Saved")
        let discoveryPort = ControlledSignOutIOSDiscoveryPortFake()
        let preferencePort = MutableIOSPreferencePortFake(
            loadedPreference: DefaultAdapterPreference(adapter: saved)
        )
        let model = makeModel(discoveryPort: discoveryPort, preferencePort: preferencePort)
        await waitForRequestCount(1, in: discoveryPort)
        discoveryPort.complete(at: 0, with: [saved])
        await waitForDiscovery(in: model)

        model.resetForSignOut()

        XCTAssertEqual(model.state.defaultAdapterPreference, DefaultAdapterPreference(adapter: saved))
        XCTAssertEqual(model.state.bluetoothDiscoveryStatus, .searching)
        await waitForRequestCount(2, in: discoveryPort)
        discoveryPort.complete(at: 1, with: [saved])
        await waitForDiscovery(in: model)
        XCTAssertEqual(model.state.selectedAdapters[.primary], saved)
    }

    /// スロットまたは確認中候補が欠けている確定要求を安全に無視することを検証します。
    ///
    /// 責務: `confirmInspectedAdapter()` のガード条件が不完全な確定操作で保存やシート閉鎖を起こさないことを確認します。
    func testInspectedAdapterConfirmedIgnoresMissingSlotOrInspectedAdapter() {
        let adapter = makeAdapter(id: "a1", name: "A1")
        let preferencePort = MutableIOSPreferencePortFake()

        var missingAdapterState = IOSSettingsState()
        missingAdapterState.presentedAdapterSlot = .primary
        let missingAdapterModel = makeModel(
            state: missingAdapterState,
            discoveryPort: ControlledSignOutIOSDiscoveryPortFake(),
            preferencePort: preferencePort
        )
        missingAdapterModel.send(.inspectedAdapterConfirmed)
        XCTAssertEqual(missingAdapterModel.state.presentedAdapterSlot, .primary)
        XCTAssertNil(preferencePort.savedPreference)
        XCTAssertTrue(missingAdapterModel.state.selectedAdapters.isEmpty)

        var missingSlotState = IOSSettingsState()
        missingSlotState.inspectedAdapter = adapter
        let missingSlotModel = makeModel(
            state: missingSlotState,
            discoveryPort: ControlledSignOutIOSDiscoveryPortFake(),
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
        var state = IOSSettingsState()
        state.presentedAdapterSlot = .secondary
        state.hasAdapterAssignmentConflict = true
        let model = makeModel(
            state: state,
            discoveryPort: ControlledSignOutIOSDiscoveryPortFake()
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
        let discoveryPort = ControlledSignOutIOSDiscoveryPortFake()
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
        XCTAssertEqual(model.state.bluetoothDiscoveryStatus, .searching)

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
        let discoveryPort = ControlledSignOutIOSDiscoveryPortFake()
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
        let model = makeModel(discoveryPort: ControlledSignOutIOSDiscoveryPortFake())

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
    /// 責務: 制御可能Fakeを注入したiOS設定プレゼンテーションモデルを構築します。
    private func makeModel(
        state: IOSSettingsState = IOSSettingsState(),
        discoveryPort: ControlledSignOutIOSDiscoveryPortFake,
        preferencePort: MutableIOSPreferencePortFake = MutableIOSPreferencePortFake()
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
    /// 責務: 指定IDと表示名のBLE候補を返します。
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
    /// 責務: 非同期タスクが探索ポートへ到達するまで決定的回数だけ譲ります。
    private func waitForRequestCount(
        _ count: Int,
        in port: ControlledSignOutIOSDiscoveryPortFake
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
        in port: ControlledSignOutIOSDiscoveryPortFake
    ) async {
        for _ in 0..<40 where port.cancelledRequestIndices.count < count {
            await Task.yield()
        }
        XCTAssertEqual(port.cancelledRequestIndices.count, count)
    }

    /// 探索中状態が終了するまで待機します。
    ///
    /// 責務: 完了後の状態が反映されるまで決定的回数だけ譲ります。
    private func waitForDiscovery(in model: IOSSettingsPresentationModel) async {
        for _ in 0..<40 where model.state.bluetoothDiscoveryStatus == .searching {
            await Task.yield()
        }
    }
}

/// キャンセル検知と完了順序制御が可能なiOS探索Fakeです。
@MainActor
private final class ControlledSignOutIOSDiscoveryPortFake: AdapterDiscoveryPort {
    /// 保留中の継続一覧です。
    private var continuations: [CheckedContinuation<[DiscoveredAdapter], Never>?] = []

    /// キャンセルされた要求番号一覧です。
    private(set) var cancelledRequestIndices: [Int] = []

    /// 受け付けた探索要求総数です。
    var requestCount: Int { continuations.count }

    /// 探索要求を保留し、キャンセル時にインデックスを記録します。
    ///
    /// 責務: 探索キャンセルの実動作と世代別完了を制御します。
    func discoverAdapters(for mode: AdapterTransportMode) async throws -> [DiscoveredAdapter] {
        let index = continuations.count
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

/// 読込設定を動的に変更できるiOS既定アダプター設定Fakeです。
private final class MutableIOSPreferencePortFake: DefaultAdapterPreferencePort {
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
