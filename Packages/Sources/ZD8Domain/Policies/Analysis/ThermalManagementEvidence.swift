import Foundation

/// 熱マネジメント解析の各指標に対する `CalculationEvidenceDescriptor` を構築するドメインファクトリです。
nonisolated public enum ThermalManagementEvidence {
    /// 油温（`01/5C`）帯別熱負荷用の算出根拠記述モデルを生成します。
    ///
    /// 責務: 適用しきい値・連続区間集計法・累積熱負荷指数式を記録します。
    public static func oilThermalLoadDescriptor(
        profile: OilThermalThresholdProfile,
        sampleCount: Int
    ) -> CalculationEvidenceDescriptor {
        CalculationEvidenceDescriptor(
            title: "analysis.thermal.oil_heat_load.title",
            usedPIDs: [
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x5C), label: "obd.pid.01.5C.name")
            ],
            extractionConditions: [
                "有効値域内のエンジン油温 (01/5C) サンプル全件",
                "隣接間隔は中央値×3（上限 10 秒）以内の連続区間のみ滞在時間へ加算"
            ],
            formulaExpression: "HeatLoadIndex = min(100, 0.65*(40*R_warn + 100*R_sev) + 0.35*100*clamp((T_max - T_warn)/(T_sev - T_warn + 10), 0, 1))",
            referenceThresholds: [
                .init(label: "設定注意帯下限", valueText: String(format: "%.1f °C", profile.warningTemperatureCelsius)),
                .init(label: "設定高負荷帯下限", valueText: String(format: "%.1f °C", profile.severeTemperatureCelsius))
            ],
            sampleCount: sampleCount,
            limitations: [
                "熱負荷指数は設定温度しきい値に対する滞在比率と最高油温からの客観的指標であり、オイル管理の参考目安です。"
            ]
        )
    }

    /// 未暖気高回転／高負荷イベント用の算出根拠記述モデルを生成します。
    ///
    /// 責務: 未暖気上限温度・回転/負荷基準・代替水温使用有無を記録します。
    public static func coldRunStressDescriptor(
        thresholdCelsius: Double,
        evaluatedCount: Int,
        usedCoolantFallback: Bool
    ) -> CalculationEvidenceDescriptor {
        var limitations = [
            "暖気閾値未満の判定は油温 (01/5C) を優先し、油温未取得区間では冷却水温 (01/05) を参照します。"
        ]
        if evaluatedCount == 0 {
            limitations.append("温度（01/5C・01/05）および回転数（01/0C）／負荷（01/04）の同時サンプルが不足しています。")
        } else if usedCoolantFallback {
            limitations.append("油温 (01/5C) 未取得区間では冷却水温 (01/05) を代替温度として使用しています。")
        }
        return CalculationEvidenceDescriptor(
            title: "analysis.thermal.cold_run_stress.title",
            usedPIDs: [
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x5C), label: "obd.pid.01.5C.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x05), label: "obd.pid.01.05.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0C), label: "obd.pid.01.0C.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x04), label: "obd.pid.01.04.name")
            ],
            extractionConditions: [
                String(format: "油温 (01/5C) または代替水温 (01/05) < %.1f °C", thresholdCelsius),
                "回転数 (01/0C) ≥ 3500 rpm または 計算エンジン負荷 (01/04) ≥ 60.0 %",
                "10.0 秒以内の連続該当区間を 1 イベントとして集計"
            ],
            formulaExpression: "ColdRunEvent = (Temp < T_cold) ∧ (RPM ≥ 3500 ∨ Load ≥ 60%)",
            referenceThresholds: [
                .init(label: "未暖気温度上限", valueText: String(format: "%.1f °C", thresholdCelsius)),
                .init(label: "高回転下限", valueText: "3500 rpm"),
                .init(label: "高負荷下限", valueText: "60.0 %")
            ],
            sampleCount: evaluatedCount,
            limitations: limitations
        )
    }

    /// 冷却リカバリー観察用の算出根拠記述モデルを生成します。
    ///
    /// 責務: 高負荷・高温トリガーから低負荷回復区間の降下速度算出式を記録します。
    public static func coolingRecoveryDescriptor(
        episodeCount: Int,
        sampleCount: Int
    ) -> CalculationEvidenceDescriptor {
        let limitations = episodeCount == 0
            ? ["高負荷／高温後の連続した低負荷冷却区間（15 秒以上）が検出されませんでした。"]
            : ["外気温・走行風速・ファン作動状態の違いにより同一車両でも降下速度は変動します。"]
        return CalculationEvidenceDescriptor(
            title: "analysis.thermal.cooling_recovery.title",
            usedPIDs: [
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x05), label: "obd.pid.01.05.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x5C), label: "obd.pid.01.5C.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x04), label: "obd.pid.01.04.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0C), label: "obd.pid.01.0C.name")
            ],
            extractionConditions: [
                "高負荷 (≥ 60%)・高回転 (≥ 3500 rpm)・高温 (水温 ≥ 98°C または 油温 ≥ 注意帯) 到達後に低負荷 (< 40%) へ移行",
                "15〜300 秒間の連続観察区間における始点〜終点の温度降下速度を算出"
            ],
            formulaExpression: "DropRate = (T_start - T_end) / (Δt_sec / 60)  [°C/min]",
            referenceThresholds: [
                .init(label: "回復区間最小継続時間", valueText: "15 s"),
                .init(label: "高負荷トリガー下限", valueText: "60.0 %")
            ],
            sampleCount: sampleCount,
            limitations: limitations
        )
    }

    /// 巡航時水温安定帯観察用の算出根拠記述モデルを生成します。
    ///
    /// 責務: 巡航抽出条件・平均/標準偏差式・参考温度帯を記録します。
    public static func cruiseCoolantDescriptor(sampleCount: Int) -> CalculationEvidenceDescriptor {
        let limitations = sampleCount == 0
            ? ["巡航条件（車速 ≥ 40 km/h かつ暖気後または開始 5 分以降）を満たす水温 (01/05) が不足しています。"]
            : ["外気温・登坂負荷・車種ごとのサーモスタット設定開弁温度により目標安定帯は異なります。"]
        return CalculationEvidenceDescriptor(
            title: "analysis.thermal.cruise_coolant.title",
            usedPIDs: [
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x05), label: "obd.pid.01.05.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0D), label: "obd.pid.01.0D.name")
            ],
            extractionConditions: [
                "車速 (01/0D) ≥ 40.0 km/h",
                "水温 75.0°C 到達後 または セッション開始 300 秒経過後"
            ],
            formulaExpression: "T_avg = (1/n) Σ T_i,  σ_T = sqrt( Σ(T_i - T_avg)^2 / (n - 1) )",
            referenceThresholds: [
                .init(label: "低温側傾向上限", valueText: "78.0 °C"),
                .init(label: "高温側傾向下限", valueText: "100.0 °C"),
                .init(label: "変動幅拡大目安 σ", valueText: "5.0 °C")
            ],
            sampleCount: sampleCount,
            limitations: limitations
        )
    }
}
