import Foundation
import ZD8Domain

/// 走行・ドライビング系統（#16）の Tier 2 汎用動的指標ビルド拡張です。
extension DrivingExtendedAnalysisPresentation {
    /// シャシー拡張診断（Tier 1）で消費済みの共通指標キー集合です。
    private static let extendedTier1CanonicalKeys: Set<CanonicalMetricKey> = [
        .steeringAngle,
        .brakeSwitch,
        .brakePressure,
        .wheelSpeedFL,
        .wheelSpeedFR,
        .wheelSpeedRL,
        .wheelSpeedRR,
        .lateralAcceleration,
        .longitudinalAcceleration,
        .yawRate
    ]

    /// 走行・ドライビング系統（#16）の Tier 1 消費済み指標を除外した Tier 2 汎用動的指標表示モデルを構築します。
    ///
    /// 責務: レガシー Tier 1・Tier 1 シャシー拡張・消費済み PID・`.experimental`/`.localCustom`・廃止定義を除外し残余指標のみを返します。
    static func buildDynamicMetricsPresentation(
        from snapshot: AnalysisWorkspaceSnapshot
    ) -> AnalysisDynamicCategoryPresentation {
        let summary = snapshot.extendedDiagnostics.dynamicSummary(for: .drivingBehavior)
        let consumedKeys = CategoryDynamicMetricCatalogPolicy.tier1ConsumedCanonicalKeys(for: .drivingBehavior)
            .union(extendedTier1CanonicalKeys)
        let consumedRequests = collectConsumedRequests(from: snapshot, consumedKeys: consumedKeys)
        let filteredItems = summary.items.filter { item in
            isEligibleDynamicItem(
                item,
                consumedKeys: consumedKeys,
                consumedRequests: consumedRequests,
                definitions: snapshot.resolvedDefinitions
            )
        }
        let filteredSummary = CategoryDynamicMetricSummary(
            category: summary.category,
            items: filteredItems,
            excludedExperimentalOrLocalCount: summary.excludedExperimentalOrLocalCount,
            excludedUnclassifiedCount: summary.excludedUnclassifiedCount
        )
        return AnalysisDynamicCategoryPresentation.build(
            from: filteredSummary,
            definitions: snapshot.resolvedDefinitions
        )
    }

    /// Tier 1 走行解析（レガシー＋シャシー拡張）で消費済みの OBD 要求集合を収集します。
    ///
    /// 責務: カタログ正本・シャシー拡張結果の根拠 PID・解決済み定義の共通キーに該当する要求識別子を統合します。
    private static func collectConsumedRequests(
        from snapshot: AnalysisWorkspaceSnapshot,
        consumedKeys: Set<CanonicalMetricKey>
    ) -> Set<OBDPIDRequest> {
        var requests = CategoryDynamicMetricCatalogPolicy.tier1ConsumedRequests(for: .drivingBehavior)
        let chassis = snapshot.extendedDiagnostics.drivingChassisDynamics
        let evidences: [CalculationEvidenceDescriptor?] = [
            chassis.steeringAngle?.statistics.evidence,
            chassis.brakeSwitch?.evidence,
            chassis.brakePressure?.evidence,
            chassis.wheelSpeeds?.frontLeft?.evidence,
            chassis.wheelSpeeds?.frontRight?.evidence,
            chassis.wheelSpeeds?.rearLeft?.evidence,
            chassis.wheelSpeeds?.rearRight?.evidence,
            chassis.wheelSpeeds?.leftRightDifference?.evidence,
            chassis.wheelSpeeds?.frontRearDifference?.evidence,
            chassis.lateralAcceleration?.evidence,
            chassis.longitudinalAcceleration?.evidence,
            chassis.yawRate?.evidence
        ]
        for evidence in evidences.compactMap({ $0 }) {
            requests.formUnion(evidence.usedPIDs.map(\.request))
        }
        for (request, definition) in snapshot.resolvedDefinitions {
            if let rawKey = definition.canonicalMetricKey,
               let key = CanonicalMetricKey(rawValue: rawKey),
               consumedKeys.contains(key) {
                requests.insert(request)
            }
        }
        return requests
    }

    /// Tier 2 動的指標項目が走行 Tier 1 と重複せず有効・検証済み定義に属するかを判定します。
    ///
    /// 責務: 消費済みキー・消費済み PID 要求・廃止定義・非 `.verified`・`.localCustom` の混入を遮断します。
    private static func isEligibleDynamicItem(
        _ item: CategoryDynamicMetricItem,
        consumedKeys: Set<CanonicalMetricKey>,
        consumedRequests: Set<OBDPIDRequest>,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> Bool {
        if let key = item.canonicalMetricKey, consumedKeys.contains(key) {
            return false
        }
        if consumedRequests.contains(item.request) || item.originKind == .localCustom {
            return false
        }
        if let definition = definitions[item.request],
           definition.isDeprecated
               || definition.verificationStatus != .verified
               || definition.originKind == .localCustom {
            return false
        }
        return true
    }
}
