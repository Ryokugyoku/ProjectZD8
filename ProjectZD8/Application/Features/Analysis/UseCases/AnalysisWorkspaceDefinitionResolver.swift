import CryptoKit
import Foundation
import ZD8Domain

/// 車両属性と手動採用元設定を考慮した PID 定義解決・動的抽出集合・決定論的キャッシュダイジェストを提供します。
nonisolated enum AnalysisWorkspaceDefinitionResolver {
    /// 定義解決に使用する対象車両の属性コンテキストです。
    struct VehicleContext: Equatable, Sendable {
        /// 正規化済み車両型式コードです。
        let vehicleModelCode: String?
        /// モデル年式です。
        let modelYear: Int?
        /// 正規化済み VIN 文字列です。
        let vinPrefix: String?
        /// トランスミッション区分フィルタです。
        let transmissionType: OBDPIDTransmissionFilter?

        /// 登録車両プロフィールと任意の補完型式から車両属性コンテキストを生成します。
        ///
        /// 責務: `VehicleProfile` の型式・年式・VIN・駆動設定から定義照合用の属性を安全に抽出します。
        init(
            vehicle: VehicleProfile? = nil,
            fallbackModelCode: String? = nil,
            explicitModelYear: Int? = nil,
            explicitVINPrefix: String? = nil,
            explicitTransmissionType: OBDPIDTransmissionFilter? = nil
        ) {
            let matching = VehicleConnectionMatchingPolicy()
            self.vehicleModelCode = matching.vehicleModelCode(vehicle: vehicle)
                ?? matching.normalizedModelCode(fallbackModelCode)
            self.modelYear = explicitModelYear ?? vehicle?.modelYear
            self.vinPrefix = matching.normalizedIdentifier(explicitVINPrefix ?? vehicle?.vin)
            if let explicitTransmissionType {
                self.transmissionType = explicitTransmissionType
            } else if vehicle?.analysisPreferences?.transmissionProfile?.mode == .cvt {
                self.transmissionType = .cvt
            } else {
                self.transmissionType = nil
            }
        }
    }

    /// 既存の 5 系統物理解析が最低限参照する標準・旧互換 OBD Service/PID の基準集合です。
    static let baselineRequiredPIDRequests: Set<OBDPIDRequest> = [
        OBDPIDRequest(service: 0x01, pid: 0x04), OBDPIDRequest(service: 0x01, pid: 0x05),
        OBDPIDRequest(service: 0x01, pid: 0x06), OBDPIDRequest(service: 0x01, pid: 0x07),
        OBDPIDRequest(service: 0x01, pid: 0x08), OBDPIDRequest(service: 0x01, pid: 0x09),
        OBDPIDRequest(service: 0x01, pid: 0x0B), OBDPIDRequest(service: 0x01, pid: 0x0C),
        OBDPIDRequest(service: 0x01, pid: 0x0D), OBDPIDRequest(service: 0x01, pid: 0x0E),
        OBDPIDRequest(service: 0x01, pid: 0x10), OBDPIDRequest(service: 0x01, pid: 0x11),
        OBDPIDRequest(service: 0x01, pid: 0x14), OBDPIDRequest(service: 0x01, pid: 0x15),
        OBDPIDRequest(service: 0x01, pid: 0x18), OBDPIDRequest(service: 0x01, pid: 0x19),
        OBDPIDRequest(service: 0x01, pid: 0x21), OBDPIDRequest(service: 0x01, pid: 0x24),
        OBDPIDRequest(service: 0x01, pid: 0x25), OBDPIDRequest(service: 0x01, pid: 0x31),
        OBDPIDRequest(service: 0x01, pid: 0x34), OBDPIDRequest(service: 0x01, pid: 0x35),
        OBDPIDRequest(service: 0x01, pid: 0x42), OBDPIDRequest(service: 0x01, pid: 0x43),
        OBDPIDRequest(service: 0x01, pid: 0x44), OBDPIDRequest(service: 0x01, pid: 0x45),
        OBDPIDRequest(service: 0x01, pid: 0x46), OBDPIDRequest(service: 0x01, pid: 0x47),
        OBDPIDRequest(service: 0x01, pid: 0x48), OBDPIDRequest(service: 0x01, pid: 0x49),
        OBDPIDRequest(service: 0x01, pid: 0x4A), OBDPIDRequest(service: 0x01, pid: 0x4B),
        OBDPIDRequest(service: 0x01, pid: 0x4C), OBDPIDRequest(service: 0x01, pid: 0x5A),
        OBDPIDRequest(service: 0x01, pid: 0x5C), OBDPIDRequest(service: 0x01, pid: 0x5E),
        OBDPIDRequest(service: 0x21, pid: 0x17)
    ]

    /// 基準集合と解決済み有効定義・実験的確認定義を結合した動的抽出対象 PID 集合を返します。
    ///
    /// 責務: `canonicalMetricKey` を持つ有効定義・`.experimental` 確認用定義・旧 `0x21 0x17` を動的に結合し、`.localCustom` を除外します。
    static func requiredPIDRequests(
        from resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> Set<OBDPIDRequest> {
        var requests = baselineRequiredPIDRequests
        for definition in resolvedDefinitions.values
        where !definition.isDeprecated && definition.originKind != .localCustom {
            let hasCanonical = normalizedKey(definition.canonicalMetricKey) != nil
            if (definition.isDecodable && hasCanonical) || definition.verificationStatus == .experimental {
                requests.insert(definition.request)
            }
        }
        return requests
    }

    /// 車両属性を反映し、`!isDeprecated`・`.verified`・条件特異性・`priority`・`revision` 順で定義マップを構築します。
    ///
    /// 責務: 複数車種や年式・VIN・変速機別の定義が共存しても対象車両に適合する 1 件へ決定的に解決します。
    static func definitionLookup(
        from definitions: [OBDPIDDefinition],
        vehicleContext: VehicleContext? = nil
    ) -> [OBDPIDRequest: OBDPIDDefinition] {
        let matchingPolicy = VehicleConnectionMatchingPolicy()
        var resolved: [OBDPIDRequest: OBDPIDDefinition] = [:]
        for definition in definitions {
            if let vehicleContext, !matchesContext(definition, context: vehicleContext, matchingPolicy: matchingPolicy) {
                continue
            }
            let key = definition.request
            guard let existing = resolved[key] else {
                resolved[key] = definition
                continue
            }
            if isPreferred(definition, over: existing, context: vehicleContext) {
                resolved[key] = definition
            }
        }
        return resolved
    }

    /// 手動採用元設定配列を `canonicalMetricKey` キーの辞書へ変換します。
    ///
    /// 責務: 前後空白を除去した安定キーで手動採用元 PID を参照できるようにします。
    static func preferenceDictionary(
        from preferences: [CanonicalMetricPreference]
    ) -> [String: OBDPIDRequest] {
        var dictionary: [String: OBDPIDRequest] = [:]
        for preference in preferences {
            guard let key = normalizedKey(preference.canonicalMetricKey) else { continue }
            dictionary[key] = preference.preferredRequest
        }
        return dictionary
    }

    /// 同一セッション Raw に同義指標が混在する場合に集計対象とする単一 `OBDPIDRequest` 集合を解決します。
    ///
    /// 責務: 廃止定義・`.experimental`・`.localCustom` を除外した上で、`CanonicalMetricPreference` → 標準 → 拡張で重複を排除します。
    static func resolveSessionAdoptedRequests(
        for requests: Set<OBDPIDRequest>,
        definitions: [OBDPIDRequest: OBDPIDDefinition],
        preferences: [String: OBDPIDRequest]
    ) -> Set<OBDPIDRequest> {
        let legacyATF = OBDPIDRequest(service: 0x21, pid: 0x17)
        let normalizedPrefs = Dictionary(
            preferences.compactMap { k, v in normalizedKey(k).map { ($0, v) } },
            uniquingKeysWith: { _, latest in latest }
        )
        var adopted: Set<OBDPIDRequest> = []
        var grouped: [String: [OBDPIDRequest]] = [:]

        for request in requests {
            let def = definitions[request]
            if let def, !(!def.isDeprecated && def.verificationStatus == .verified && def.originKind != .localCustom) {
                continue
            }
            let explicitKey = normalizedKey(def?.canonicalMetricKey)
            let metricKey = explicitKey ?? (request == legacyATF ? CanonicalMetricKey.atFluidTemperature.rawValue : nil)
            if let metricKey {
                grouped[metricKey, default: []].append(request)
            } else {
                adopted.insert(request)
            }
        }

        for (metricKey, candidates) in grouped {
            if let chosen = selectPreferredRequest(
                in: candidates,
                metricKey: metricKey,
                definitions: definitions,
                preferences: normalizedPrefs
            ) {
                adopted.insert(chosen)
            }
        }
        return adopted
    }

    /// セッション Raw に出現する各 `OBDPIDRequest` と解決済み定義状態から決定論的 64bit ダイジェストを算出します。
    ///
    /// 責務: 定義の追加・改訂・昇格・廃止・由来変更・数式変更を長さ境界付き `SHA256` 先頭 64bit で検知します。
    static func definitionDigest(
        for requests: Set<OBDPIDRequest>,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> UInt64 {
        var hasher = SHA256()
        feedString("definition-digest-v1", into: &hasher)
        let sortedRequests = requests.sorted { requestTuple($0) < requestTuple($1) }
        for request in sortedRequests {
            feedString("\(request.service):\(request.pid):\(request.header.map(Int.init) ?? -1)", into: &hasher)
            if let def = definitions[request] {
                feedString(def.definitionKey, into: &hasher)
                feedString(
                    "\(def.revision):\(def.verificationStatus.rawValue):\(def.originKind.rawValue):\(def.isDeprecated ? 1 : 0)",
                    into: &hasher
                )
                feedString(def.formula ?? "", into: &hasher)
            } else {
                feedString("<missing>", into: &hasher)
            }
        }
        return digestPrefix64(hasher.finalize())
    }

    /// 車両の手動採用元設定全量から決定論的 64bit ダイジェストを算出します。
    ///
    /// 責務: `canonicalMetricKey` 昇順ソート列から長さ境界付き `SHA256` 先頭 64bit を生成します。
    static func metricPreferencesDigest(preferenceMap: [String: OBDPIDRequest]) -> UInt64 {
        var hasher = SHA256()
        feedString("metric-prefs-v1", into: &hasher)
        let entries = preferenceMap
            .compactMap { key, req in normalizedKey(key).map { ($0, req) } }
            .sorted {
                if $0.0 != $1.0 { return $0.0 < $1.0 }
                return requestTuple($0.1) < requestTuple($1.1)
            }
        for (key, req) in entries {
            feedString(key, into: &hasher)
            feedString("\(req.service):\(req.pid):\(req.header.map(Int.init) ?? -1)", into: &hasher)
        }
        return digestPrefix64(hasher.finalize())
    }

    /// 車両の定義適合性（型式・年式・VIN 接頭辞・変速機区分）を判定します。
    ///
    /// 責務: 標準 PID を常に許可し、条件付き定義のみ対象車両属性と照合します。
    private static func matchesContext(
        _ definition: OBDPIDDefinition,
        context: VehicleContext,
        matchingPolicy: VehicleConnectionMatchingPolicy
    ) -> Bool {
        matchesScopeAndTransmission(definition, context: context, matchingPolicy: matchingPolicy)
            && matchesModelYearAndVIN(definition, context: context)
    }

    /// 型式スコープと変速機区分の一致を判定します。
    ///
    /// 責務: 対象車両と異なる型式専用定義および異なる変速機指定定義を除外します。
    private static func matchesScopeAndTransmission(
        _ definition: OBDPIDDefinition,
        context: VehicleContext,
        matchingPolicy: VehicleConnectionMatchingPolicy
    ) -> Bool {
        let txMismatch = context.transmissionType != nil
            && context.transmissionType != .any
            && definition.transmissionType != .any
            && definition.transmissionType != context.transmissionType
        if txMismatch { return false }
        if definition.isVehicleSpecific, let targetModel = context.vehicleModelCode {
            return matchingPolicy.normalizedModelCode(definition.vehicleModelCode) == targetModel
        }
        return true
    }

    /// モデル年式範囲と VIN 接頭辞の一致を判定します。
    ///
    /// 責務: 年式範囲外および VIN 接頭辞不一致の定義を除外します。
    private static func matchesModelYearAndVIN(
        _ definition: OBDPIDDefinition,
        context: VehicleContext
    ) -> Bool {
        if let modelYear = context.modelYear {
            if let from = definition.modelYearFrom, modelYear < from { return false }
            if let to = definition.modelYearTo, modelYear > to { return false }
        }
        if let requiredVIN = normalizedKey(definition.vinPrefix)?.uppercased(),
           let vehicleVIN = context.vinPrefix {
            return vehicleVIN.hasPrefix(requiredVIN)
        }
        return true
    }

    /// 同一 `OBDPIDRequest` 候補間で優先採用すべき定義を判定します。
    ///
    /// 責務: 非廃止・検証済みかつ非 `.localCustom`・条件特異性・優先度・改訂番号・識別キーの決定論的優先順位で選択します。
    private static func isPreferred(
        _ candidate: OBDPIDDefinition,
        over existing: OBDPIDDefinition,
        context: VehicleContext?
    ) -> Bool {
        if candidate.isDeprecated != existing.isDeprecated {
            return !candidate.isDeprecated
        }
        let candidateAllowed = candidate.verificationStatus == .verified && candidate.originKind != .localCustom
        let existingAllowed = existing.verificationStatus == .verified && existing.originKind != .localCustom
        if candidateAllowed != existingAllowed {
            return candidateAllowed
        }
        if candidate.verificationStatus != existing.verificationStatus {
            return candidate.verificationStatus == .verified
        }
        let candidateSpecificity = specificityScore(for: candidate, context: context)
        let existingSpecificity = specificityScore(for: existing, context: context)
        if candidateSpecificity != existingSpecificity {
            return candidateSpecificity > existingSpecificity
        }
        if candidate.priority != existing.priority {
            return candidate.priority > existing.priority
        }
        if candidate.revision != existing.revision {
            return candidate.revision > existing.revision
        }
        return candidate.definitionKey < existing.definitionKey
    }

    /// 車両属性コンテキストに対する定義の条件特異性スコアを算出します。
    ///
    /// 責務: VIN 接頭辞・年式範囲・変速機限定の一致度が高い定義をより優先させます。
    private static func specificityScore(
        for definition: OBDPIDDefinition,
        context: VehicleContext?
    ) -> Int {
        var score = 0
        if normalizedKey(definition.vinPrefix) != nil { score += 4 }
        if definition.modelYearFrom != nil || definition.modelYearTo != nil { score += 2 }
        if definition.transmissionType != .any {
            score += (context?.transmissionType == definition.transmissionType) ? 2 : 1
        }
        return score
    }

    /// 同義指標グループ内から単一の採用 `OBDPIDRequest` を選出します。
    ///
    /// 責務: 手動採用元 → 標準 PID → 拡張有効 PID → 旧互換 `0x21 0x17` の優先順で 1 件を選びます。
    private static func selectPreferredRequest(
        in candidates: [OBDPIDRequest],
        metricKey: String,
        definitions: [OBDPIDRequest: OBDPIDDefinition],
        preferences: [String: OBDPIDRequest]
    ) -> OBDPIDRequest? {
        if let preferred = preferences[metricKey], candidates.contains(preferred) {
            return preferred
        }
        return candidates.min { lhs, rhs in
            let lhsRank = candidateRank(for: lhs, definition: definitions[lhs])
            let rhsRank = candidateRank(for: rhs, definition: definitions[rhs])
            if lhsRank != rhsRank { return lhsRank < rhsRank }
            return requestTuple(lhs) < requestTuple(rhs)
        }
    }

    /// 同義指標候補の採用ランク（小さいほど優先）を返します。
    ///
    /// 責務: 標準 `.verified` → 非廃止拡張 `.verified` → 旧互換 / 非推奨 / 実験的・独自 の順を決定します。
    private static func candidateRank(
        for request: OBDPIDRequest,
        definition: OBDPIDDefinition?
    ) -> (Int, Int, Int, Int) {
        let isDeprecated = definition?.isDeprecated ?? false
        let isDisallowedOriginOrStatus = definition.map {
            $0.verificationStatus != .verified || $0.originKind == .localCustom
        } ?? false
        let isStandard = request.service == 0x01 && request.header == nil && !(definition?.isVehicleSpecific ?? false)
        let isLegacyATF = request == OBDPIDRequest(service: 0x21, pid: 0x17)
        let tier: Int
        if isDisallowedOriginOrStatus {
            tier = 4
        } else if isDeprecated || isLegacyATF {
            tier = 3
        } else if isStandard {
            tier = 0
        } else {
            tier = 1
        }
        let priorityPenalty = -(definition?.priority ?? 0)
        let revisionPenalty = -(definition?.revision ?? 0)
        return (tier, isDeprecated ? 1 : 0, priorityPenalty, revisionPenalty)
    }

    /// `SHA256.Digest` の先頭 8 バイトを固定エンディアン `UInt64` へ変換します。
    ///
    /// 責務: プロセス非依存・決定論的な 64bit 指紋値を返します。
    private static func digestPrefix64(_ digest: SHA256.Digest) -> UInt64 {
        var value: UInt64 = 0
        for byte in digest.prefix(8) {
            value = (value << 8) | UInt64(byte)
        }
        return value
    }

    /// 文字列長（8 バイト little-endian）と UTF-8 バイト列を順にハッシュへ投入します。
    ///
    /// 責務: 要素連結による境界衝突を防ぎます。
    private static func feedString(_ value: String, into hasher: inout SHA256) {
        let data = Data(value.utf8)
        var length = UInt64(data.count).littleEndian
        withUnsafeBytes(of: &length) { hasher.update(bufferPointer: $0) }
        hasher.update(data: data)
    }

    /// 空文字を除外して前後空白をトリムします。
    ///
    /// 責務: 正規化済み文字列または `nil` を返します。
    private static func normalizedKey(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    /// `OBDPIDRequest` の決定論的比較タプルを返します。
    ///
    /// 責務: `service` / `pid` / `header` の昇順比較キーを提供します。
    private static func requestTuple(_ request: OBDPIDRequest) -> (UInt8, UInt16, Int) {
        (request.service, request.pid, request.header.map(Int.init) ?? -1)
    }
}
