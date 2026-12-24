import Foundation

/// `canonicalMetricKey` を共有する標準PIDと車種専用PIDを標準優先で決定的に統合します。
nonisolated public struct CanonicalMetricResolutionPolicy: Sendable {
    /// ポリシーを生成します。
    ///
    /// 責務: ステートレスな同義指標統合ポリシーを生成します。
    public init() {}

    /// 標準PIDと車種専用PIDから重複指標を解決した採用定義一覧を返します。
    ///
    /// 責務: 廃止済み定義を除外し、同一 `canonicalMetricKey` ごとに手動採用元選択 → 標準PID優先 → 車種専用最優先1件を採用します。
    /// - Parameters:
    ///   - standardDefinitions: 対応確認済みの標準PID定義一覧。
    ///   - vehicleSpecificDefinitions: 対応確認済みの車種専用PID定義一覧。
    ///   - preferences: `canonicalMetricKey` をキーとする手動採用元 `OBDPIDRequest` の辞書（既定は空）。
    /// - Returns: 採用されたPID定義の一覧（入力順・重複キー排除済み）。
    public func resolve(
        standardDefinitions: [OBDPIDDefinition],
        vehicleSpecificDefinitions: [OBDPIDDefinition],
        preferences: [String: OBDPIDRequest] = [:]
    ) -> [OBDPIDDefinition] {
        let activeAll = (standardDefinitions + vehicleSpecificDefinitions).filter { !$0.isDeprecated }
        let normalizedPreferences = normalizePreferences(preferences)
        let grouped = Dictionary(grouping: activeAll) { normalizedKey($0.canonicalMetricKey) ?? "" }

        var chosenKeys: Set<String> = []
        for (metricKey, candidates) in grouped where !metricKey.isEmpty {
            if let preferredRequest = normalizedPreferences[metricKey],
               let preferred = candidates.filter({ $0.request == preferredRequest }).min(by: isHigherPriority(_:_:)) {
                chosenKeys.insert(preferred.definitionKey)
                continue
            }
            let standards = candidates.filter { !$0.isVehicleSpecific }
            if !standards.isEmpty {
                for standard in standards {
                    chosenKeys.insert(standard.definitionKey)
                }
            } else if let winner = candidates.min(by: isHigherPriority(_:_:)) {
                chosenKeys.insert(winner.definitionKey)
            }
        }

        return deduplicated(activeAll: activeAll, chosenKeys: chosenKeys)
    }

    /// 手動採用元辞書のキーを正規化します。
    ///
    /// 責務: 前後空白を除去し空キーを除外した決定的な参照辞書を構築します。
    private func normalizePreferences(_ rawPreferences: [String: OBDPIDRequest]) -> [String: OBDPIDRequest] {
        var normalized: [String: OBDPIDRequest] = [:]
        for key in rawPreferences.keys.sorted() {
            guard let cleanKey = normalizedKey(key), let request = rawPreferences[key] else { continue }
            normalized[cleanKey] = request
        }
        return normalized
    }

    /// 元の出現順を保ちながら、未グループまたは勝者となった定義だけを残します。
    ///
    /// 責務: `definitionKey` 単位の重複を排しつつ安定した出力順序を保ちます。
    private func deduplicated(
        activeAll: [OBDPIDDefinition],
        chosenKeys: Set<String>
    ) -> [OBDPIDDefinition] {
        var seen: Set<String> = []
        var result: [OBDPIDDefinition] = []
        for definition in activeAll {
            let defKey = definition.definitionKey
            guard seen.insert(defKey).inserted else { continue }
            if normalizedKey(definition.canonicalMetricKey) == nil || chosenKeys.contains(defKey) {
                result.append(definition)
            }
        }
        return result
    }

    /// 同一 `canonicalMetricKey` の車種専用候補同士で優先順位を比較します。
    ///
    /// 責務: `.verified` 優先 → `priority` 降順 → `revision` 降順 → `request` 昇順の決定的順序を提供します。
    private func isHigherPriority(_ lhs: OBDPIDDefinition, _ rhs: OBDPIDDefinition) -> Bool {
        if lhs.verificationStatus != rhs.verificationStatus {
            return lhs.verificationStatus == .verified
        }
        if lhs.priority != rhs.priority {
            return lhs.priority > rhs.priority
        }
        if lhs.revision != rhs.revision {
            return lhs.revision > rhs.revision
        }
        return requestTuple(lhs.request) < requestTuple(rhs.request)
    }

    /// 要求識別子を比較可能なタプルへ変換します。
    ///
    /// 責務: `service`, `pid`, `header` の昇順比較キーを構築します。
    private func requestTuple(_ request: OBDPIDRequest) -> (UInt8, UInt16, Int) {
        (request.service, request.pid, request.header.map(Int.init) ?? -1)
    }

    /// 共通指標キーをトリムし、空文字を `nil` として扱います。
    ///
    /// 責務: 前後の空白を除去し未設定同義の空文字を正規化します。
    private func normalizedKey(_ rawKey: String?) -> String? {
        guard let trimmed = rawKey?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
