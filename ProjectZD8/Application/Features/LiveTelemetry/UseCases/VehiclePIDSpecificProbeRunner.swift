import Foundation
import ZD8Domain

/// 車種専用PIDプローブの順次送信、ECU連続タイムアウト打切り、総時間上限制御、生存確認を担います。
struct VehiclePIDSpecificProbeRunner: Sendable {
    /// 同一送信ヘッダー ECU で許容する連続タイムアウト回数上限です。
    static let maxConsecutiveTimeoutsPerECU = 3

    /// Service 01ビットマップおよび車種専用DIDを読み取る通信境界です。
    private let telemetry: any OBDPIDTelemetryPort
    /// プローブ総経過時間の上限秒数です。
    private let maxProbeDurationSeconds: TimeInterval
    /// 経過時間測定に使用する単調時計です。
    private let clock: (any MonotonicClockPort)?
    /// 現在時刻を供給するクロックです。
    private let now: @Sendable () -> Date

    /// 通信境界と時間制限定数を固定して生成します。
    ///
    /// 責務: 15 秒総時間上限と ECU 3 連続タイムアウト打切りに用いる境界を保持します。
    /// - Parameters:
    ///   - telemetry: 対応ビットマップ・拡張PID読取境界。
    ///   - maxProbeDurationSeconds: プローブ総経過時間の上限秒数。
    ///   - clock: 経過時間測定用の単調時計。
    ///   - now: 現在日時の供給元。
    init(
        telemetry: any OBDPIDTelemetryPort,
        maxProbeDurationSeconds: TimeInterval,
        clock: (any MonotonicClockPort)?,
        now: @escaping @Sendable () -> Date
    ) {
        self.telemetry = telemetry
        self.maxProbeDurationSeconds = max(0, maxProbeDurationSeconds)
        self.clock = clock
        self.now = now
    }

    /// 候補定義を順次プローブし、ECU 連続タイムアウト打切りと総時間上限を制御します。
    ///
    /// 責務: タイムアウト時は同一ヘッダー連続 3 回で当該 ECU を打ち切り、上限時間超過時は残候補を未確定のまま持ち越します。
    /// - Parameters:
    ///   - candidates: プローブ対象の車種専用PID定義一覧。
    ///   - endpoint: 送信先のOBD接続終端。
    /// - Returns: 送信完了した要求ごとのTransport観測結果辞書。
    /// - Throws: 通信ポートの送信前エラー。
    func probeCandidates(
        _ candidates: [OBDPIDDefinition],
        endpoint: OBDConnectionEndpoint
    ) async throws -> [OBDPIDRequest: OBDPIDSpecificTransportOutcome] {
        let startDate = now()
        let startNanoseconds = clock?.nowNanoseconds()
        var remaining = candidates
        var results: [OBDPIDRequest: OBDPIDSpecificTransportOutcome] = [:]
        var consecutiveTimeoutsByHeader: [UInt16: Int] = [:]

        while !remaining.isEmpty {
            if hasExceededProbeDuration(startDate: startDate, startNanoseconds: startNanoseconds) {
                break
            }
            let batch = remaining
            let observations = try await telemetry.readVehicleSpecificObservations(batch, using: endpoint)
            guard !observations.isEmpty else { break }
            let shouldContinue = consumeObservations(
                observations,
                batchCount: batch.count,
                remaining: &remaining,
                results: &results,
                consecutiveTimeoutsByHeader: &consecutiveTimeoutsByHeader
            )
            if !shouldContinue { break }
        }
        return results
    }

    /// セッション内で正応答・確定 NRC が未観測かつ `NO DATA` を含む場合に軽量生存確認を行います。
    ///
    /// 責務: 新規候補が全件 `NO DATA` だった場合に IG-OFF での非対応誤確定を抑止しつつ、ECU 稼働中なら `.noData` 確定を許可します。
    /// - Parameters:
    ///   - observed: 拡張PIDプローブで得た要求別結果。
    ///   - didDiscoverStandardInSession: 同セッション内で標準PIDビットマップを発見済みか。
    ///   - storedStandard: 保存済みの標準PID設定一覧。
    ///   - endpoint: 生存確認送信先のOBD接続終端。
    /// - Returns: 同セッション内でECU稼働確認が取れていれば `true`。
    /// - Throws: タスク取消時は `CancellationError`。
    func verifySessionAliveIfNeeded(
        observed: [OBDPIDRequest: OBDPIDSpecificTransportOutcome],
        didDiscoverStandardInSession: Bool,
        storedStandard: [VehiclePIDCapability],
        endpoint: OBDConnectionEndpoint
    ) async throws -> Bool {
        if didDiscoverStandardInSession || observed.values.contains(where: VehiclePIDProbePlanner.isAliveEvidence) {
            return true
        }
        guard observed.values.contains(where: { $0 == .noData }) else { return false }
        let livenessRequest = storedStandard.first?.id.request ?? OBDPIDRequest(service: 0x01, pid: 0x00)
        do {
            let liveness = try await telemetry.readObservations([livenessRequest], using: endpoint)
            return liveness.contains {
                if case .responded = $0.outcome { return true }
                return false
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return false
        }
    }

    /// 1 バッチ分の観測結果を反映し、後続プローブを継続すべきかを判定します。
    ///
    /// 責務: 連続 3 回タイムアウトの ECU を除外し、`transportFailure`/`cancelled` またはタイムアウト以外の完了時は停止します。
    private func consumeObservations(
        _ observations: [OBDPIDSpecificTransportObservation],
        batchCount: Int,
        remaining: inout [OBDPIDDefinition],
        results: inout [OBDPIDRequest: OBDPIDSpecificTransportOutcome],
        consecutiveTimeoutsByHeader: inout [UInt16: Int]
    ) -> Bool {
        var processedRequests: Set<OBDPIDRequest> = []
        var abortedByTransport = false
        for observation in observations {
            results[observation.request] = observation.outcome
            processedRequests.insert(observation.request)
            updateTimeoutBudget(
                for: observation,
                consecutiveTimeoutsByHeader: &consecutiveTimeoutsByHeader,
                remaining: &remaining
            )
            if Self.isAbortedOutcome(observation.outcome) {
                abortedByTransport = true
            }
        }
        remaining.removeAll { processedRequests.contains($0.request) }
        guard !abortedByTransport, !remaining.isEmpty else { return false }
        if case .timedOut = observations.last?.outcome { return true }
        return observations.count == batchCount
    }

    /// 観測結果に応じて送信ヘッダーごとの連続タイムアウト回数を更新し、上限到達 ECU を除外します。
    ///
    /// 責務: 同一送信ヘッダーで連続 3 回タイムアウトが発生した ECU の残候補を即時打ち切ります。
    private func updateTimeoutBudget(
        for observation: OBDPIDSpecificTransportObservation,
        consecutiveTimeoutsByHeader: inout [UInt16: Int],
        remaining: inout [OBDPIDDefinition]
    ) {
        guard let header = observation.request.header else { return }
        guard case .timedOut = observation.outcome else {
            consecutiveTimeoutsByHeader[header] = 0
            return
        }
        let count = consecutiveTimeoutsByHeader[header, default: 0] + 1
        consecutiveTimeoutsByHeader[header] = count
        if count >= Self.maxConsecutiveTimeoutsPerECU {
            remaining.removeAll { $0.header == header }
        }
    }

    /// プローブ全体を直ちに中断すべき致命的結果かを判定します。
    ///
    /// 責務: 通信切断および呼び出し元キャンセルを早期中断トリガーとして識別します。
    private static func isAbortedOutcome(_ outcome: OBDPIDSpecificTransportOutcome) -> Bool {
        outcome == .transportFailure || outcome == .cancelled
    }

    /// プローブ開始からの総経過時間が上限を超過したかを判定します。
    ///
    /// 責務: 単調時計優先（未注入時は `now()` 差分）で総プローブ時間上限を検査します。
    private func hasExceededProbeDuration(startDate: Date, startNanoseconds: UInt64?) -> Bool {
        if let clock, let startNanoseconds {
            let current = clock.nowNanoseconds()
            let elapsed = current >= startNanoseconds
                ? Double(current - startNanoseconds) / 1_000_000_000.0
                : 0
            return elapsed >= maxProbeDurationSeconds
        }
        return now().timeIntervalSince(startDate) >= maxProbeDurationSeconds
    }
}
