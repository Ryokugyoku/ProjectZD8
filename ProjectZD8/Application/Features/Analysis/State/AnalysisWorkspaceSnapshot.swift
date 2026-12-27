import Foundation
import ZD8Domain

/// 全 5 系統（#13〜#17）の Tier 1 拡張解析結果および Tier 2 動的指標サマリーを束ねる不変スナップショットです。
nonisolated struct AnalysisWorkspaceExtendedSnapshot: Equatable, Sendable {
    /// エンジン系統（#13）の Tier 1 拡張: VVT 目標/実角偏差・ノック診断結果です。
    let engineVVTAndKnock: EngineVVTAndKnockDiagnosticsPolicy.Result
    /// エンジン系統（#13）の Tier 1 拡張: 気筒別ラフネス・失火診断結果です。
    let engineCylinderRoughness: EngineCylinderRoughnessDiagnosticsPolicy.Result
    /// エンジン系統（#13）の Tier 1 拡張: 燃圧・トルク・燃料消費率・EGR 診断結果です。
    let engineFuelTorque: EngineFuelTorqueDiagnosticsPolicy.Result
    /// 熱マネジメント系統（#14）の Tier 1 拡張診断結果です。
    let thermalExtended: ThermalExtendedDiagnosticsPolicy.Result
    /// 駆動・ミッション系統（#15）の Tier 1 拡張診断結果です。
    let drivetrainExtended: DrivetrainExtendedDiagnosticsResult
    /// 走行・ドライビング系統（#16）の Tier 1 シャシー拡張診断結果です。
    let drivingChassisDynamics: DrivingChassisDynamicsResult
    /// 電装・ヘルス系統（#17）の Tier 1 拡張診断結果です。
    let electricalExtended: ElectricalExtendedDiagnosticsResult
    /// 5 系統カテゴリごとの Tier 2 動的指標サマリー辞書です。
    let dynamicMetricsByCategory: [OBDPIDCategory: CategoryDynamicMetricSummary]

    /// すべての Tier 1 拡張解析結果および Tier 2 動的指標が空である初期スナップショットです。
    static let empty = AnalysisWorkspaceExtendedSnapshot()

    private static let defaultEngineVVTAndKnock = EngineVVTAndKnockDiagnosticsPolicy.Result(
        intakeBank1: .init(channel: .intakeBank1, actual: nil, target: nil, deviation: nil),
        exhaustBank1: .init(channel: .exhaustBank1, actual: nil, target: nil, deviation: nil),
        intakeBank2: .init(channel: .intakeBank2, actual: nil, target: nil, deviation: nil),
        exhaustBank2: .init(channel: .exhaustBank2, actual: nil, target: nil, deviation: nil),
        knock: .init(correction: nil, retard: nil),
        excludedUnverifiedOrLocalCount: 0
    )

    private static let defaultEngineCylinderRoughness = EngineCylinderRoughnessDiagnosticsPolicy.Result(
        roughness: .init(
            cylinders: [],
            peakCylinder: nil,
            peakValue: nil,
            interCylinderMedianRange: nil,
            interCylinderMaximumRange: nil,
            interCylinderLatestRange: nil,
            evidence: nil
        ),
        misfire: .init(
            cylinders: [],
            totalSessionIncrement: nil,
            incrementedCylinders: [],
            occurredCylinders: [],
            evidence: nil
        ),
        excludedUnverifiedOrLocalCount: 0
    )

    private static let defaultEngineFuelTorque = EngineFuelTorqueDiagnosticsPolicy.Result(
        fuelRailPressureRelative: nil,
        fuelRailGaugePressure: nil,
        fuelRailAbsolutePressure: nil,
        actualEngineTorque: nil,
        engineReferenceTorque: nil,
        engineFuelRate: nil,
        commandedEGR: nil,
        excludedUnverifiedOrLocalCount: 0
    )

    private static let defaultThermalExtended = ThermalExtendedDiagnosticsPolicy.Result(
        analyzedSessionCount: 0,
        catalystTemperatureB1S1: nil,
        mtDifferentialOilTemperature: nil,
        intercoolerOutletTemperature: nil,
        dieselParticulateFilterTemperature: nil,
        coolingFanDuty: nil
    )

    private static let defaultDrivetrainExtended = DrivetrainExtendedDiagnosticsResult(
        torqueConverter: nil,
        gearPosition: nil,
        shiftPosition: nil,
        clutchSwitch: nil,
        lockupClutchState: nil,
        linePressure: nil
    )

    private static let defaultDrivingChassisDynamics = DrivingChassisDynamicsResult(
        analyzedSessionCount: 0,
        steeringAngle: nil,
        brakeSwitch: nil,
        brakePressure: nil,
        wheelSpeeds: nil,
        lateralAcceleration: nil,
        longitudinalAcceleration: nil,
        yawRate: nil
    )

    private static let defaultElectricalExtended = ElectricalExtendedDiagnosticsResult(
        batteryCurrent: nil,
        batteryTemperature: nil,
        batterySOC: nil,
        alternatorDuty: nil,
        odometer: nil,
        excludedUnverifiedOrLocalCustomCount: 0,
        excludedOutOfRangeOrNonFiniteCount: 0
    )

    /// 5 系統の拡張解析結果と Tier 2 動的指標マップを初期化します（省略時は空結果）。
    ///
    /// 責務: 既存スナップショット初期化の後方互換性を保ちながら拡張診断結果群を保持します。
    init(
        engineVVTAndKnock: EngineVVTAndKnockDiagnosticsPolicy.Result = defaultEngineVVTAndKnock,
        engineCylinderRoughness: EngineCylinderRoughnessDiagnosticsPolicy.Result = defaultEngineCylinderRoughness,
        engineFuelTorque: EngineFuelTorqueDiagnosticsPolicy.Result = defaultEngineFuelTorque,
        thermalExtended: ThermalExtendedDiagnosticsPolicy.Result = defaultThermalExtended,
        drivetrainExtended: DrivetrainExtendedDiagnosticsResult = defaultDrivetrainExtended,
        drivingChassisDynamics: DrivingChassisDynamicsResult = defaultDrivingChassisDynamics,
        electricalExtended: ElectricalExtendedDiagnosticsResult = defaultElectricalExtended,
        dynamicMetricsByCategory: [OBDPIDCategory: CategoryDynamicMetricSummary] = [:]
    ) {
        self.engineVVTAndKnock = engineVVTAndKnock
        self.engineCylinderRoughness = engineCylinderRoughness
        self.engineFuelTorque = engineFuelTorque
        self.thermalExtended = thermalExtended
        self.drivetrainExtended = drivetrainExtended
        self.drivingChassisDynamics = drivingChassisDynamics
        self.electricalExtended = electricalExtended
        self.dynamicMetricsByCategory = dynamicMetricsByCategory
    }

    /// 指定カテゴリの Tier 2 動的指標サマリーを返します（未登録時は空サマリー）。
    ///
    /// 責務: UI・プレゼンテーション層が nil 判定なしで安全に動的指標一覧を参照できるようにします。
    func dynamicSummary(for category: OBDPIDCategory) -> CategoryDynamicMetricSummary {
        dynamicMetricsByCategory[category] ?? CategoryDynamicMetricSummary(
            category: category,
            items: [],
            excludedExperimentalOrLocalCount: 0,
            excludedUnclassifiedCount: 0
        )
    }
}

/// 全 6 系統の物理解析結果・環境・整備・交通規制・対応 PID を束ねた不変スナップショットです。
nonisolated struct AnalysisWorkspaceSnapshot: Equatable, Sendable {
    /// 解析対象となった車両識別子です。
    let vehicleID: VehicleID
    /// フィルタ適用前の車両全セッション件数（墓石除外済み）です。
    let totalVehicleSessionCount: Int
    /// フィルタ条件に一致した対象セッション件数です。
    let filteredSessionCount: Int
    /// フィルタ一致かつローカル Raw 保持により解析へ参画したセッション件数です。
    let analyzedSessionCount: Int
    /// 算出時点で未ダウンロード（`.removed`）のセッション見積りです。
    let pendingDownloadEstimate: BatchRawDownloadEstimate
    /// 適用された共通フィルタ条件です。
    let appliedFilter: AnalysisWorkspaceFilter
    /// 解決されたオイル熱負荷しきい値プロファイルと解決元です。
    let oilThermalResolution: OilThermalPresetResolver.Resolution
    /// 第 1 層「全体解析ハブ（#12）」の統合結果です。
    let hubSummary: AnalysisHubSummaryResult
    /// 第 2 層「エンジン解析（#13）」の結果です。
    let engineCombustion: EngineCombustionAnalysisResult
    /// 第 2 層「熱マネジメント解析（#14）」の結果です。
    let thermalManagement: ThermalManagementAnalysisResult
    /// 第 2 層「駆動・ミッション解析（#15）」の結果です。
    let drivetrain: DrivetrainAnalysisResult
    /// 第 2 層「走行・ドライビング解析（#16）」の結果です。
    let drivingBehavior: DrivingBehaviorAnalysisResult
    /// 第 2 層「電装・ヘルス解析（#17）」の結果です。
    let electricalHealth: ElectricalHealthAnalysisResult
    /// フィルタ済み環境集計（WeatherKit 全 8 項目）です。
    let environmentAggregate: AnalysisEnvironmentAggregate
    /// フィルタ済み交通規制順守サマリーです。
    let roadRegulationSummary: AnalysisRoadRegulationSummary
    /// 対象車両の整備統合サマリー（次回目安・4 ドメイン記録）です。
    let maintenanceSummary: AnalysisMaintenanceSummary
    /// 対象車両の対応 PID 一覧です（Capability 駆動表示用）。
    let vehicleCapabilities: [VehiclePIDCapability]
    /// 車両属性を反映して解決された PID 定義マップです（インスペクターの定義リビジョン・採用ソース表示用）。
    let resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition]
    /// 対応 PID 群がカバーする共通指標キー（`canonicalMetricKey`）集合です。
    let supportedCanonicalMetricKeys: Set<String>
    /// 全 5 系統の Tier 1 拡張診断および Tier 2 動的指標サマリーです。
    let extendedDiagnostics: AnalysisWorkspaceExtendedSnapshot
    /// スナップショットを構築した時刻です。
    let computedAt: Date

    /// 既存テスト互換のデフォルト引数付きで解析スナップショットを初期化します。
    ///
    /// 責務: 6 系統解析結果・拡張解析結果・環境・整備・交通規制・Capability・定義メタデータを不変保持します。
    init(
        vehicleID: VehicleID,
        totalVehicleSessionCount: Int,
        filteredSessionCount: Int,
        analyzedSessionCount: Int,
        pendingDownloadEstimate: BatchRawDownloadEstimate,
        appliedFilter: AnalysisWorkspaceFilter,
        oilThermalResolution: OilThermalPresetResolver.Resolution,
        hubSummary: AnalysisHubSummaryResult,
        engineCombustion: EngineCombustionAnalysisResult,
        thermalManagement: ThermalManagementAnalysisResult,
        drivetrain: DrivetrainAnalysisResult,
        drivingBehavior: DrivingBehaviorAnalysisResult,
        electricalHealth: ElectricalHealthAnalysisResult,
        environmentAggregate: AnalysisEnvironmentAggregate,
        roadRegulationSummary: AnalysisRoadRegulationSummary,
        maintenanceSummary: AnalysisMaintenanceSummary,
        vehicleCapabilities: [VehiclePIDCapability],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:],
        supportedCanonicalMetricKeys: Set<String> = [],
        extendedDiagnostics: AnalysisWorkspaceExtendedSnapshot = .empty,
        computedAt: Date
    ) {
        self.vehicleID = vehicleID
        self.totalVehicleSessionCount = totalVehicleSessionCount
        self.filteredSessionCount = filteredSessionCount
        self.analyzedSessionCount = analyzedSessionCount
        self.pendingDownloadEstimate = pendingDownloadEstimate
        self.appliedFilter = appliedFilter
        self.oilThermalResolution = oilThermalResolution
        self.hubSummary = hubSummary
        self.engineCombustion = engineCombustion
        self.thermalManagement = thermalManagement
        self.drivetrain = drivetrain
        self.drivingBehavior = drivingBehavior
        self.electricalHealth = electricalHealth
        self.environmentAggregate = environmentAggregate
        self.roadRegulationSummary = roadRegulationSummary
        self.maintenanceSummary = maintenanceSummary
        self.vehicleCapabilities = vehicleCapabilities
        self.resolvedDefinitions = resolvedDefinitions
        self.supportedCanonicalMetricKeys = Set(
            supportedCanonicalMetricKeys.compactMap {
                let trimmed = $0.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : trimmed
            }
        )
        self.extendedDiagnostics = extendedDiagnostics
        self.computedAt = computedAt
    }

    /// 車両が指定 Service/PID/送信ヘッダーを対応かつ収集有効として保持しているか判定します。
    ///
    /// 責務: Capability 駆動表示のために検証済み・非 `.localCustom` の実測または対応確認済み PID の有無を返します。
    func supportsPID(service: UInt8, pid: UInt16, header: UInt16? = nil) -> Bool {
        let request = OBDPIDRequest(service: service, pid: pid, header: header)
        guard isEligibleCapabilityDefinition(resolvedDefinitions[request]) else {
            return false
        }
        return vehicleCapabilities.contains { $0.id.request == request }
    }

    /// 車両が指定の共通指標（`CanonicalMetricKey`）に対応する PID を保持しているか判定します。
    ///
    /// 責務: 旧互換 PID や 16bit 拡張 DID を区別せず、検証済み・非 `.localCustom` の共通指標ベースで Capability 表示可否を返します。
    func supportsCanonicalMetric(_ key: CanonicalMetricKey) -> Bool {
        if supportedCanonicalMetricKeys.contains(key.rawValue),
           !isKeyBlockedByDefinitions(key.rawValue) {
            return true
        }
        return vehicleCapabilities.contains { capability in
            guard let definition = resolvedDefinitions[capability.id.request],
                  isEligibleCapabilityDefinition(definition) else {
                return false
            }
            let trimmed = definition.canonicalMetricKey?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed == key.rawValue
        }
    }

    /// 解決済み定義が存在する場合に検証済み・非廃止・端末独自定義（`.localCustom`）以外であるかを判定します。
    ///
    /// 責務: 非空 `resolvedDefinitions` 時は未登録定義や廃止定義・独自定義を遮断し、空辞書時のみ既存テスト互換として透過します。
    private func isEligibleCapabilityDefinition(_ definition: OBDPIDDefinition?) -> Bool {
        guard let definition else { return resolvedDefinitions.isEmpty }
        return !definition.isDeprecated
            && definition.verificationStatus == .verified
            && definition.originKind != .localCustom
    }

    /// `vehicleCapabilities` および `resolvedDefinitions` 上で対象キーの適格定義が 1 件も無いかを判定します。
    ///
    /// 責務: 直接初期化などで不適格定義由来のキーが `supportedCanonicalMetricKeys` に混入しても Capability 判定から除外します。
    private func isKeyBlockedByDefinitions(_ rawKey: String) -> Bool {
        let capabilityMatches = vehicleCapabilities.compactMap { capability -> OBDPIDDefinition? in
            guard let definition = resolvedDefinitions[capability.id.request],
                  definition.canonicalMetricKey?.trimmingCharacters(in: .whitespacesAndNewlines) == rawKey else {
                return nil
            }
            return definition
        }
        if !capabilityMatches.isEmpty {
            return !capabilityMatches.contains { isEligibleCapabilityDefinition($0) }
        }
        let definitionMatches = resolvedDefinitions.values.filter {
            $0.canonicalMetricKey?.trimmingCharacters(in: .whitespacesAndNewlines) == rawKey
        }
        guard !definitionMatches.isEmpty else { return false }
        return !definitionMatches.contains { isEligibleCapabilityDefinition($0) }
    }
}
