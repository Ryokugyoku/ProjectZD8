import Foundation
@testable import ProjectZD8
import ZD8Domain

/// 非同期処理の任意の停止・再開を制御するテスト用シグナルゲートです。
@MainActor
final class AsyncSignalGate: @unchecked Sendable {
    private var continuation: CheckedContinuation<Void, Never>?
    var hasWaiter: Bool { continuation != nil }

    /// ゲートが再開されるまで待機します。
    ///
    /// 責務: テスト側からの再開合図があるまで現在の非同期処理を保留します。
    func wait() async {
        await withCheckedContinuation { continuation = $0 }
    }

    /// 待機中の処理を再開します。
    ///
    /// 責務: 保留中の継続があれば1回だけ再開し、参照を解放します。
    func resume() {
        continuation?.resume()
        continuation = nil
    }
}

/// `Task` キャンセル通知と継続登録の順序差を安全に吸収するボックスです。
@MainActor
final class CancellationContinuationBox {
    private var continuation: CheckedContinuation<Void, Never>?
    private var isCancelled = false

    /// 継続を登録し、既にキャンセル済みであれば即座に再開します。
    ///
    /// 責務: `withTaskCancellationHandler` の登録と `onCancel` の前後競合を防ぎます。
    func store(_ continuation: CheckedContinuation<Void, Never>) {
        if isCancelled {
            continuation.resume()
        } else {
            self.continuation = continuation
        }
    }

    /// キャンセル発生を記録し、待機中の継続を再開します。
    ///
    /// 責務: キャンセル後の二重再開を防ぎつつ待機タスクを解放します。
    func resume() {
        isCancelled = true
        continuation?.resume()
        continuation = nil
    }
}

/// 車両識別ポートの各呼び出しステップの待機・クローズ・応答台本です。
struct IdentificationStepConfig: @unchecked Sendable {
    let result: Result<VehicleIdentificationSnapshot, any Error>
    var waitForCancelSignal = false
    var waitGate: AsyncSignalGate?
    var closeGate: AsyncSignalGate?
}

/// `Task` キャンセル検知とクローズ遅延を再現できるスクリプト化車両識別ポートです。
@MainActor
final class CancellableScriptedIdentificationPort: VehicleIdentificationPort {
    var steps: [IdentificationStepConfig]
    var onEvent: (@MainActor (String) -> Void)?
    private(set) var callCount = 0

    /// 台本ステップとイベント記録クロージャを指定して生成します。
    ///
    /// 責務: テストケースごとに識別開始・キャンセル・クローズの順序を観測可能にします。
    init(steps: [IdentificationStepConfig], onEvent: (@MainActor (String) -> Void)? = nil) {
        self.steps = steps
        self.onEvent = onEvent
    }

    /// 台本ステップに従って識別待機・キャンセル・クローズ・結果返却を実行します。
    ///
    /// 責務: 呼び出し順に応じた待機・クローズ遅延を再現し、台本結果を返します。
    func identifyVehicle(using endpoint: OBDConnectionEndpoint) async throws -> VehicleIdentificationSnapshot {
        let index = callCount
        callCount += 1
        let config = index < steps.count
            ? steps[index]
            : IdentificationStepConfig(result: .failure(VehicleIdentificationError.unavailable))
        onEvent?("identifyStart-\(index)")
        if config.waitForCancelSignal {
            let box = CancellationContinuationBox()
            await withTaskCancellationHandler {
                await withCheckedContinuation { box.store($0) }
            } onCancel: {
                Task { @MainActor [onEvent] in
                    onEvent?("taskCancelled-\(index)")
                    box.resume()
                }
            }
        } else if let waitGate = config.waitGate {
            await waitGate.wait()
        }
        if let closeGate = config.closeGate {
            onEvent?("closeStart-\(index)")
            await closeGate.wait()
            onEvent?("closeEnd-\(index)")
        }
        return try config.result.get()
    }
}

/// ゲート待機中の再プローブドレインを再現するテスト用再プローブポートです。
struct GatedReprobePort: VehiclePIDReprobePort {
    let gate: AsyncSignalGate

    /// 指定ゲートが再開されるまで待機してから空配列を返します。
    ///
    /// 責務: 手動 PID 再プローブの実行中状態をテストで確定的に維持します。
    func reprobe(for vehicle: VehicleProfile) async throws -> [VehiclePIDCapability] {
        await gate.wait()
        return []
    }
}
