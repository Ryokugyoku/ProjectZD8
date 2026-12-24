import Foundation
import ZD8Domain

/// 車種専用 PID 初回プローブの候補選別、結果分類、能力統合を担う純粋ヘルパーです。
nonisolated enum VehiclePIDProbePlanner {
    /// 車両別定義一覧から対象車両の有効状態・年式範囲・VIN 接頭辞に適合する候補を抽出します。
    ///
    /// 責務: `transmissionType` を `ANY` ベースで全件許可しつつ、同一要求を改訂番号最大の 1 件へ一意化します。
    /// - Parameters:
    ///   - definitions: 型式一致済み有効定義一覧。
    ///   - modelYear: 登録車両のモデル年。
    ///   - vinPrefix: 登録車両の VIN 文字列。
    /// - Returns: プローブ候補となる一意な車種専用定義配列。
    static func eligibleCandidates(
        from definitions: [OBDPIDDefinition],
        modelYear: Int?,
        vinPrefix: String?
    ) -> [OBDPIDDefinition] {
        let normalizedVIN = vinPrefix?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let filtered = definitions.filter {
            matchesVehicleAttributes($0, modelYear: modelYear, normalizedVIN: normalizedVIN)
        }
        return deduplicateByRequest(filtered)
    }

    /// 観測結果を確定プローブ結果と新規対応 PID 設定へ分類します。
    ///
    /// 責務: `NO DATA` は同セッション生存確認あり時のみ永続非対応とし、タイムアウト・通信失敗・NRC 22 は未確定のまま残します。
    /// - Parameters:
    ///   - candidates: プローブ対象の定義一覧。
    ///   - observed: 通信境界から返された要求別観測結果。
    ///   - vehicleID: 対象の車両識別子。
    ///   - excluding: 既に登録済みの要求集合。
    ///   - hasSessionPositiveResponse: 同セッション内で ECU 稼働が確認できているか。
    ///   - probedAt: 確定日時。
    /// - Returns: 保存対象の確定プローブ結果と新規追加すべき対応 PID 設定。
    static func classifyOutcomes(
        candidates: [OBDPIDDefinition],
        observed: [OBDPIDRequest: OBDPIDSpecificTransportOutcome],
        vehicleID: VehicleID,
        excluding: Set<OBDPIDRequest>,
        hasSessionPositiveResponse: Bool,
        probedAt: Date
    ) -> (outcomes: [VehiclePIDProbeOutcome], capabilities: [VehiclePIDCapability]) {
        var outcomes: [VehiclePIDProbeOutcome] = []
        var capabilities: [VehiclePIDCapability] = []
        for definition in candidates {
            guard let outcome = observed[definition.request],
                  let kind = outcomeKind(for: outcome, hasSessionPositiveResponse: hasSessionPositiveResponse) else {
                continue
            }
            outcomes.append(
                VehiclePIDProbeOutcome(
                    vehicleID: vehicleID,
                    request: definition.request,
                    outcomeKind: kind,
                    probedRevision: definition.revision,
                    probedAt: probedAt
                )
            )
            if kind == .supported && !excluding.contains(definition.request) {
                capabilities.append(
                    VehiclePIDCapability(
                        vehicleID: vehicleID,
                        request: definition.request,
                        isCollectionEnabled: true,
                        discoveredAt: probedAt
                    )
                )
            }
        }
        return (outcomes, capabilities)
    }

    /// 観測結果が ECU 稼働中の証拠（正応答または確定 NRC）かどうかを判定します。
    ///
    /// 責務: `NO DATA` 永続確定を許可するためのセッション生存証拠判定を提供します。
    static func isAliveEvidence(_ outcome: OBDPIDSpecificTransportOutcome) -> Bool {
        switch outcome {
        case .responded:
            return true
        case let .negativeResponse(nrc):
            return nrc.isPermanentUnsupported
        default:
            return false
        }
    }

    /// 既存能力配列へ新規追加分を重複なく結合します。
    ///
    /// 責務: 複合識別子単位で一意な能力配列を返します。
    static func mergingCapabilities(
        _ existing: [VehiclePIDCapability],
        with added: [VehiclePIDCapability]
    ) -> [VehiclePIDCapability] {
        var seen = Set(existing.map(\.id))
        var merged = existing
        for item in added where seen.insert(item.id).inserted {
            merged.append(item)
        }
        return merged
    }

    /// Service・PID・送信ヘッダー順の安定ソートキーを返します。
    ///
    /// 責務: 16bit DID と送信ヘッダーを含む決定的な並び順を提供します。
    static func sortTuple(_ request: OBDPIDRequest) -> (UInt8, UInt16, Int) {
        (request.service, request.pid, request.header.map(Int.init) ?? -1)
    }

    /// 1 件の拡張定義が対象車両の有効状態・年式範囲・VIN 接頭辞に適合するか判定します。
    ///
    /// 責務: `transmissionType` を `ANY` ベースで全件許可しつつ、明示的な年式・VIN 範囲外候補を除外します。
    private static func matchesVehicleAttributes(
        _ definition: OBDPIDDefinition,
        modelYear: Int?,
        normalizedVIN: String?
    ) -> Bool {
        guard !definition.isDeprecated, definition.isVehicleSpecific else { return false }
        if let modelYear, !matchesModelYear(definition, year: modelYear) { return false }
        if let requiredPrefix = definition.vinPrefix?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
           !requiredPrefix.isEmpty,
           let normalizedVIN, !normalizedVIN.isEmpty {
            return normalizedVIN.hasPrefix(requiredPrefix)
        }
        return true
    }

    /// モデル年式の上下限条件と車両モデル年の一致を判定します。
    ///
    /// 責務: `modelYearFrom`〜`modelYearTo` の開端/閉端範囲チェックを分離します。
    private static func matchesModelYear(_ definition: OBDPIDDefinition, year: Int) -> Bool {
        if let from = definition.modelYearFrom, year < from { return false }
        if let to = definition.modelYearTo, year > to { return false }
        return true
    }

    /// Transport 観測を永続確定種別へ変換します（未確定ケースは `nil`）。
    ///
    /// 責務: `NO DATA` 安全弁と永続 NRC（`0x11` / `0x31`）のみ確定対象とし、一時エラーを未確定へ残します。
    private static func outcomeKind(
        for outcome: OBDPIDSpecificTransportOutcome,
        hasSessionPositiveResponse: Bool
    ) -> VehiclePIDProbeOutcomeKind? {
        switch outcome {
        case .responded:
            return .supported
        case .negativeResponse(.serviceNotSupported):
            return .unsupportedNRC11
        case .negativeResponse(.requestOutOfRange):
            return .unsupportedNRC31
        case .noData:
            return hasSessionPositiveResponse ? .noData : nil
        case .negativeResponse, .rejected, .timedOut, .cancelled, .transportFailure, .malformed:
            return nil
        }
    }

    /// 同一 `request` を持つ候補から改訂番号最大の 1 件のみを残します。
    ///
    /// 責務: 複数条件定義が重複候補になった場合の重複送信を防ぎます。
    private static func deduplicateByRequest(_ definitions: [OBDPIDDefinition]) -> [OBDPIDDefinition] {
        var bestByRequest: [OBDPIDRequest: OBDPIDDefinition] = [:]
        var orderedKeys: [OBDPIDRequest] = []
        for definition in definitions {
            let key = definition.request
            if let existing = bestByRequest[key] {
                if definition.revision > existing.revision { bestByRequest[key] = definition }
            } else {
                bestByRequest[key] = definition
                orderedKeys.append(key)
            }
        }
        return orderedKeys.compactMap { bestByRequest[$0] }
    }
}
