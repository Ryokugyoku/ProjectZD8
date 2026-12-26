import Foundation

/// Rawログ列からページング対応でセッションの取得負荷サマリーを事後推定するドメインポリシーです。
nonisolated public enum ConnectionSessionRawLogLoadSummaryEstimator {
    /// ページ単位でRawログを取り込み、最終的に取得負荷サマリーを算出するアキュムレータです。
    nonisolated public struct Accumulator: Sendable {
        /// レガシー経路で別クラスタへ分割する観測時刻ギャップの上限（秒）です。
        public let legacyGapThresholdSeconds: TimeInterval

        /// 観測された一意なOBD要求の集合です。
        private var uniqueRequests: Set<OBDPIDRequest> = []
        /// 進行中のモノトニック連続取得区間の番号です。
        private var currentSegmentOrdinal: Int?
        /// 進行中のモノトニック連続取得区間における最小単調時刻（ナノ秒）です。
        private var currentSegmentMinMonotonic: UInt64?
        /// 進行中のモノトニック連続取得区間における最大単調時刻（ナノ秒）です。
        private var currentSegmentMaxMonotonic: UInt64?
        /// 進行中のモノトニック連続取得区間の先頭エントリが持つバッチ経過時間（ナノ秒）です。
        private var currentSegmentFirstElapsedNanos: UInt64?
        /// 現在の推定周回内で観測済みの要求集合です。
        private var seenRequestsInRound: Set<OBDPIDRequest> = []
        /// 進行中のレガシー時刻クラスタの開始時刻です。
        private var legacyClusterStartAt: Date?
        /// 進行中のレガシー時刻クラスタの最終観測時刻です。
        private var legacyClusterLastAt: Date?
        /// 完了として計上された推定周回件数です。
        private var completedRoundCount: Int = 0
        /// 確定済みセグメント／クラスタから積算した有効計測経過時間（秒）です。
        private var totalValidElapsedSeconds: Double = 0.0

        /// Rawログ負荷推定用アキュムレータを生成します。
        ///
        /// 責務: レガシークラスタ分割のギャップしきい値を確定し、空の積算状態を初期化します。
        /// - Parameter legacyGapThresholdSeconds: レガシーログを別クラスタへ分割する観測時刻ギャップ（秒）。
        public init(legacyGapThresholdSeconds: TimeInterval = 30.0) {
            self.legacyGapThresholdSeconds = legacyGapThresholdSeconds.isFinite
                ? max(0.0, legacyGapThresholdSeconds)
                : 30.0
        }

        /// Rawログの1バッチを `sequence` 昇順で積算状態へ取り込みます。
        ///
        /// 責務: モノトニック時刻付きセグメントとレガシークラスタを切り替えつつ、周回回数と経過時間を積算します。
        /// - Parameter entries: 取り込むRawログエントリ配列。
        public mutating func append(_ entries: [ConnectionSessionRawLogEntry]) {
            guard !entries.isEmpty else { return }
            let ordered = entries.sorted { $0.sequence < $1.sequence }
            for entry in ordered {
                uniqueRequests.insert(entry.request)
                if let segmentOrdinal = entry.segmentOrdinal,
                   let monotonicNanos = entry.monotonicNanoseconds {
                    appendMonotonic(
                        entry: entry,
                        segmentOrdinal: segmentOrdinal,
                        monotonicNanos: monotonicNanos
                    )
                } else {
                    appendLegacy(entry: entry)
                }
            }
        }

        /// 定義配列と車両型式を用いて蓄積済みRawログから取得負荷サマリーを確定生成します。
        ///
        /// 責務: 残存セグメント／クラスタをフラッシュし、適用定義を解決して推定負荷サマリーを返します。
        /// - Parameters:
        ///   - definitions: 参照するOBD PID定義配列。
        ///   - vehicleModelCode: 対象車両の型式コード。未指定時は標準PIDのみを優先解決します。
        ///   - pollingPolicy: ポーリング頻度階層および標準高優先判定に用いるポリシー。
        ///   - summaryPolicy: 誤報防止4条件ANDガードの評価に用いるポリシー。
        /// - Returns: 推定された `ConnectionSessionAcquisitionLoadSummary`。有効周回が0件の場合は `nil`。
        public func finalize(
            definitions: [OBDPIDDefinition] = [],
            vehicleModelCode: String? = nil,
            pollingPolicy: OBDPIDPollingPolicy = OBDPIDPollingPolicy(),
            summaryPolicy: AcquisitionLoadSummaryPolicy = AcquisitionLoadSummaryPolicy()
        ) -> ConnectionSessionAcquisitionLoadSummary? {
            let resolved = ConnectionSessionRawLogLoadSummaryEstimator.resolveDefinitions(
                definitions,
                vehicleModelCode: vehicleModelCode
            )
            return finalize(
                definitions: resolved,
                pollingPolicy: pollingPolicy,
                summaryPolicy: summaryPolicy
            )
        }

        /// 要求識別子別PID定義辞書を用いて蓄積済みRawログから取得負荷サマリーを確定生成します。
        ///
        /// 責務: 残存セグメント／クラスタをフラッシュし、解決済み定義と標準高優先フォールバックで推定サマリーを返します。
        /// - Parameters:
        ///   - definitions: `OBDPIDRequest` ごとに解決済みのOBD PID定義辞書。
        ///   - pollingPolicy: ポーリング頻度階層および標準高優先判定に用いるポリシー。
        ///   - summaryPolicy: 誤報防止4条件ANDガードの評価に用いるポリシー。
        /// - Returns: 推定された `ConnectionSessionAcquisitionLoadSummary`。有効周回が0件の場合は `nil`。
        public func finalize(
            definitions: [OBDPIDRequest: OBDPIDDefinition],
            pollingPolicy: OBDPIDPollingPolicy = OBDPIDPollingPolicy(),
            summaryPolicy: AcquisitionLoadSummaryPolicy = AcquisitionLoadSummaryPolicy()
        ) -> ConnectionSessionAcquisitionLoadSummary? {
            var finalized = self
            finalized.flushMonotonicSegmentIfNeeded()
            finalized.flushLegacyClusterIfNeeded()

            guard !finalized.uniqueRequests.isEmpty,
                  finalized.completedRoundCount > 0 else {
                return nil
            }

            let hasExtendedHeaderPID = finalized.uniqueRequests.contains { $0.header != nil }
            let activePIDCount = finalized.uniqueRequests.count
            let highFrequencyPIDCount = ConnectionSessionRawLogLoadSummaryEstimator.countHighFrequencyPIDs(
                requests: finalized.uniqueRequests,
                definitions: definitions,
                pollingPolicy: pollingPolicy
            )

            return summaryPolicy.evaluate(
                validElapsedSeconds: finalized.totalValidElapsedSeconds,
                completedBatchCount: finalized.completedRoundCount,
                hasExtendedHeaderPID: hasExtendedHeaderPID,
                activePIDCount: activePIDCount,
                highFrequencyPIDCount: highFrequencyPIDCount,
                isEstimatedFromRawLogs: true
            )
        }

        /// モノトニック時刻および連続取得区間番号を持つ1件を取り込みます。
        ///
        /// 責務: 進行中レガシークラスタや別セグメントの終了をフラッシュし、現在セグメントの時刻範囲を更新します。
        private mutating func appendMonotonic(
            entry: ConnectionSessionRawLogEntry,
            segmentOrdinal: Int,
            monotonicNanos: UInt64
        ) {
            flushLegacyClusterIfNeeded()
            if let activeOrdinal = currentSegmentOrdinal, activeOrdinal != segmentOrdinal {
                flushMonotonicSegmentIfNeeded()
            }
            if currentSegmentOrdinal == nil {
                currentSegmentOrdinal = segmentOrdinal
                currentSegmentMinMonotonic = monotonicNanos
                currentSegmentMaxMonotonic = monotonicNanos
                currentSegmentFirstElapsedNanos = entry.batchElapsedNanoseconds
            } else {
                currentSegmentMinMonotonic = min(currentSegmentMinMonotonic ?? monotonicNanos, monotonicNanos)
                currentSegmentMaxMonotonic = max(currentSegmentMaxMonotonic ?? monotonicNanos, monotonicNanos)
            }
            recordRequestInRound(entry.request)
        }

        /// モノトニック情報を持たないレガシーエントリ1件を取り込みます。
        ///
        /// 責務: 進行中モノトニックセグメントやギャップ超過／逆行クラスタをフラッシュし、時刻クラスタを更新します。
        private mutating func appendLegacy(entry: ConnectionSessionRawLogEntry) {
            flushMonotonicSegmentIfNeeded()
            if let lastAt = legacyClusterLastAt {
                let delta = entry.observedAt.timeIntervalSince(lastAt)
                if !delta.isFinite || delta > legacyGapThresholdSeconds || delta < 0 {
                    flushLegacyClusterIfNeeded()
                }
            }
            if legacyClusterStartAt == nil {
                legacyClusterStartAt = entry.observedAt
            }
            legacyClusterLastAt = entry.observedAt
            recordRequestInRound(entry.request)
        }

        /// 現在の周回集合へ要求を記録し、重複出現時に周回完了を計上します。
        ///
        /// 責務: 同一周回内で同じ `OBDPIDRequest` が再出現した時点で周回完了数を1加算し集合を切り替えます。
        private mutating func recordRequestInRound(_ request: OBDPIDRequest) {
            if seenRequestsInRound.contains(request) {
                completedRoundCount += 1
                seenRequestsInRound = [request]
            } else {
                seenRequestsInRound.insert(request)
            }
        }

        /// 進行中のモノトニック連続取得区間を確定フラッシュします。
        ///
        /// 責務: 単調経過時間と先頭バッチ経過時間を合算して加算し、非空周回を完了計上して状態を初期化します。
        private mutating func flushMonotonicSegmentIfNeeded() {
            guard currentSegmentOrdinal != nil else { return }
            if let minMono = currentSegmentMinMonotonic,
               let maxMono = currentSegmentMaxMonotonic,
               maxMono >= minMono {
                let spanNanos = maxMono - minMono
                let firstElapsed = currentSegmentFirstElapsedNanos ?? 0
                totalValidElapsedSeconds += (Double(spanNanos) + Double(firstElapsed)) / 1_000_000_000.0
            }
            flushActiveRoundIfNeeded()
            currentSegmentOrdinal = nil
            currentSegmentMinMonotonic = nil
            currentSegmentMaxMonotonic = nil
            currentSegmentFirstElapsedNanos = nil
        }

        /// 進行中のレガシー時刻クラスタを確定フラッシュします。
        ///
        /// 責務: クラスタ内の実時間幅を加算し、非空周回を完了計上して時刻状態を初期化します。
        private mutating func flushLegacyClusterIfNeeded() {
            guard let startAt = legacyClusterStartAt,
                  let lastAt = legacyClusterLastAt else {
                return
            }
            let elapsed = lastAt.timeIntervalSince(startAt)
            if elapsed.isFinite {
                totalValidElapsedSeconds += max(0.0, elapsed)
            }
            flushActiveRoundIfNeeded()
            legacyClusterStartAt = nil
            legacyClusterLastAt = nil
        }

        /// 未確定の現在周回集合が非空であれば完了周回へ計上して空にします。
        ///
        /// 責務: セグメント／クラスタ終端に残った部分周回を1周回として確定します。
        private mutating func flushActiveRoundIfNeeded() {
            guard !seenRequestsInRound.isEmpty else { return }
            completedRoundCount += 1
            seenRequestsInRound.removeAll(keepingCapacity: true)
        }
    }

    /// 定義配列と車両型式を用いてRawログ配列全体から一括で取得負荷サマリーを推定します。
    ///
    /// 責務: 内部で `Accumulator` を用いてログ配列を順次取り込み、推定負荷サマリーを返します。
    /// - Parameters:
    ///   - entries: 推定対象のRawログ配列。
    ///   - definitions: 参照するOBD PID定義配列。
    ///   - vehicleModelCode: 対象車両の型式コード。
    ///   - pollingPolicy: ポーリング頻度階層および標準高優先判定に用いるポリシー。
    ///   - summaryPolicy: 誤報防止4条件ANDガードの評価に用いるポリシー。
    ///   - legacyGapThresholdSeconds: レガシーログを別クラスタへ分割する観測時刻ギャップ（秒）。
    /// - Returns: 推定された `ConnectionSessionAcquisitionLoadSummary`。有効周回が0件の場合は `nil`。
    public static func estimate(
        entries: [ConnectionSessionRawLogEntry],
        definitions: [OBDPIDDefinition] = [],
        vehicleModelCode: String? = nil,
        pollingPolicy: OBDPIDPollingPolicy = OBDPIDPollingPolicy(),
        summaryPolicy: AcquisitionLoadSummaryPolicy = AcquisitionLoadSummaryPolicy(),
        legacyGapThresholdSeconds: TimeInterval = 30.0
    ) -> ConnectionSessionAcquisitionLoadSummary? {
        var accumulator = Accumulator(legacyGapThresholdSeconds: legacyGapThresholdSeconds)
        accumulator.append(entries)
        return accumulator.finalize(
            definitions: definitions,
            vehicleModelCode: vehicleModelCode,
            pollingPolicy: pollingPolicy,
            summaryPolicy: summaryPolicy
        )
    }

    /// 要求識別子別PID定義辞書を用いてRawログ配列全体から一括で取得負荷サマリーを推定します。
    ///
    /// 責務: 内部で `Accumulator` を用いてログ配列を順次取り込み、解決済み定義辞書から推定サマリーを返します。
    /// - Parameters:
    ///   - entries: 推定対象のRawログ配列。
    ///   - definitions: `OBDPIDRequest` ごとに解決済みのOBD PID定義辞書。
    ///   - pollingPolicy: ポーリング頻度階層および標準高優先判定に用いるポリシー。
    ///   - summaryPolicy: 誤報防止4条件ANDガードの評価に用いるポリシー。
    ///   - legacyGapThresholdSeconds: レガシーログを別クラスタへ分割する観測時刻ギャップ（秒）。
    /// - Returns: 推定された `ConnectionSessionAcquisitionLoadSummary`。有効周回が0件の場合は `nil`。
    public static func estimate(
        entries: [ConnectionSessionRawLogEntry],
        definitions: [OBDPIDRequest: OBDPIDDefinition],
        pollingPolicy: OBDPIDPollingPolicy = OBDPIDPollingPolicy(),
        summaryPolicy: AcquisitionLoadSummaryPolicy = AcquisitionLoadSummaryPolicy(),
        legacyGapThresholdSeconds: TimeInterval = 30.0
    ) -> ConnectionSessionAcquisitionLoadSummary? {
        var accumulator = Accumulator(legacyGapThresholdSeconds: legacyGapThresholdSeconds)
        accumulator.append(entries)
        return accumulator.finalize(
            definitions: definitions,
            pollingPolicy: pollingPolicy,
            summaryPolicy: summaryPolicy
        )
    }

    /// 定義配列から各 `OBDPIDRequest` に対する有効な最優先定義を解決します。
    ///
    /// 責務: 対象車両型式一致（または標準PID）→ `!isDeprecated` → `revision` 降順で定義を引き当てます。
    private static func resolveDefinitions(
        _ definitions: [OBDPIDDefinition],
        vehicleModelCode: String?
    ) -> [OBDPIDRequest: OBDPIDDefinition] {
        let matchingPolicy = VehicleConnectionMatchingPolicy()
        let targetModelCode = matchingPolicy.normalizedModelCode(vehicleModelCode)
        var resolved: [OBDPIDRequest: OBDPIDDefinition] = [:]

        for definition in definitions where !definition.isDeprecated {
            let defModelCode = matchingPolicy.normalizedModelCode(definition.vehicleModelCode)
            guard isApplicableModelCode(
                definitionModelCode: defModelCode,
                rawModelCode: definition.vehicleModelCode,
                targetModelCode: targetModelCode
            ) else {
                continue
            }
            let request = definition.request
            if let existing = resolved[request] {
                let existingModelCode = matchingPolicy.normalizedModelCode(existing.vehicleModelCode)
                if shouldReplace(
                    existing: existing,
                    existingModelCode: existingModelCode,
                    candidate: definition,
                    candidateModelCode: defModelCode
                ) {
                    resolved[request] = definition
                }
            } else {
                resolved[request] = definition
            }
        }
        return resolved
    }

    /// 定義の車両型式コードが対象車両または標準PIDとして適用可能かを判定します。
    ///
    /// 責務: 標準PID（`rawModelCode == nil`）を常に許可し、車種専用PIDは正規化型式一致時のみ許可します。
    private static func isApplicableModelCode(
        definitionModelCode: String?,
        rawModelCode: String?,
        targetModelCode: String?
    ) -> Bool {
        if rawModelCode == nil {
            return true
        }
        guard let definitionModelCode, let targetModelCode else {
            return false
        }
        return definitionModelCode == targetModelCode
    }

    /// 同一要求の既存候補を新しい候補で置き換えるべきかを比較します。
    ///
    /// 責務: 車種専用一致を標準PIDより優先し、同順位内では `revision` 降順を採用します。
    private static func shouldReplace(
        existing: OBDPIDDefinition,
        existingModelCode: String?,
        candidate: OBDPIDDefinition,
        candidateModelCode: String?
    ) -> Bool {
        let candidateIsVehicleSpecific = candidateModelCode != nil
        let existingIsVehicleSpecific = existingModelCode != nil
        if candidateIsVehicleSpecific != existingIsVehicleSpecific {
            return candidateIsVehicleSpecific
        }
        return candidate.revision > existing.revision
    }

    /// 観測済み要求集合から高頻度（`.high`）PID件数を算出します。
    ///
    /// 責務: 解決済み定義がある場合は `effectiveTier`、不在時は標準高優先判定フォールバックで件数を集計します。
    private static func countHighFrequencyPIDs(
        requests: Set<OBDPIDRequest>,
        definitions: [OBDPIDRequest: OBDPIDDefinition],
        pollingPolicy: OBDPIDPollingPolicy
    ) -> Int {
        var count = 0
        for request in requests {
            if let definition = definitions[request] {
                if pollingPolicy.effectiveTier(for: definition) == .high {
                    count += 1
                }
            } else if pollingPolicy.isStandardHighPriorityRequest(request) {
                count += 1
            }
        }
        return count
    }
}
