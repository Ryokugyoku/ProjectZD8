import Foundation

/// 電装・ヘルス解析の各カード向け `CalculationEvidenceDescriptor` を構築するビルダーです。
nonisolated enum ElectricalHealthEvidenceBuilder {
    /// しきい値パラメータの算出根拠生成用スナップショットです。
    struct Parameters: Sendable {
        let crankingMaxRPM: Double
        let startupWindowSeconds: TimeInterval
        let idleMaxRPM: Double
        let drivingMinRPM: Double
        let drivingMinSpeedKilometersPerHour: Double
        let lowStartingVoltageThresholdVolts: Double
        let adequateChargingMinVolts: Double
        let adequateChargingMaxVolts: Double
        let shortTripDistanceThresholdKilometers: Double
        let shortTripDurationThresholdSeconds: TimeInterval
        let maxSampleGapSeconds: TimeInterval
    }

    /// 4 セクション分の `CalculationEvidenceDescriptor` セットを生成します。
    ///
    /// 責務: 使用 PID・気象項目・抽出条件・算出式・参考しきい値・サンプル数・物理的限界を記述します。
    static func build(
        parameters: Parameters,
        totalValidVoltageSampleCount: Int,
        drivingSampleCount: Int,
        evaluatedTripCount: Int,
        diagnosticEntryCount: Int
    ) -> ElectricalHealthAnalysisResult.EvidenceSet {
        ElectricalHealthAnalysisResult.EvidenceSet(
            voltageTrends: buildVoltageTrendsEvidence(
                parameters: parameters,
                sampleCount: totalValidVoltageSampleCount
            ),
            sourceIsolation: buildSourceIsolationEvidence(
                parameters: parameters,
                sampleCount: totalValidVoltageSampleCount,
                drivingSampleCount: drivingSampleCount
            ),
            chargingBalance: buildChargingBalanceEvidence(
                parameters: parameters,
                sampleCount: totalValidVoltageSampleCount,
                evaluatedTripCount: evaluatedTripCount
            ),
            diagnosticDistance: buildDiagnosticDistanceEvidence(
                sampleCount: diagnosticEntryCount
            )
        )
    }

    /// ECU 電圧 3 ライン × 外気温トレンドの算出根拠を生成します。
    ///
    /// 責務: 始動・アイドリング・走行充電電圧の抽出条件と気温帯分類基準を明示します。
    private static func buildVoltageTrendsEvidence(
        parameters: Parameters,
        sampleCount: Int
    ) -> CalculationEvidenceDescriptor {
        CalculationEvidenceDescriptor(
            title: "analysis.electrical.voltage_trends.title",
            usedPIDs: [
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x42), label: "obd.pid.01.42.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0C), label: "obd.pid.01.0C.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0D), label: "obd.pid.01.0D.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x05), label: "obd.pid.01.05.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x46), label: "obd.pid.01.46.name"),
            ],
            usedWeatherMetrics: [.temperatureCelsius],
            extractionConditions: [
                "始動: 開始60秒内の RPM < \(Int(parameters.crankingMaxRPM)) 区間最小電圧（不在時は開始\(Int(parameters.startupWindowSeconds))秒内の最小電圧）",
                "アイドリング: 0 < RPM <= \(Int(parameters.idleMaxRPM)) かつ停車帯（暖気後優先）の平均電圧",
                "走行・充電: RPM >= \(Int(parameters.drivingMinRPM)) または車速 >= \(Int(parameters.drivingMinSpeedKilometersPerHour)) km/h 区間の平均・最大電圧",
            ],
            formulaExpression: "V_start = min(V_crank), V_idle = mean(V_idle_warm), V_drive = mean(V_drive)",
            referenceThresholds: [
                .init(label: "低温帯上限", valueText: "< 10.0 °C"),
                .init(label: "高温帯下限", valueText: ">= 25.0 °C"),
            ],
            sampleCount: sampleCount,
            limitations: [
                "OBD 接続開始がエンジン始動後のセッションでは、クランキング中の最小電圧は取得できません。",
                "ECU 制御モジュール電圧はバッテリー端子電圧に対して配線・ECU 内降圧分の差を含む場合があります。",
            ]
        )
    }

    /// バッテリー側 vs オルタネーター側 傾向切り分けの算出根拠を生成します。
    ///
    /// 責務: 始動最低電圧と走行充電電圧の独立した観察基準および注意喚起条件を明示します。
    private static func buildSourceIsolationEvidence(
        parameters: Parameters,
        sampleCount: Int,
        drivingSampleCount: Int
    ) -> CalculationEvidenceDescriptor {
        let lowStartThreshold = String(format: "%.1f", parameters.lowStartingVoltageThresholdVolts)
        let lowStart = "\(lowStartThreshold) V"
        let minCharge = String(format: "%.1f", parameters.adequateChargingMinVolts)
        let maxCharge = String(format: "%.1f", parameters.adequateChargingMaxVolts)
        let chargeRange = "\(minCharge) - \(maxCharge) V"
        return CalculationEvidenceDescriptor(
            title: "analysis.electrical.source_isolation.title",
            usedPIDs: [
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x42), label: "obd.pid.01.42.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0C), label: "obd.pid.01.0C.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0D), label: "obd.pid.01.0D.name"),
            ],
            usedWeatherMetrics: [.temperatureCelsius],
            extractionConditions: [
                "始動側: セッション毎の始動最低電圧が \(lowStart) 未満の傾向を独立抽出（走行区間サンプル n=\(drivingSampleCount)）",
                "充電側: 走行区間の平均電圧 < \(minCharge) V または最大電圧 > \(maxCharge) V を独立抽出",
            ],
            formulaExpression: "flag_start = (V_start < \(lowStartThreshold)), flag_charge = (V_drive_avg < \(minCharge) || V_drive_max > \(maxCharge))",
            referenceThresholds: [
                .init(label: "始動最低電圧 参考下限", valueText: lowStart),
                .init(label: "走行時充電電圧 参考帯", valueText: chargeRange),
            ],
            sampleCount: sampleCount,
            limitations: [
                "低温環境下では化学反応特性により始動時最低電圧が一時的に低下する場合があります。",
                "充電制御車（回生・可変電圧制御）では減速外区間で 12.6〜13.0 V 付近へ制御される場合があります。",
                "本指標は電圧推移の客観的観察値であり、単体部品の良否断定を行うものではありません。",
            ]
        )
    }

    /// 充電収支バランスの算出根拠を生成します。
    ///
    /// 責務: 適正充電電圧帯滞在時間比率と短距離走行比率の重み付け算出式を明示します。
    private static func buildChargingBalanceEvidence(
        parameters: Parameters,
        sampleCount: Int,
        evaluatedTripCount: Int
    ) -> CalculationEvidenceDescriptor {
        let chargeRange = String(format: "%.1f - %.1f V", parameters.adequateChargingMinVolts, parameters.adequateChargingMaxVolts)
        let shortDist = String(format: "%.1f km", parameters.shortTripDistanceThresholdKilometers)
        let shortMinutes = Int(parameters.shortTripDurationThresholdSeconds / 60.0)
        let maxGapSeconds = Int(parameters.maxSampleGapSeconds)
        return CalculationEvidenceDescriptor(
            title: "analysis.electrical.charging_balance.title",
            usedPIDs: [
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x42), label: "obd.pid.01.42.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0C), label: "obd.pid.01.0C.name"),
            ],
            usedWeatherMetrics: [],
            extractionConditions: [
                "適正充電滞在時間: 連続サンプル間隔（上限\(maxGapSeconds)秒）ごとに電圧 \(chargeRange) 滞在時間を積算",
                "短距離走行判定（評価トリップ n=\(evaluatedTripCount)）: 距離 < \(shortDist) または走行時間 < \(shortMinutes) 分",
            ],
            formulaExpression: "Balance = 100 * (0.65 * (T_adequate / T_total) + 0.35 * (1 - R_short_trip))",
            referenceThresholds: [
                .init(label: "適正充電電圧帯", valueText: chargeRange),
                .init(label: "短距離しきい値", valueText: "< \(shortDist) / < \(shortMinutes) min"),
                .init(label: "収支バランス安定目安", valueText: ">= 70.0"),
            ],
            sampleCount: sampleCount,
            limitations: [
                "暗電流・駐車中放電量および外部充電器による補充電は OBD ログに含まれません。",
                "累積走行距離が未取得のセッションは記録時間ベースで短距離判定を代替します。",
            ]
        )
    }

    /// MIL 点灯距離および DTC 消去後距離履歴の算出根拠を生成します。
    ///
    /// 責務: `01/21` と `01/31` の参照仕様および未取得時の `nil` 保持方針を明示します。
    private static func buildDiagnosticDistanceEvidence(
        sampleCount: Int
    ) -> CalculationEvidenceDescriptor {
        CalculationEvidenceDescriptor(
            title: "analysis.electrical.diagnostic_distance.title",
            usedPIDs: [
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x21), label: "obd.pid.01.21.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x31), label: "obd.pid.01.31.name"),
            ],
            usedWeatherMetrics: [],
            extractionConditions: [
                "セッションごとに取得された 01/21（MIL 点灯後距離）および 01/31（消去後距離）の有効非負値を抽出",
                "未取得（nil）は 0 km へ変換せず欠測として区別保持",
            ],
            formulaExpression: "MIL_latest = last(PID_01_21), Clear_latest = last(PID_01_31)",
            referenceThresholds: [
                .init(label: "MIL 点灯走行距離観測基準", valueText: "0 km (未取得時は nil)"),
            ],
            sampleCount: sampleCount,
            limitations: [
                "アダプターや車両 ECU が 01/21 または 01/31 に非対応の場合、履歴は未取得（nil）となります。",
                "車両側で外部ツールによりコード消去が行われた場合、01/31 は 0 km 付近へリセットされます。",
            ]
        )
    }
}
