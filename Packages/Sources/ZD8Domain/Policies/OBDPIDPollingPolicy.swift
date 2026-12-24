/// 応答駆動ポーリングの各周回で照会するPIDの優先順位と3段階間引き周期を決定します。
///
/// 周回は固定時間間隔ではなく、前の周回の全要求が応答または失敗で終わった時点で次へ進みます。
nonisolated public struct OBDPIDPollingPolicy: Sendable {
    /// 高頻度更新する標準OBD用途PIDです。
    private static let highPriorityRequests: Set<OBDPIDRequest> = [
        OBDPIDRequest(service: 0x01, pid: 0x04),
        OBDPIDRequest(service: 0x01, pid: 0x0C),
        OBDPIDRequest(service: 0x01, pid: 0x0D),
        OBDPIDRequest(service: 0x01, pid: 0x11)
    ]

    /// 対応済みPIDから現在の周回で照会する定義を選びます。
    ///
    /// 責務: `.high`（および標準高優先4件）を毎周回、`.normal` を8周回ごと、`.low` を32周回ごとに含む読取順へ変換します。
    /// - Parameters:
    ///   - definitions: 初回探索で応答が確認できたPID定義。
    ///   - tick: 応答駆動の周回番号。0から始まり、前の周回の全要求が終わるたびに1増えます。
    /// - Returns: 高優先・通常・低頻度の順に整列した今回の読取対象。
    public func definitionsToPoll(from definitions: [OBDPIDDefinition], tick: UInt) -> [OBDPIDDefinition] {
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

        var selected = high
        if tick.isMultiple(of: 8) || high.isEmpty {
            selected.append(contentsOf: normal)
        }
        if tick.isMultiple(of: 32) || (high.isEmpty && normal.isEmpty) {
            selected.append(contentsOf: low)
        }
        return selected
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
}

