/// 応答駆動ポーリングの各周回で照会するPIDの優先順位と3段階間引き周期を決定します。
///
/// 周回は固定時間間隔ではなく、前の周回の全要求が応答または失敗で終わった時点で次へ進みます。
nonisolated public struct OBDPIDPollingPolicy: Sendable {
    /// 確定後の1周回あたりに追加で照会する非 `.high` PID数の上限です。
    private static let defaultBackgroundSlotBudget = 2
    /// 4周回サイクルで `.normal` と `.low` を配分する周期数です。
    private static let backgroundCycleLength: UInt = 4
    /// 4周回サイクル（phase 0〜3）で消費される `.normal` PID総数（1 + 2 + 2 + 2）です。
    private static let normalSlotsPerCycle: UInt = 7

    /// 高頻度更新する標準OBD用途PIDです。
    private static let highPriorityRequests: Set<OBDPIDRequest> = [
        OBDPIDRequest(service: 0x01, pid: 0x04),
        OBDPIDRequest(service: 0x01, pid: 0x0C),
        OBDPIDRequest(service: 0x01, pid: 0x0D),
        OBDPIDRequest(service: 0x01, pid: 0x11)
    ]

    /// 対応済みPIDから現在の周回で照会する定義を選びます。
    ///
    /// 責務: 各ティア内をECUヘッダー順へ整列した上で、`tick == 0` または `.high` 不在時は全件、
    /// 確定後周回では `.high` 全件に加えて非 `.high` を最大2件インターリーブして返します。
    /// - Parameters:
    ///   - definitions: 初回探索または現在対象のPID定義一覧。
    ///   - tick: 応答駆動の周回番号。`0` は未確定初回探索、`1` 以上は確定後の周回を表します。
    /// - Returns: 今回の周回で照会する順序付きPID定義一覧。
    public func definitionsToPoll(from definitions: [OBDPIDDefinition], tick: UInt) -> [OBDPIDDefinition] {
        let grouped = partitionAndSort(definitions)
        if tick == 0 || grouped.high.isEmpty {
            return grouped.high + grouped.normal + grouped.low
        }

        let background = selectBackgroundDefinitions(
            normal: grouped.normal,
            low: grouped.low,
            highRequests: Set(grouped.high.map(\.request)),
            roundIndex: tick - 1
        )
        return grouped.high + background
    }

    /// 1件のPID定義の実効ポーリング階層を判定します。
    ///
    /// 責務: 標準高優先4件を強制的に `.high` とみなし、それ以外は定義の `pollingTier` を返します。
    /// - Parameter definition: 判定対象のPID定義。
    /// - Returns: 適用するポーリング階層。
    public func effectiveTier(for definition: OBDPIDDefinition) -> OBDPIDPollingTier {
        if definition.pollingTier == .high || Self.highPriorityRequests.contains(definition.request) {
            return .high
        }
        return definition.pollingTier
    }

    /// 要求識別子が標準の高頻度4項目に含まれるかを判定します。
    ///
    /// 責務: 定義DBが利用できない場合のフォールバックとして標準高優先要求かどうかを返します。
    /// - Parameter request: 判定対象のService/PID要求。
    /// - Returns: 標準高優先4項目に含まれる場合は `true`。
    public func isStandardHighPriorityRequest(_ request: OBDPIDRequest) -> Bool {
        Self.highPriorityRequests.contains(request)
    }

    /// `OBDPIDPollingPolicy` を生成します。
    ///
    /// 責務: 既定状態の `OBDPIDPollingPolicy` インスタンスを生成します。
    public init() {}

    /// 定義一覧を実効ティア別に分類し、各ティア内をECUヘッダー順の決定論的順序に整列します。
    ///
    /// 責務: 同一ECUヘッダーが連続するよう `(header ?? 0, responseHeader ?? 0, service, pid)` で比較し、3ティアへ振り分けます。
    /// - Parameter definitions: 分類・整列対象のPID定義一覧。
    /// - Returns: 各ティア内が整列された `.high` / `.normal` / `.low` の組。
    private func partitionAndSort(
        _ definitions: [OBDPIDDefinition]
    ) -> (high: [OBDPIDDefinition], normal: [OBDPIDDefinition], low: [OBDPIDDefinition]) {
        var high: [OBDPIDDefinition] = []
        var normal: [OBDPIDDefinition] = []
        var low: [OBDPIDDefinition] = []

        for definition in definitions {
            switch effectiveTier(for: definition) {
            case .high: high.append(definition)
            case .normal: normal.append(definition)
            case .low: low.append(definition)
            }
        }

        return (
            high: high.sorted(by: isOrderedBefore),
            normal: normal.sorted(by: isOrderedBefore),
            low: low.sorted(by: isOrderedBefore)
        )
    }

    /// 2件のPID定義をECUヘッダー順の決定論的順序で比較します。
    ///
    /// 責務: `(header ?? 0, responseHeader ?? 0, service, pid)` の辞書順で大小比較します。
    /// - Parameters:
    ///   - lhs: 左辺のPID定義。
    ///   - rhs: 右辺のPID定義。
    /// - Returns: `lhs` が `rhs` より前に並ぶ場合は `true`。
    private func isOrderedBefore(_ lhs: OBDPIDDefinition, _ rhs: OBDPIDDefinition) -> Bool {
        let lhsKey = (lhs.header ?? 0, lhs.responseHeader ?? 0, lhs.service, lhs.pid)
        let rhsKey = (rhs.header ?? 0, rhs.responseHeader ?? 0, rhs.service, rhs.pid)
        return lhsKey < rhsKey
    }

    /// 確定後の周回で照会する非 `.high`（`.normal` / `.low`）PIDを最大スロット数まで選びます。
    ///
    /// 責務: `.normal` と `.low` の有無に応じて、4周回サイクルのインターリーブまたは単一ティアの2件巡回を実行します。
    /// - Parameters:
    ///   - normal: ヘッダー順に整列された `.normal` 定義一覧。
    ///   - low: ヘッダー順に整列された `.low` 定義一覧。
    ///   - highRequests: 既にこの周回へ含まれた `.high` 要求の集合。
    ///   - roundIndex: `0` 始まりの確定後周回インデックス（`tick - 1`）。
    /// - Returns: 重複を除いた最大 `defaultBackgroundSlotBudget` 件の非 `.high` 定義一覧。
    private func selectBackgroundDefinitions(
        normal: [OBDPIDDefinition],
        low: [OBDPIDDefinition],
        highRequests: Set<OBDPIDRequest>,
        roundIndex: UInt
    ) -> [OBDPIDDefinition] {
        let budget = Self.defaultBackgroundSlotBudget
        var selected: [OBDPIDDefinition] = []
        var seenRequests = highRequests

        if !normal.isEmpty && !low.isEmpty {
            selectInterleavedBackground(
                normal: normal,
                low: low,
                roundIndex: roundIndex,
                budget: budget,
                into: &selected,
                seenRequests: &seenRequests
            )
            return selected
        }

        let singleTier = normal.isEmpty ? low : normal
        guard !singleTier.isEmpty else { return [] }
        let start = wrappedStartIndex(base: roundIndex, multiplier: UInt(budget), addend: 0, count: singleTier.count)
        appendWrappedDefinitions(
            from: singleTier,
            startIndex: start,
            limit: budget,
            into: &selected,
            seenRequests: &seenRequests
        )
        return selected
    }

    /// `.normal` と `.low` の双方がある場合に4周回サイクルで2スロットを配分します。
    ///
    /// 責務: `phase == 0` で `.normal` 1件＋`.low` 1件、`phase == 1..3` で `.normal` 2件を選び、不足時はフェーズ巡回オフセットで `.low` から補完します。
    /// - Parameters:
    ///   - normal: ヘッダー順に整列された `.normal` 定義一覧（非空）。
    ///   - low: ヘッダー順に整列された `.low` 定義一覧（非空）。
    ///   - roundIndex: `0` 始まりの確定後周回インデックス（`tick - 1`）。
    ///   - budget: 非 `.high` の最大スロット数。
    ///   - selected: 選択結果の追加先配列。
    ///   - seenRequests: 重複排除用の既選択要求集合。
    private func selectInterleavedBackground(
        normal: [OBDPIDDefinition],
        low: [OBDPIDDefinition],
        roundIndex: UInt,
        budget: Int,
        into selected: inout [OBDPIDDefinition],
        seenRequests: inout Set<OBDPIDRequest>
    ) {
        let cycle = roundIndex / Self.backgroundCycleLength
        let phase = roundIndex % Self.backgroundCycleLength
        let normalStart = wrappedStartIndex(
            base: cycle,
            multiplier: Self.normalSlotsPerCycle,
            addend: normalPhaseAddend(for: phase),
            count: normal.count
        )
        appendWrappedDefinitions(
            from: normal,
            startIndex: normalStart,
            limit: phase == 0 ? 1 : budget,
            into: &selected,
            seenRequests: &seenRequests
        )
        if phase == 0 {
            let lowStart = wrappedStartIndex(base: cycle, multiplier: 1, addend: 0, count: low.count)
            appendWrappedDefinitions(
                from: low,
                startIndex: lowStart,
                limit: 1,
                into: &selected,
                seenRequests: &seenRequests
            )
        }
        if selected.count < budget {
            let fallbackStart = wrappedStartIndex(
                base: cycle,
                multiplier: 1,
                addend: phase == 0 ? 1 : phase,
                count: low.count
            )
            appendWrappedDefinitions(
                from: low,
                startIndex: fallbackStart,
                limit: budget - selected.count,
                into: &selected,
                seenRequests: &seenRequests
            )
        }
    }

    /// 4周回サイクル内のフェーズに応じた `.normal` 開始オフセット増分を返します。
    ///
    /// 責務: phase 0〜3 に対し `0, 1, 3, 5` の開始オフセット増分を返します。
    /// - Parameter phase: `roundIndex % 4` で得られるフェーズ番号。
    /// - Returns: `cycle * 7` へ加算するフェーズ内開始オフセット。
    private func normalPhaseAddend(for phase: UInt) -> UInt {
        switch phase {
        case 0: return 0
        case 1: return 1
        case 2: return 3
        default: return 5
        }
    }

    /// `UInt` の周回計算を配列長で剰余してから `Int` の開始添字へ変換します。
    ///
    /// 責務: `Int(tick - 1)` 等による符号付き整数オーバーフローを防ぎつつ安全にラップアラウンド開始位置を求めます。
    /// - Parameters:
    ///   - base: `cycle` または `roundIndex` の基準値。
    ///   - multiplier: 基準値に掛ける係数。
    ///   - addend: 加算するフェーズ内オフセット。
    ///   - count: 対象配列の要素数（1以上）。
    /// - Returns: `0..<count` の開始添字。
    private func wrappedStartIndex(base: UInt, multiplier: UInt, addend: UInt, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let modulus = UInt(count)
        let scaled = ((base % modulus) * (multiplier % modulus)) % modulus
        return Int((scaled + (addend % modulus)) % modulus)
    }

    /// 配列の指定開始位置からラップアラウンドしつつ重複のない要素を上限数まで追加します。
    ///
    /// 責務: `OBDPIDRequest` 単位の重複を除外しながら順序を保って候補を蓄積します。
    /// - Parameters:
    ///   - source: 取得元の定義配列。
    ///   - startIndex: 読み出し開始添字。
    ///   - limit: 追加する最大件数。
    ///   - selected: 追加先配列。
    ///   - seenRequests: 既に選択済みの要求集合。
    private func appendWrappedDefinitions(
        from source: [OBDPIDDefinition],
        startIndex: Int,
        limit: Int,
        into selected: inout [OBDPIDDefinition],
        seenRequests: inout Set<OBDPIDRequest>
    ) {
        guard limit > 0, !source.isEmpty else { return }
        var added = 0
        for offset in 0..<source.count {
            guard added < limit else { break }
            let candidate = source[(startIndex + offset) % source.count]
            if seenRequests.insert(candidate.request).inserted {
                selected.append(candidate)
                added += 1
            }
        }
    }
}

