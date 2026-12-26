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
    /// 車両単位の共通指標手動採用元設定を取得する境界です。
    private let metricPreferenceRepository: (any VehiclePIDMetricPreferenceRepository)?
    /// `canonicalMetricKey` に基づく標準優先統合ポリシーです。
    private let resolutionPolicy = CanonicalMetricResolutionPolicy()

    /// PID定義Repositoryと取得境界を固定します。
    ///
    /// 責務: 読取対象の定義・採用元選択の取得元と、PID通信セッションの終了先を保持します。
    /// - Parameters:
    ///   - definitionRepository: 読取時点のPID定義一覧を返す永続化境界。
    ///   - telemetry: PID通信セッションを持つ取得境界。
    ///   - metricPreferenceRepository: 車両単位の共通指標手動採用元選択の保存先（未設定時は標準優先）。
    init(
        definitionRepository: any OBDPIDDefinitionRepository,
        telemetry: any OBDPIDTelemetryPort,
        metricPreferenceRepository: (any VehiclePIDMetricPreferenceRepository)? = nil
    ) {
        self.definitionRepository = definitionRepository
        self.telemetry = telemetry
        self.metricPreferenceRepository = metricPreferenceRepository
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
    /// 責務: 車両型式・年式および実験的PID収集許可（`resolve` 前に `.experimental` を除外し同義 `.verified` へフォールバック）へ絞り込み、
    /// `request` 単位一意化と手動採用元選択・標準PID優先のフォールバック統合を適用します。
    /// - Parameters:
    ///   - capabilities: 車両で確認済みの対応PID設定。
    ///   - vehicleModelCode: 対象車両の確認済み型式コード。`nil` 時は車種専用定義を除外します。
    ///   - modelYear: 対象車両のモデル年。
    ///   - vehicleID: 採用元設定の参照先車両ID。省略時は `capabilities` 先頭要素の車両IDを使用します。
    ///   - metricPreferences: 明示的に注入された採用元選択辞書。`nil` 時は `metricPreferenceRepository` から読み込みます。
    ///   - collectsExperimentalPIDs: `.experimental` 定義を収集対象に含めるかどうか（既定は `false`）。
    /// - Returns: 収集有効かつ重複のない統合済み数値化可能定義一覧。
    /// - Throws: PIDカタログまたは採用元設定の読込に失敗した場合、または対象が空の場合にエラーを送出します
    ///   （収集有効かつ車両条件一致の候補が `.experimental` のみで通常走行モードの場合は `OBDPIDTelemetryError.onlyExperimentalPIDsSelectable`、
    ///   それ以外のカタログ不可・対象なし時は `OBDPIDTelemetryError.definitionCatalogUnavailable`）。
    func loadDefinitions(
        for capabilities: [VehiclePIDCapability],
        vehicleModelCode: String? = nil,
        modelYear: Int? = nil,
        vehicleID: VehicleID? = nil,
        metricPreferences: [String: OBDPIDRequest]? = nil,
        collectsExperimentalPIDs: Bool = false
    ) throws -> [OBDPIDDefinition] {
        let enabled = Set(capabilities.filter(\.isCollectionEnabled).map(\.id.request))
        let catalogDefinitions = try loadDefinitions()
        let normalizedCode = VehicleConnectionMatchingPolicy().normalizedModelCode(vehicleModelCode)
        let standardsCandidates = catalogDefinitions.filter { enabled.contains($0.request) && !$0.isVehicleSpecific }
        let vehicleSpecificCandidates = normalizedCode.map { code in
            catalogDefinitions.filter {
                enabled.contains($0.request)
                    && Self.matchesVehicleScope($0, modelCode: code, modelYear: modelYear)
            }
        } ?? []
        let scopedCandidates = standardsCandidates + vehicleSpecificCandidates
        let standards = Self.uniqueByRequest(
            standardsCandidates.filter { collectsExperimentalPIDs || $0.verificationStatus != .experimental }
        )
        let vehicleSpecifics = Self.uniqueByRequest(
            vehicleSpecificCandidates.filter { collectsExperimentalPIDs || $0.verificationStatus != .experimental }
        )
        let resolvedPreferences = try resolveMetricPreferences(
            explicit: metricPreferences,
            vehicleID: vehicleID ?? capabilities.first?.id.vehicleID
        )
        let resolved = Self.uniqueByRequest(
            resolutionPolicy.resolve(
                standardDefinitions: standards,
                vehicleSpecificDefinitions: vehicleSpecifics,
                preferences: resolvedPreferences
            )
        )
        guard !resolved.isEmpty else {
            if !collectsExperimentalPIDs && scopedCandidates.contains(where: { $0.verificationStatus == .experimental }) {
                throw OBDPIDTelemetryError.onlyExperimentalPIDsSelectable
            }
            throw OBDPIDTelemetryError.definitionCatalogUnavailable
        }
        return resolved
    }

    /// 手動採用元選択辞書を解決します。
    ///
    /// 責務: 明示指定があればそのまま用い、未指定時は `metricPreferenceRepository` から車両設定を読み込みます。
    private func resolveMetricPreferences(
        explicit: [String: OBDPIDRequest]?,
        vehicleID: VehicleID?
    ) throws -> [String: OBDPIDRequest] {
        if let explicit { return explicit }
        guard let metricPreferenceRepository, let vehicleID else { return [:] }
        let stored = try metricPreferenceRepository.preferences(for: vehicleID)
        return Self.preferenceDictionary(from: stored)
    }

    /// 保存済み手動採用元一覧を共通指標キー辞書へ変換します。
    ///
    /// 責務: 更新日時が新しい選択を優先して `CanonicalMetricResolutionPolicy` 入力辞書へ整えます。
    static func preferenceDictionary(from preferences: [CanonicalMetricPreference]) -> [String: OBDPIDRequest] {
        var latestByKey: [String: CanonicalMetricPreference] = [:]
        for preference in preferences where !preference.canonicalMetricKey.isEmpty {
            if let existing = latestByKey[preference.canonicalMetricKey], existing.updatedAt > preference.updatedAt {
                continue
            }
            latestByKey[preference.canonicalMetricKey] = preference
        }
        return latestByKey.mapValues(\.preferredRequest)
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
