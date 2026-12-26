import Foundation
import ZD8Domain

/// 車両別の対応 PID 収集設定・同義指標の採用元設定・車種専用 PID 登録状態を車両管理状態へ反映します。
struct VehiclePIDSettingsFlow {
    /// 車両別対応 PID 設定の永続化境界です。
    let pidCapabilityRepository: (any VehiclePIDCapabilityRepository)?
    /// PID 名称・カテゴリ・メタデータを解決するカタログ境界です。
    let pidDefinitionRepository: (any OBDPIDDefinitionRepository)?
    /// 車両別同義指標（`canonicalMetricKey`）手動採用元の永続化境界です。
    let metricPreferenceRepository: (any VehiclePIDMetricPreferenceRepository)?
    /// 採用元設定の更新日時を供給するクロックです。
    let now: @Sendable () -> Date

    /// PID 設定状態遷移に必要な境界を初期化します。
    ///
    /// 責務: 既存テストや未設定環境との互換を保ちながら、対応 PID・定義・採用元リポジトリを注入します。
    /// - Parameters:
    ///   - pidCapabilityRepository: 車両別対応 PID 保存先。
    ///   - pidDefinitionRepository: PID 定義カタログ。
    ///   - metricPreferenceRepository: 同義指標手動採用元保存先（任意）。
    ///   - now: 更新日時の供給クロージャ。
    init(
        pidCapabilityRepository: (any VehiclePIDCapabilityRepository)?,
        pidDefinitionRepository: (any OBDPIDDefinitionRepository)?,
        metricPreferenceRepository: (any VehiclePIDMetricPreferenceRepository)? = nil,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.pidCapabilityRepository = pidCapabilityRepository
        self.pidDefinitionRepository = pidDefinitionRepository
        self.metricPreferenceRepository = metricPreferenceRepository
        self.now = now
    }

    /// PID 収集設定に関する 1 件の操作を現在状態へ反映します。
    ///
    /// 責務: PID 設定の表示・収集選択・同義指標採用元選択・終了の各操作を対応する処理へ振り分けます。
    /// - Parameters:
    ///   - action: Platform または App から通知された操作。
    ///   - state: 更新する車両管理状態。
    func apply(_ action: VehicleManagementAction, to state: inout VehicleManagementState) {
        switch action {
        case let .pidSettingsRequested(vehicleID):
            loadSettings(for: vehicleID, into: &state)
        case let .pidCollectionChanged(request, isEnabled):
            updateSelection(request, isEnabled: isEnabled, in: &state)
        case let .pidMetricGroupCollectionChanged(canonicalMetricKey, isEnabled):
            updateGroupSelection(canonicalMetricKey: canonicalMetricKey, isEnabled: isEnabled, in: &state)
        case let .selectPIDMetricPreference(vehicleID, canonicalMetricKey, request):
            updateMetricPreference(
                vehicleID: vehicleID,
                canonicalMetricKey: canonicalMetricKey,
                request: request,
                in: &state
            )
        case .pidSettingsClosed:
            state.pidSettingsVehicleID = nil
            state.pidSelectionItems = []
            state.metricPreferences = []
            state.isReprobingPIDs = false
            state.pidReprobeErrorKey = nil
            state.pidReprobeNoticeKey = nil
        default:
            break
        }
    }

    /// 手動再プローブで確定した最新の対応 PID 一覧を開いている設定シート状態へ反映します。
    ///
    /// 責務: 対象車両の設定シートが開いている場合のみ、定義情報と手動採用元を合わせて `pidSelectionItems` を最新化します。
    /// - Parameters:
    ///   - capabilities: 再プローブ後の対応 PID 一覧。
    ///   - vehicleID: 再プローブ対象車両の識別子。
    ///   - state: 更新する車両管理状態。
    func applyReprobedCapabilities(
        _ capabilities: [VehiclePIDCapability],
        vehicleID: VehicleID,
        into state: inout VehicleManagementState
    ) {
        guard state.pidSettingsVehicleID == vehicleID else { return }
        let definitions = (try? pidDefinitionRepository?.definitions()) ?? []
        let vehicle = state.vehicles.first(where: { $0.id == vehicleID })
        state.pidSelectionItems = makeSelectionItems(from: capabilities, definitions: definitions, vehicle: vehicle)
        if let preferences = try? metricPreferenceRepository?.preferences(for: vehicleID) {
            state.metricPreferences = preferences
        }
    }

    /// 登録車両ごとの車種専用 PID 型式を求めます。
    ///
    /// 責務: 保存済み PID 能力と定義から、車種専用 PID を登録済みの車両ごとの型式を返します。
    /// - Parameter vehicles: 対象の登録車両一覧。
    /// - Returns: 車両 ID ごとの型式。PID 保存先か定義を利用できない場合は `nil`。
    func specialModelCodes(for vehicles: [VehicleProfile]) -> [VehicleID: String]? {
        guard let pidCapabilityRepository, let pidDefinitionRepository,
              let definitions = try? pidDefinitionRepository.definitions() else { return nil }
        let matchingPolicy = VehicleConnectionMatchingPolicy()
        var registrations: [VehicleID: String] = [:]
        for vehicle in vehicles {
            guard let expectedCode = matchingPolicy.vehicleModelCode(vehicle: vehicle),
                  let capabilities = try? pidCapabilityRepository.capabilities(for: vehicle.id) else {
                continue
            }
            let lookup = Self.definitionLookup(from: definitions, matchingModelCode: expectedCode)
            if let modelCode = capabilities.lazy.compactMap({ lookup[$0.id.request]?.vehicleModelCode }).first {
                registrations[vehicle.id] = modelCode
            }
        }
        return registrations
    }

    /// 指定車両の対応 PID・定義・採用元設定を収集設定状態へ読み込みます。
    ///
    /// 責務: 1 件の車両 ID を 5 系統カテゴリ・重複メタデータ付き選択一覧および採用元状態へ変換します。
    private func loadSettings(for vehicleID: VehicleID, into state: inout VehicleManagementState) {
        guard let pidCapabilityRepository, let pidDefinitionRepository else {
            state.failureKey = "garage.pid_settings.error"
            return
        }
        do {
            let definitions = try pidDefinitionRepository.definitions()
            let capabilities = try pidCapabilityRepository.capabilities(for: vehicleID)
            let preferences = try metricPreferenceRepository?.preferences(for: vehicleID) ?? []
            let vehicle = state.vehicles.first(where: { $0.id == vehicleID })
            state.pidSelectionItems = makeSelectionItems(from: capabilities, definitions: definitions, vehicle: vehicle)
            state.metricPreferences = preferences
            state.pidSettingsVehicleID = vehicleID
            state.failureKey = nil
            state.isReprobingPIDs = false
            state.pidReprobeErrorKey = nil
            state.pidReprobeNoticeKey = nil
        } catch {
            state.failureKey = "garage.pid_settings.error"
        }
    }

    /// 現在表示中の車両で 1 件の PID 収集選択を更新します。
    ///
    /// 責務: 1 件の PID 選択操作を永続化して現在表示へ反映します。
    private func updateSelection(_ request: OBDPIDRequest, isEnabled: Bool, in state: inout VehicleManagementState) {
        guard let vehicleID = state.pidSettingsVehicleID, let pidCapabilityRepository else { return }
        do {
            try pidCapabilityRepository.setCollectionEnabled(isEnabled, for: request, vehicleID: vehicleID)
            if let index = state.pidSelectionItems.firstIndex(where: { $0.id == request }) {
                state.pidSelectionItems[index].isEnabled = isEnabled
            }
        } catch {
            state.failureKey = "garage.pid_settings.error"
        }
    }

    /// 同一 `canonicalMetricKey` グループ単位で収集有効状態を更新します。
    ///
    /// 責務: OFF 時は同グループ他候補への意図しないフォールバック収集を防ぐため全候補を無効化し、
    /// ON 時は現在の採用元候補を有効化します。
    private func updateGroupSelection(
        canonicalMetricKey: String,
        isEnabled: Bool,
        in state: inout VehicleManagementState
    ) {
        guard let vehicleID = state.pidSettingsVehicleID, let pidCapabilityRepository else { return }
        let trimmedKey = canonicalMetricKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { return }
        let matchingIndices = state.pidSelectionItems.indices.filter {
            state.pidSelectionItems[$0].canonicalMetricKey?.trimmingCharacters(in: .whitespacesAndNewlines) == trimmedKey
        }
        guard !matchingIndices.isEmpty else { return }
        let targetRequests: [OBDPIDRequest]
        if isEnabled {
            let groupItems = matchingIndices.map { state.pidSelectionItems[$0] }
            let preferred = state.metricPreferenceMap[trimmedKey]
            let target = preferred.flatMap { req in groupItems.first(where: { $0.id == req })?.id }
                ?? groupItems.first(where: { !$0.isVehicleSpecific })?.id
                ?? groupItems[0].id
            targetRequests = [target]
        } else {
            targetRequests = matchingIndices.map { state.pidSelectionItems[$0].id }
        }
        do {
            for request in targetRequests {
                try pidCapabilityRepository.setCollectionEnabled(isEnabled, for: request, vehicleID: vehicleID)
            }
            let targetSet = Set(targetRequests)
            for index in matchingIndices where targetSet.contains(state.pidSelectionItems[index].id) {
                state.pidSelectionItems[index].isEnabled = isEnabled
            }
        } catch {
            state.failureKey = "garage.pid_settings.error"
        }
    }

    /// 同義指標の採用元 PID を永続化し、有効グループなら新採用元も収集有効へ揃えます。
    ///
    /// 責務: 手動選択した `preferredRequest` を保存し、グループが収集有効なのに新候補が停止中だった場合は有効化を同期します。
    private func updateMetricPreference(
        vehicleID: VehicleID,
        canonicalMetricKey: String,
        request: OBDPIDRequest,
        in state: inout VehicleManagementState
    ) {
        let trimmedKey = canonicalMetricKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty, state.pidSettingsVehicleID == vehicleID else { return }
        guard let metricPreferenceRepository else {
            state.failureKey = "garage.pid_settings.error"
            return
        }
        let preference = CanonicalMetricPreference(
            vehicleID: vehicleID,
            canonicalMetricKey: trimmedKey,
            preferredRequest: request,
            updatedAt: now()
        )
        do {
            try metricPreferenceRepository.savePreference(preference)
            let groupIndices = state.pidSelectionItems.indices.filter {
                state.pidSelectionItems[$0].canonicalMetricKey?.trimmingCharacters(in: .whitespacesAndNewlines) == trimmedKey
            }
            let hasEnabledCandidate = groupIndices.contains { state.pidSelectionItems[$0].isEnabled }
            if hasEnabledCandidate,
               let selectedIndex = groupIndices.first(where: { state.pidSelectionItems[$0].id == request }),
               !state.pidSelectionItems[selectedIndex].isEnabled,
               let pidCapabilityRepository {
                try pidCapabilityRepository.setCollectionEnabled(true, for: request, vehicleID: vehicleID)
                state.pidSelectionItems[selectedIndex].isEnabled = true
            }
            state.metricPreferences.removeAll { $0.canonicalMetricKey == trimmedKey }
            state.metricPreferences.append(preference)
            state.failureKey = nil
        } catch {
            state.failureKey = "garage.pid_settings.error"
        }
    }

    /// 対応 PID 能力配列と定義一覧から設定画面用項目一覧を構築します。
    ///
    /// 責務: 対象車両型式を優先して定義を引き当て、5 系統カテゴリ（未分類時は `nil`）・検証状態・負荷階層・配信元を転写します。
    private func makeSelectionItems(
        from capabilities: [VehiclePIDCapability],
        definitions: [OBDPIDDefinition],
        vehicle: VehicleProfile?
    ) -> [VehiclePIDSelectionItem] {
        let modelCode = vehicle.flatMap { VehicleConnectionMatchingPolicy().vehicleModelCode(vehicle: $0) }
        let lookup = Self.definitionLookup(from: definitions, matchingModelCode: modelCode)
        return capabilities.map { capability in
            let definition = lookup[capability.id.request]
            return VehiclePIDSelectionItem(
                id: capability.id.request,
                nameKey: definition?.nameKey,
                isEnabled: capability.isCollectionEnabled,
                vehicleModelCode: definition?.vehicleModelCode,
                category: definition.flatMap { OBDPIDCategoryResolver.resolveOptional(for: $0) },
                canonicalMetricKey: definition?.canonicalMetricKey,
                verificationStatus: definition?.verificationStatus ?? .verified,
                pollingTier: definition?.pollingTier ?? .normal,
                masterSource: definition?.masterSource,
                priority: definition?.priority ?? 1,
                revision: definition?.revision ?? 0,
                isDeprecated: definition?.isDeprecated ?? false
            )
        }
    }

    /// 対象車両の型式コードと標準 PID を優先し、`!isDeprecated`・`revision` 降順で辞書を構築します。
    ///
    /// 責務: 複数車種の定義が同一 `OBDPIDRequest` に共存しても、対象車両の型式に一致する定義が他型式より確実に優先されるようにします。
    private static func definitionLookup(
        from definitions: [OBDPIDDefinition],
        matchingModelCode: String?
    ) -> [OBDPIDRequest: OBDPIDDefinition] {
        let matchingPolicy = VehicleConnectionMatchingPolicy()
        var resolved: [OBDPIDRequest: OBDPIDDefinition] = [:]
        for definition in definitions {
            let key = definition.request
            guard let existing = resolved[key] else {
                resolved[key] = definition
                continue
            }
            if isPreferred(
                definition,
                over: existing,
                matchingModelCode: matchingModelCode,
                matchingPolicy: matchingPolicy
            ) {
                resolved[key] = definition
            }
        }
        return resolved
    }

    /// 同一要求キーの定義同士で優先採用すべき定義を判定します。
    ///
    /// 責務: 対象型式一致（または標準 PID）→ 有効定義（`!isDeprecated`）→ 改訂番号降順の順で優先定義を選択します。
    private static func isPreferred(
        _ candidate: OBDPIDDefinition,
        over existing: OBDPIDDefinition,
        matchingModelCode: String?,
        matchingPolicy: VehicleConnectionMatchingPolicy
    ) -> Bool {
        if let matchingModelCode {
            let candidateMatch = !candidate.isVehicleSpecific
                || matchingPolicy.normalizedModelCode(candidate.vehicleModelCode) == matchingModelCode
            let existingMatch = !existing.isVehicleSpecific
                || matchingPolicy.normalizedModelCode(existing.vehicleModelCode) == matchingModelCode
            if candidateMatch != existingMatch {
                return candidateMatch
            }
        }
        if candidate.isDeprecated != existing.isDeprecated {
            return !candidate.isDeprecated
        }
        return candidate.revision > existing.revision
    }
}
