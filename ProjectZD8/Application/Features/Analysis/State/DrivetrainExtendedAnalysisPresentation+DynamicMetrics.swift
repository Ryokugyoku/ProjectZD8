import Foundation
import ZD8Domain

/// `DrivetrainExtendedAnalysisPresentation` の Tier 2 汎用動的指標ビルダー拡張です。
nonisolated extension DrivetrainExtendedAnalysisPresentation {
    /// 駆動・ミッション拡張診断（Tier 1）で消費済みの共通指標キー集合です。
    private static let extendedTier1CanonicalKeys: Set<CanonicalMetricKey> = [
        .turbineSpeed,
        .gearPosition,
        .shiftPosition,
        .clutchSwitch,
        .lockupClutchState,
        .linePressure
    ]

    /// 駆動・ミッション系統（#15）の Tier 1 消費済み指標を除外した Tier 2 汎用動的指標表示モデルを構築します。
    ///
    /// 責務: 標準 Tier 1・駆動拡張 Tier 1・消費済み PID・廃止/未検証/独自定義を除外し残余指標のみを返します。
    static func buildDynamicMetricsPresentation(
        from snapshot: AnalysisWorkspaceSnapshot
    ) -> AnalysisDynamicCategoryPresentation {
        let summary = snapshot.extendedDiagnostics.dynamicSummary(for: .drivetrain)
        let consumedKeys = CategoryDynamicMetricCatalogPolicy.tier1ConsumedCanonicalKeys(for: .drivetrain)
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

    /// Tier 1 駆動・ミッション解析（標準＋拡張）で消費済みの OBD 要求集合を収集します。
    ///
    /// 責務: カタログ正本・拡張結果の参照 PID・解決済み定義から消費済みキーに一致する要求を統合します。
    private static func collectConsumedRequests(
        from snapshot: AnalysisWorkspaceSnapshot,
        consumedKeys: Set<CanonicalMetricKey>
    ) -> Set<OBDPIDRequest> {
        var requests = CategoryDynamicMetricCatalogPolicy.tier1ConsumedRequests(for: .drivetrain)
        let drivetrain = snapshot.extendedDiagnostics.drivetrainExtended
        if let torqueConverter = drivetrain.torqueConverter {
            requests.formUnion(torqueConverter.evidence.usedPIDs.map(\.request))
        }
        let discreteMetrics = [
            drivetrain.gearPosition,
            drivetrain.shiftPosition,
            drivetrain.clutchSwitch,
            drivetrain.lockupClutchState
        ].compactMap { $0 }
        requests.formUnion(discreteMetrics.map(\.request))
        if let linePressure = drivetrain.linePressure {
            requests.insert(linePressure.request)
        }
        for (request, definition) in snapshot.resolvedDefinitions {
            if let rawKey = definition.canonicalMetricKey?.trimmingCharacters(in: .whitespacesAndNewlines),
               let key = CanonicalMetricKey(rawValue: rawKey),
               consumedKeys.contains(key) {
                requests.insert(request)
            }
        }
        return requests
    }

    /// Tier 2 動的指標項目が駆動 Tier 1 と重複せず有効・検証済み定義に属するかを判定します。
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
