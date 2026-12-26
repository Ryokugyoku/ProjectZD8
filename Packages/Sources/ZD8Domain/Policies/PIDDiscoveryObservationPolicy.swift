import Foundation

/// 個別選択サンプリング計画の組み立て時に検出される検証エラーです。
nonisolated public enum PIDDiscoverySamplingPlanError: Error, Equatable, Sendable {
    /// サンプリング対象が1件も選択されていません。
    case emptySelection
    /// 同時選択上限（16件）を超えています。
    case selectionLimitExceeded(count: Int, maxAllowed: Int)
    /// 同一の送信要求が重複指定されています。
    case duplicateTarget(OBDPIDRequest)
    /// 読取専用許可リスト外のService番号が指定されています。
    case unsupportedService(UInt8)
    /// Serviceに対して許容されないPID範囲（`0x01`/`0x21` での `> 0xFF` 等）です。
    case invalidPIDRange(service: UInt8, pid: UInt16)
    /// 送信CANヘッダーが11bit範囲（`0...0x7FF`）外です。
    case invalidHeader(UInt16)
    /// 受信CANヘッダーが11bit範囲（`0...0x7FF`）外です。
    case invalidResponseHeader(UInt16)
    /// Serviceとヘッダー有無の組合せ（`0x01` はヘッダーなし、`0x21`/`0x22` はヘッダー必須）が不正です。
    case invalidHeaderCombination(service: UInt8, header: UInt16?, responseHeader: UInt16?)
}

/// ライブ探索で収集したPID観測履歴から変化統計を集計・ソート・フィルタする純粋ポリシーです。
nonisolated public struct PIDDiscoveryObservationPolicy: Sendable {
    /// 個別選択サンプリングの同時選択上限件数です。
    public static let maxConcurrentSelections = 16
    /// 探索・選択サンプリングで許可される読取専用Service番号集合です。
    public static let allowedReadOnlyServices: Set<UInt8> = [0x01, 0x21, 0x22]

    /// 探索観測ポリシーを生成します。
    ///
    /// 責務: ステートレスな探索観測集計・選択計画ポリシーを初期化します。
    public init() {}

    /// 観測履歴一覧を変化統計付き候補へ変換し、変化回数・ユニーク数降順で整列して返します。
    ///
    /// 責務: 各PIDのユニーク値数・変化回数・最新生バイト列を集計し、変化PIDが上位へ来るよう整列します。
    /// - Parameters:
    ///   - observations: 時系列サンプルを含む観測履歴配列。
    ///   - selectedRequests: 現在サンプリング対象として選択されている要求集合。
    /// - Returns: 変化回数・ユニーク数降順で整列された `PIDDiscoveryCandidate` 配列。
    public func summarize(
        observations: [PIDDiscoveryObservation],
        selectedRequests: Set<OBDPIDRequest> = []
    ) -> [PIDDiscoveryCandidate] {
        observations
            .map { makeCandidate(from: $0, selectedRequests: selectedRequests) }
            .sorted(by: isCandidateOrderedBefore)
    }

    /// 観測履歴から変化統計付き候補を生成し、固定値フィルタ設定を適用して返します。
    ///
    /// 責務: 集計・ソートに加えて `includeUnchanged == false` 時の固定値PID除外を一括適用します。
    /// - Parameters:
    ///   - observations: 時系列サンプルを含む観測履歴配列。
    ///   - selectedRequests: 現在サンプリング対象として選択されている要求集合。
    ///   - includeUnchanged: `false` の場合は `distinctValueCount > 1` の候補のみ残します。
    /// - Returns: フィルタ・整列済みの `PIDDiscoveryCandidate` 配列。
    public func summarizeAndFilter(
        observations: [PIDDiscoveryObservation],
        selectedRequests: Set<OBDPIDRequest> = [],
        includeUnchanged: Bool
    ) -> [PIDDiscoveryCandidate] {
        let summarized = summarize(observations: observations, selectedRequests: selectedRequests)
        return filterChangedCandidates(from: summarized, includeUnchanged: includeUnchanged)
    }

    /// 候補一覧に対して固定値フィルタ（`distinctValueCount > 1`）を適用します。
    ///
    /// 責務: 変化が見られない固定値候補を一覧表示から切り替える純粋フィルタを提供します。
    /// - Parameters:
    ///   - candidates: フィルタ対象の候補一覧。
    ///   - includeUnchanged: `true` で全件保持、`false` で変化候補のみ返却。
    /// - Returns: フィルタ後の候補一覧。
    public func filterChangedCandidates(
        from candidates: [PIDDiscoveryCandidate],
        includeUnchanged: Bool
    ) -> [PIDDiscoveryCandidate] {
        guard !includeUnchanged else { return candidates }
        return candidates.filter(\.hasChangedValues)
    }

    /// 選択されたPIDターゲット群の安全性・範囲・上限を検証し、ECU順序付きサンプリング計画を生成します。
    ///
    /// 責務: 同時16件上限・読取専用サービス・`pid` バイト幅（C-4）・ヘッダー整合性・重複排除を保証した実行計画を返します。
    /// - Parameter targets: ユーザーが選択したサンプリング対象一覧。
    /// - Returns: 検証・整列済みの `PIDDiscoverySamplingPlan`。
    /// - Throws: 選択制約または安全契約違反時は `PIDDiscoverySamplingPlanError`。
    public func buildSamplingPlan(
        from targets: [PIDDiscoverySamplingTarget]
    ) throws -> PIDDiscoverySamplingPlan {
        guard !targets.isEmpty else {
            throw PIDDiscoverySamplingPlanError.emptySelection
        }
        guard targets.count <= Self.maxConcurrentSelections else {
            throw PIDDiscoverySamplingPlanError.selectionLimitExceeded(
                count: targets.count,
                maxAllowed: Self.maxConcurrentSelections
            )
        }

        var seenRequests: Set<OBDPIDRequest> = []
        for target in targets {
            try validateTarget(target)
            if !seenRequests.insert(target.request).inserted {
                throw PIDDiscoverySamplingPlanError.duplicateTarget(target.request)
            }
        }

        let sorted = targets.sorted { lhs, rhs in
            let lhsKey = (lhs.header ?? 0, lhs.responseHeader ?? 0, lhs.service, lhs.pid)
            let rhsKey = (rhs.header ?? 0, rhs.responseHeader ?? 0, rhs.service, rhs.pid)
            return lhsKey < rhsKey
        }
        return PIDDiscoverySamplingPlan(targets: sorted)
    }

    /// 1件の観測履歴からユニーク値数・変化回数を算出して `PIDDiscoveryCandidate` を構築します。
    ///
    /// 責務: 隣接ペイロード比較による変化回数カウントと代表値抽出を行います。
    private func makeCandidate(
        from observation: PIDDiscoveryObservation,
        selectedRequests: Set<OBDPIDRequest>
    ) -> PIDDiscoveryCandidate {
        let history = observation.payloadHistory
        let distinctCount = Set(history).count
        let changes = countAdjacentChanges(in: history)

        return PIDDiscoveryCandidate(
            service: observation.service,
            pid: observation.pid,
            header: observation.header,
            responseHeader: observation.responseHeader,
            distinctValueCount: distinctCount,
            changeCount: changes,
            sampleCount: history.count,
            latestHexPayload: history.last ?? [],
            isSelectedForSampling: selectedRequests.contains(observation.request),
            lastObservedAt: observation.lastObservedAt
        )
    }

    /// ペイロード履歴を先頭から走査し、直前サンプルと異なる値へ遷移した回数を数えます。
    ///
    /// 責務: サンプル数 0 または 1 の場合は `0`、2件以上は隣接要素の不一致回数を返します。
    private func countAdjacentChanges(in payloadHistory: [[UInt8]]) -> Int {
        guard payloadHistory.count > 1 else { return 0 }
        var changeCount = 0
        var previous = payloadHistory[0]
        for current in payloadHistory.dropFirst() {
            if current != previous {
                changeCount += 1
                previous = current
            }
        }
        return changeCount
    }

    /// 候補表示順序の決定論的比較（変化回数降順 → ユニーク数降順 → サンプル数降順 → ECU/PID昇順）です。
    ///
    /// 責務: 探索一覧で動的に変化するPIDを最上位へ並べ、同率時は一意キー順で安定化します。
    private func isCandidateOrderedBefore(
        _ lhs: PIDDiscoveryCandidate,
        _ rhs: PIDDiscoveryCandidate
    ) -> Bool {
        if lhs.changeCount != rhs.changeCount {
            return lhs.changeCount > rhs.changeCount
        }
        if lhs.distinctValueCount != rhs.distinctValueCount {
            return lhs.distinctValueCount > rhs.distinctValueCount
        }
        if lhs.sampleCount != rhs.sampleCount {
            return lhs.sampleCount > rhs.sampleCount
        }
        let lhsIdentity = (lhs.header ?? 0, lhs.responseHeader ?? 0, lhs.service, lhs.pid)
        let rhsIdentity = (rhs.header ?? 0, rhs.responseHeader ?? 0, rhs.service, rhs.pid)
        return lhsIdentity < rhsIdentity
    }

    /// 単一サンプリング対象のService・PIDバイト幅・11bitヘッダー組合せを検証します。
    ///
    /// 責務: 書込みサービス遮断、1バイトPID制限（`0x01`/`0x21`）、`0x01` 機能アドレス整合性を強制します。
    private func validateTarget(_ target: PIDDiscoverySamplingTarget) throws {
        guard Self.allowedReadOnlyServices.contains(target.service) else {
            throw PIDDiscoverySamplingPlanError.unsupportedService(target.service)
        }
        if (target.service == 0x01 || target.service == 0x21) && target.pid > 0xFF {
            throw PIDDiscoverySamplingPlanError.invalidPIDRange(service: target.service, pid: target.pid)
        }
        if let header = target.header, header > 0x7FF {
            throw PIDDiscoverySamplingPlanError.invalidHeader(header)
        }
        if let responseHeader = target.responseHeader, responseHeader > 0x7FF {
            throw PIDDiscoverySamplingPlanError.invalidResponseHeader(responseHeader)
        }

        try validateServiceHeaderCombination(target)
    }

    /// Service と送信/受信 CAN ヘッダー有無の組合せ整合性を検証します。
    ///
    /// 責務: `0x01` はヘッダー未指定、`0x21`/`0x22` は送信ヘッダー必須であることを強制します。
    private func validateServiceHeaderCombination(_ target: PIDDiscoverySamplingTarget) throws {
        if target.service == 0x01 {
            guard target.header == nil && target.responseHeader == nil else {
                throw PIDDiscoverySamplingPlanError.invalidHeaderCombination(
                    service: target.service,
                    header: target.header,
                    responseHeader: target.responseHeader
                )
            }
            return
        }

        guard target.header != nil else {
            throw PIDDiscoverySamplingPlanError.invalidHeaderCombination(
                service: target.service,
                header: target.header,
                responseHeader: target.responseHeader
            )
        }
    }
}
