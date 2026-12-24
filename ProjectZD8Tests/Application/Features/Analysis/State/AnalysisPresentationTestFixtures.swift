import Foundation
@testable import ProjectZD8
import XCTest
import ZD8Domain

/// 6 画面 Pure Presentation テスト群で共有する決定論的テストフィクスチャです。
enum AnalysisPresentationTestFixtures {
    static let baseDate = Date(timeIntervalSince1970: 1_750_000_000)

    /// 指定日時の `VehicleProfile` を生成します。
    ///
    /// 責務: エンジン型式や解析設定を任意指定したテスト用車両プロフィールを返します。
    static func makeVehicle(
        id: VehicleID = VehicleID(),
        name: String = "ZD8 BRZ",
        engineModel: String = "FA24",
        preferences: VehicleAnalysisPreferences? = nil
    ) -> VehicleProfile {
        VehicleProfile(
            id: id,
            vin: "JF1ZD8TEST0000001",
            name: name,
            manufacturer: "SUBARU",
            engineModel: engineModel,
            updatedAt: baseDate,
            analysisPreferences: preferences
        )
    }

    /// 指定 Service/PID 群に対応する `VehiclePIDCapability` 配列を生成します。
    ///
    /// 責務: Capability 駆動表示テスト用の対応 PID 一覧を組み立てます。
    static func makeCapabilities(
        vehicleID: VehicleID,
        requests: [(UInt8, UInt8)]
    ) -> [VehiclePIDCapability] {
        requests.map { service, pid in
            VehiclePIDCapability(
                vehicleID: vehicleID,
                request: OBDPIDRequest(service: service, pid: UInt16(pid)),
                isCollectionEnabled: true,
                discoveredAt: baseDate
            )
        }
    }

    /// エンジン・熱・駆動・電装および対象外領域（足回り・ブレーキ・その他）が混在した整備サマリーを生成します。
    ///
    /// 責務: 4 ドメイン厳密分離とハブ代表 4 件抽出を検証できる混合データを返します。
    static func makeMixedMaintenanceSummary() -> AnalysisMaintenanceSummary {
        let dueItems: [AnalysisMaintenanceDueItem] = [
            makeDueItem(partID: "engine.lubrication.engine_oil", remainingKm: 600, remainingDays: 40, level: .soon),
            makeDueItem(partID: "engine.cooling.coolant", remainingKm: -200, remainingDays: -10, level: .overdue),
            makeDueItem(partID: "drivetrain.transmission.fluid", remainingKm: 2_500, remainingDays: 120, level: .ok),
            makeDueItem(partID: "electrical.power.battery", remainingKm: nil, remainingDays: 30, level: .soon),
            makeDueItem(partID: "brakes.pads.front", remainingKm: 400, remainingDays: 20, level: .soon),
            makeDueItem(partID: "chassis.tires.tires", remainingKm: nil, remainingDays: -5, level: .overdue),
            makeDueItem(partID: "drivetrain.other.other", remainingKm: 1_000, remainingDays: 60, level: .ok)
        ]
        let recordItems: [AnalysisMaintenanceRecordItem] = [
            makeRecordItem(partID: "engine.ignition.spark_plugs", workType: .periodicReplacement, spec: "NGK 7"),
            makeRecordItem(partID: "engine.lubrication.engine_oil", workType: .periodicReplacement, spec: "5W-30 API SP"),
            makeRecordItem(partID: "engine.cooling.radiator", workType: .inspection, spec: nil),
            makeRecordItem(partID: "drivetrain.differential.oil", workType: .periodicReplacement, spec: "75W-90"),
            makeRecordItem(partID: "electrical.power.battery", workType: .partReplacement, spec: "Q-85"),
            makeRecordItem(partID: "brakes.fluid.brake_fluid", workType: .periodicReplacement, spec: "DOT4"),
            makeRecordItem(partID: nil, customName: "カスタム点検", workType: .inspection, spec: nil)
        ]
        return AnalysisMaintenanceSummary(
            dueItems: dueItems,
            recordItems: recordItems,
            latestEngineOilMetadata: AnalysisOilMaintenanceMetadata(
                performedAt: baseDate,
                viscosityCode: "5W-40",
                oilStandard: "API SP"
            )
        )
    }

    /// 1 件の次回目安 DTO を生成します。
    ///
    /// 責務: `MaintenancePartAnalysisDomainMapper` で分類済みの目安項目を返します。
    static func makeDueItem(
        partID: String,
        remainingKm: Double?,
        remainingDays: Int?,
        level: AnalysisMaintenanceDueLevel
    ) -> AnalysisMaintenanceDueItem {
        let typed = MaintenanceCatalogPartID(rawValue: partID)
        return AnalysisMaintenanceDueItem(
            partID: typed,
            domains: MaintenancePartAnalysisDomainMapper.domains(for: typed),
            lastPerformedAt: baseDate.addingTimeInterval(-86_400 * 60),
            lastOdometerKilometers: 25_000,
            dueDate: remainingDays.map { baseDate.addingTimeInterval(TimeInterval($0 * 86_400)) },
            dueOdometerKilometers: remainingKm.map { 30_000 + $0 },
            remainingKilometers: remainingKm,
            remainingDays: remainingDays,
            level: level
        )
    }

    /// 1 件の整備完了履歴 DTO を生成します。
    ///
    /// 責務: `MaintenancePartAnalysisDomainMapper` で分類済みの履歴項目を返します。
    static func makeRecordItem(
        partID: String?,
        customName: String = "",
        workType: MaintenanceWorkType,
        spec: String?
    ) -> AnalysisMaintenanceRecordItem {
        let typed = partID.map { MaintenanceCatalogPartID(rawValue: $0) }
        let domains = typed.map { MaintenancePartAnalysisDomainMapper.domains(for: $0) } ?? []
        return AnalysisMaintenanceRecordItem(
            recordID: MaintenanceRecordID(),
            workItemID: UUID(),
            performedAt: baseDate.addingTimeInterval(-86_400 * 30),
            odometerKilometers: 28_000,
            partID: typed,
            customPartName: customName,
            domains: domains,
            workType: workType,
            specificationSummary: spec,
            notes: ""
        )
    }

    /// 空または全データ揃いの `AnalysisWorkspaceSnapshot` を生成します。
    ///
    /// 責務: 各詳細 Presentation テストのベースとなる統合スナップショットを構築します。
    static func makeSnapshot(
        vehicle: VehicleProfile = makeVehicle(),
        capabilities: [(UInt8, UInt8)] = [
            (0x01, 0x05), (0x01, 0x07), (0x01, 0x0B), (0x01, 0x0C), (0x01, 0x0D),
            (0x01, 0x0E), (0x01, 0x10), (0x01, 0x42), (0x01, 0x5C), (0x21, 0x17)
        ],
        maintenance: AnalysisMaintenanceSummary = makeMixedMaintenanceSummary(),
        engine: EngineCombustionAnalysisResult = makeEngineResult(),
        thermal: ThermalManagementAnalysisResult? = nil,
        drivetrain: DrivetrainAnalysisResult = makeDrivetrainResult(),
        driving: DrivingBehaviorAnalysisResult = makeDrivingResult(),
        electrical: ElectricalHealthAnalysisResult = makeElectricalResult(),
        roadRegulation: AnalysisRoadRegulationSummary = makeRoadRegulationSummary(),
        environment: AnalysisEnvironmentAggregate = makeEnvironmentAggregate(),
        filter: AnalysisWorkspaceFilter = .default,
        totalSessions: Int = 5,
        filteredSessions: Int = 5,
        analyzedSessions: Int = 3,
        pendingEstimate: BatchRawDownloadEstimate = BatchRawDownloadEstimate(
            targetSessionIDs: [ConnectionSessionID(), ConnectionSessionID()],
            totalEstimatedBytes: 2_400_000
        )
    ) -> AnalysisWorkspaceSnapshot {
        let oilResolution = OilThermalPresetResolver.resolve(
            manualProfile: vehicle.analysisPreferences?.oilThermalProfile,
            maintenanceMetadata: maintenance.latestEngineOilMetadata
        )
        let resolvedThermal = thermal ?? makeThermalResult(profile: oilResolution.profile)
        let hubInputs = AnalysisHubDomainInputs(
            totalSessionCount: filteredSessions,
            analyzedSessionCount: analyzedSessions,
            pendingDownloadSessionCount: pendingEstimate.totalCount,
            pendingDownloadEstimatedBytes: pendingEstimate.totalEstimatedBytes,
            totalDistanceKilometers: driving.totalDistanceKilometers,
            appliedWeatherFilter: filter.weather,
            systemInputs: defaultHubSystemInputs(),
            maintenanceCareItemCount: maintenance.careItemCount,
            maintenanceAttentionCount: maintenance.attentionCount
        )
        return AnalysisWorkspaceSnapshot(
            vehicleID: vehicle.id,
            totalVehicleSessionCount: totalSessions,
            filteredSessionCount: filteredSessions,
            analyzedSessionCount: analyzedSessions,
            pendingDownloadEstimate: pendingEstimate,
            appliedFilter: filter,
            oilThermalResolution: oilResolution,
            hubSummary: AnalysisHubSummaryPolicy().summarize(hubInputs),
            engineCombustion: engine,
            thermalManagement: resolvedThermal,
            drivetrain: drivetrain,
            drivingBehavior: driving,
            electricalHealth: electrical,
            environmentAggregate: environment,
            roadRegulationSummary: roadRegulation,
            maintenanceSummary: maintenance,
            vehicleCapabilities: makeCapabilities(vehicleID: vehicle.id, requests: capabilities),
            computedAt: baseDate
        )
    }

    /// 5 系統の既定ハブ入力を生成します。
    ///
    /// 責務: スナップショット構築時の長い行と複雑さを抑えます。
    private static func defaultHubSystemInputs() -> [AnalysisHubDomainInputs.SystemInput] {
        [
            .init(
                kind: .engine,
                hasData: true,
                observationStabilityScore: 92,
                sampleCount: 120,
                highlightSummaryKey: "analysis.hub.system.engine.highlight.stable"
            ),
            .init(
                kind: .thermalManagement,
                hasData: true,
                observationStabilityScore: 86,
                sampleCount: 95,
                highlightSummaryKey: "analysis.hub.system.thermal.highlight.stable"
            ),
            .init(
                kind: .drivetrain,
                hasData: true,
                observationStabilityScore: 90,
                sampleCount: 110,
                highlightSummaryKey: "analysis.hub.system.drivetrain.highlight.stable"
            ),
            .init(
                kind: .drivingBehavior,
                hasData: true,
                observationStabilityScore: 84,
                sampleCount: 80,
                highlightSummaryKey: "analysis.hub.system.driving.highlight.stable"
            ),
            .init(
                kind: .electrical,
                hasData: true,
                observationStabilityScore: 88,
                sampleCount: 60,
                highlightSummaryKey: "analysis.hub.system.electrical.highlight.stable"
            )
        ]
    }

    /// すべてのテキストが `SessionAnalysisSafetyValidator` を通過することを検証します。
    ///
    /// 責務: 禁止表現検出時にどのテキスト・カテゴリが違反したか即座に特定できるアサーションを提供します。
    static func assertAllSafe(
        _ texts: [String],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let validator = SessionAnalysisSafetyValidator()
        for text in texts {
            let result = validator.validate(text)
            if case let .rejected(violations) = result {
                XCTFail("禁止表現検出: '\(text)' -> \(violations)", file: file, line: line)
            }
        }
    }
}
