import Foundation
import ZD8Domain

/// PID定義DBから取得ループの読取対象を選び、PID通信セッションの終了を取得境界へ伝えます。
///
/// 型名は旧来の一括読取の名残です。実車からの読取と数値化・Raw保存は取得ループ(`LiveTelemetryAcquisitionLoop`)と
/// 取得記録(`ConnectionSessionAcquisitionRecorder`)が担い、この型は読取対象の定義を選ぶことと終了の通知だけを行います。
struct ReadMajorOBDPIDsUseCase {
    /// 読取対象を取得するPID定義永続化境界です。
    private let definitionRepository: any OBDPIDDefinitionRepository
    /// PID通信セッションの終了を伝える取得境界です。
    private let telemetry: any OBDPIDTelemetryPort
    /// `canonicalMetricKey` に基づく標準優先統合ポリシーです。
    private let resolutionPolicy = CanonicalMetricResolutionPolicy()

    /// PID定義Repositoryと取得境界を固定します。
    ///
    /// 責務: 読取対象の定義の取得元と、PID通信セッションの終了先を保持します。
    /// - Parameters:
    ///   - definitionRepository: 読取時点のPID定義一覧を返す永続化境界。
    ///   - telemetry: PID通信セッションを持つ取得境界。
    init(definitionRepository: any OBDPIDDefinitionRepository, telemetry: any OBDPIDTelemetryPort) {
        self.definitionRepository = definitionRepository
        self.telemetry = telemetry
    }

    /// DB登録済みの全PID定義を読み込みます。
    ///
    /// 責務: 現在のPID定義永続化状態を空でない読取対象一覧へ変換します。
    /// - Returns: Service/PID順のPID定義一覧。
    /// - Throws: PID定義読込に失敗した場合または一覧が空の場合は `OBDPIDTelemetryError.definitionCatalogUnavailable`。
    func loadDefinitions() throws -> [OBDPIDDefinition] {
        let definitions: [OBDPIDDefinition]
        do {
            definitions = try definitionRepository.activeDefinitions()
        } catch {
            throw OBDPIDTelemetryError.definitionCatalogUnavailable
        }
        let decodable = definitions.filter { !$0.isDeprecated && $0.isDecodable }
        guard !decodable.isEmpty else {
            throw OBDPIDTelemetryError.definitionCatalogUnavailable
        }
        return decodable
    }

    /// 車両設定で収集有効な対応PIDに一致する数値化可能定義を読み込み、`canonicalMetricKey` 統合を適用します。
    ///
    /// 責務: 車両型式・年式に適合し収集有効な定義へ絞り込み、`request` 単位一意化と標準PID優先のフォールバック統合を適用します。
    /// - Parameters:
    ///   - capabilities: 車両で確認済みの対応PID設定。
    ///   - vehicleModelCode: 対象車両の確認済み型式コード。`nil` 時は車種専用定義を除外します。
    ///   - modelYear: 対象車両のモデル年。
    /// - Returns: 収集有効かつ重複のない統合済み数値化可能定義一覧。
    /// - Throws: PIDカタログ読込に失敗した場合または対象が空の場合のエラー。
    func loadDefinitions(
        for capabilities: [VehiclePIDCapability],
        vehicleModelCode: String? = nil,
        modelYear: Int? = nil
    ) throws -> [OBDPIDDefinition] {
        let enabled = Set(capabilities.filter(\.isCollectionEnabled).map(\.id.request))
        let candidates = try loadDefinitions().filter { enabled.contains($0.request) }
        let normalizedCode = VehicleConnectionMatchingPolicy().normalizedModelCode(vehicleModelCode)
        let standards = Self.uniqueByRequest(candidates.filter { !$0.isVehicleSpecific })
        let vehicleSpecifics: [OBDPIDDefinition]
        if let normalizedCode {
            let matching = candidates.filter {
                Self.matchesVehicleScope($0, modelCode: normalizedCode, modelYear: modelYear)
            }
            vehicleSpecifics = Self.uniqueByRequest(matching)
        } else {
            vehicleSpecifics = []
        }
        let resolved = Self.uniqueByRequest(
            resolutionPolicy.resolve(
                standardDefinitions: standards,
                vehicleSpecificDefinitions: vehicleSpecifics
            )
        )
        guard !resolved.isEmpty else { throw OBDPIDTelemetryError.definitionCatalogUnavailable }
        return resolved
    }

    /// 未登録車両で、ECUが対応を返した標準PIDに一致する数値化可能定義を読み込みます。
    ///
    /// 責務: 車種専用定義を除き、対応PIDビットマップで対応が示されたService/PIDの有効定義だけを返します。
    /// - Parameter supported: ECUが対応を返した標準PID。
    /// - Returns: 対応が示されたService/PIDの標準定義。
    /// - Throws: PIDカタログ読込に失敗した場合または対象が空の場合は `OBDPIDTelemetryError.definitionCatalogUnavailable`。
    func loadStandardDefinitions(supported: [OBDPIDRequest]) throws -> [OBDPIDDefinition] {
        let supportedSet = Set(supported)
        let standards = Self.uniqueByRequest(
            try loadDefinitions().filter {
                !$0.isVehicleSpecific && supportedSet.contains($0.request)
            }
        )
        let resolved = resolutionPolicy.resolve(standardDefinitions: standards, vehicleSpecificDefinitions: [])
        guard !resolved.isEmpty else { throw OBDPIDTelemetryError.definitionCatalogUnavailable }
        return resolved
    }

    /// 車種専用定義が対象車両の正規化型式コードおよびモデル年式範囲に適合するかを判定します。
    ///
    /// 責務: 複数車種の定義共存時に他型式・対象外年式の定義が混入するのを防ぎます。
    private static func matchesVehicleScope(
        _ definition: OBDPIDDefinition,
        modelCode: String,
        modelYear: Int?
    ) -> Bool {
        guard definition.isVehicleSpecific,
              VehicleConnectionMatchingPolicy().normalizedModelCode(definition.vehicleModelCode) == modelCode else {
            return false
        }
        if let modelYear {
            if let from = definition.modelYearFrom, modelYear < from { return false }
            if let to = definition.modelYearTo, modelYear > to { return false }
        }
        return true
    }

    /// 同一 `OBDPIDRequest` の定義を検証状態・優先度・改訂番号・識別キー順で 1 件へ一意化します。
    ///
    /// 責務: マニフェスト作成時の `duplicateCapabilityEvidence` を構造的に防止します。
    private static func uniqueByRequest(_ definitions: [OBDPIDDefinition]) -> [OBDPIDDefinition] {
        var bestByRequest: [OBDPIDRequest: OBDPIDDefinition] = [:]
        var orderedRequests: [OBDPIDRequest] = []
        for definition in definitions {
            let key = definition.request
            if let existing = bestByRequest[key] {
                if isHigherPriority(definition, over: existing) {
                    bestByRequest[key] = definition
                }
            } else {
                bestByRequest[key] = definition
                orderedRequests.append(key)
            }
        }
        return orderedRequests.compactMap { bestByRequest[$0] }
    }

    /// 同一要求キーの 2 定義で優先採用すべき定義を判定します。
    ///
    /// 責務: `.verified` 優先 → `priority` 降順 → `revision` 降順 → `definitionKey` 昇順で決定的に選択します。
    private static func isHigherPriority(_ lhs: OBDPIDDefinition, over rhs: OBDPIDDefinition) -> Bool {
        if lhs.verificationStatus != rhs.verificationStatus {
            return lhs.verificationStatus == .verified
        }
        if lhs.priority != rhs.priority {
            return lhs.priority > rhs.priority
        }
        if lhs.revision != rhs.revision {
            return lhs.revision > rhs.revision
        }
        return lhs.definitionKey < rhs.definitionKey
    }

    /// 現在のPID通信セッションを終了します。
    ///
    /// 責務: 注入済みPID取得境界へ接続資源の終了を通知します。
    func endSession() async {
        await telemetry.endSession()
    }
}
