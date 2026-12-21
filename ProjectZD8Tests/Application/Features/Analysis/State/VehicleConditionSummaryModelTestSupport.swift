import Foundation
@testable import ProjectZD8
import ZD8Domain

/// 読込完了タイミングを `CheckedContinuation` で制御できる車両リポジトリ Fake です。
@MainActor
final class ConditionModelVehicleRepositoryFake: VehicleRepository {
    var vehiclesByAccount: [String: [VehicleProfile]] = [:]
    var holdsLoad = false
    private(set) var loadCallCount = 0
    private var continuations: [CheckedContinuation<[VehicleProfile], any Error>] = []

    var waitingCount: Int { continuations.count }

    /// 保留中の読込要求すべてを指定結果で再開します。
    ///
    /// 責務: テスト側から非同期読込の完了順序・成否を決定論的に制御します。
    func resumeAll(with result: Result<[VehicleProfile], any Error>) {
        while !continuations.isEmpty {
            let continuation = continuations.removeFirst()
            switch result {
            case let .success(vehicles): continuation.resume(returning: vehicles)
            case let .failure(error): continuation.resume(throwing: error)
            }
        }
    }

    /// 指定アカウントの有効車両一覧を返します（保留時は再開まで待機）。
    ///
    /// 責務: 呼出回数の記録と `holdsLoad` による同期制御を提供します。
    func loadVehicles(for accountIdentifier: String) async throws -> [VehicleProfile] {
        loadCallCount += 1
        if !holdsLoad {
            return (vehiclesByAccount[accountIdentifier] ?? []).filter { $0.deletedAt == nil }
        }
        return try await withCheckedThrowingContinuation { continuations.append($0) }
    }

    /// 削除済みを含む全車両一覧を返します。
    ///
    /// 責務: リポジトリ契約準拠のために保持車両配列を返却します。
    func allVehiclesIncludingDeleted(for accountIdentifier: String) async throws -> [VehicleProfile] {
        vehiclesByAccount[accountIdentifier] ?? []
    }

    func saveVehicle(_ vehicle: VehicleProfile, for accountIdentifier: String) async throws {}
    func replaceAll(_ vehicles: [VehicleProfile], for accountIdentifier: String) async throws {}
    func deleteVehicle(id: VehicleID, for accountIdentifier: String) async throws {}
    func deleteAllVehicles(for accountIdentifier: String) async throws {}
}

/// 車両総括 AI 生成応答の保留と入力検査を制御するテスト用 Fake です。
@MainActor
final class ScriptedVehicleConditionNarrativePort: SessionAnalysisNarrativePort {
    var nextResult: SessionAnalysisNarrativeResult = .unavailable(.unsupportedHardware)
    var holdsResponse = false
    private(set) var callCount = 0
    private(set) var receivedInputs: [VehicleConditionNarrativeInput] = []
    private var continuations: [CheckedContinuation<SessionAnalysisNarrativeResult, Never>] = []

    var waitingCount: Int { continuations.count }

    /// 保留中の AI 生成要求すべてを指定結果で再開します。
    ///
    /// 責務: テスト側から生成完了タイミング・キャンセル・失敗を制御します。
    func resumeAll(with result: SessionAnalysisNarrativeResult) {
        while !continuations.isEmpty {
            continuations.removeFirst().resume(returning: result)
        }
    }

    /// 単一セッション要約は本 Fake の対象外のため固定非利用を返します。
    ///
    /// 責務: プロトコル準拠の最小実装を提供します。
    nonisolated func generateSessionNarrative(from input: SessionAnalysisNarrativeInput) async -> SessionAnalysisNarrativeResult {
        .unavailable(.unsupportedHardware)
    }

    /// 車両総括入力を記録し、保留設定に応じて結果を返却します。
    ///
    /// 責務: 受信した `VehicleConditionNarrativeInput` の検査用記録と非同期待機を行います。
    nonisolated func generateVehicleNarrative(from input: VehicleConditionNarrativeInput) async -> SessionAnalysisNarrativeResult {
        await MainActor.run {
            callCount += 1
            receivedInputs.append(input)
        }
        let shouldHold = await MainActor.run { holdsResponse }
        if !shouldHold {
            return await MainActor.run { nextResult }
        }
        return await withCheckedContinuation { continuation in
            Task { @MainActor in continuations.append(continuation) }
        }
    }
}
