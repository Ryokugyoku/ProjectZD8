import Foundation

/// エンジン燃焼解析の各指標に対する `CalculationEvidenceDescriptor` を構築するドメインファクトリです。
nonisolated public enum EngineCombustionEvidence {
    /// 湿り空気密度補正 LTFT 解析用の算出根拠記述モデルを生成します。
    ///
    /// 責務: 使用 PID・気象3要素・補正式・欠損時未考慮事項を漏れなく記録します。
    public static func ltftDescriptor(
        hasBank2: Bool,
        sampleCount: Int,
        correctedCount: Int,
        uncorrectedCount: Int
    ) -> CalculationEvidenceDescriptor {
        var usedPIDs = [CalculationEvidenceDescriptor.PIDReference(
            request: OBDPIDRequest(service: 0x01, pid: 0x07),
            label: "obd.pid.01.07.name"
        )]
        if hasBank2 {
            usedPIDs.append(CalculationEvidenceDescriptor.PIDReference(
                request: OBDPIDRequest(service: 0x01, pid: 0x09),
                label: "obd.pid.01.09.name"
            ))
        }
        let limitations = ltftLimitations(
            sampleCount: sampleCount,
            correctedCount: correctedCount,
            uncorrectedCount: uncorrectedCount
        )
        return CalculationEvidenceDescriptor(
            title: "analysis.engine.ltft_air_density.title",
            usedPIDs: usedPIDs,
            usedWeatherMetrics: correctedCount > 0 ? [.temperatureCelsius, .pressureHectopascals, .humidityRatio] : [],
            extractionConditions: [
                "有効値域内の LTFT（01/07・01/09）サンプルを全件抽出",
                "セッションごとの WeatherKit 平均気温・気圧・相対湿度から湿り空気密度 ρ を算出"
            ],
            formulaExpression: "ΔLTFT_weather = (ρ / 1.225 - 1) × 100 [%],  LTFT_corr = LTFT_raw - ΔLTFT_weather",
            referenceThresholds: [
                .init(label: "標準大気密度 ρ0", valueText: "1.225 kg/m³"),
                .init(label: "補正後 LTFT 確認目安", valueText: "±5.0 %")
            ],
            sampleCount: sampleCount,
            limitations: limitations
        )
    }

    /// 暖気後アイドリング定点観察用の算出根拠記述モデルを生成します。
    ///
    /// 責務: 定常アイドル抽出条件・回転ブレ算出式・開度 PID 欠損注記を記録します。
    public static func warmIdleDescriptor(
        sampleCount: Int,
        usedThrottleFallback: Bool
    ) -> CalculationEvidenceDescriptor {
        var limitations = ["エアコンコンプレッサー作動や電気負荷（冷却ファン・デフォッガー）によるアイドル上昇は区別していません。"]
        if usedThrottleFallback {
            limitations.append("アクセル／スロットル開度 PID が一部未取得のため、回転数・車速・水温のみで定常アイドルを推定した区間を含みます。")
        }
        if sampleCount == 0 {
            limitations.append("抽出条件（水温 ≥ 80°C・車速 ≤ 1 km/h・定常回転）を満たすサンプルが不足しています。")
        }
        return CalculationEvidenceDescriptor(
            title: "analysis.engine.warm_idle.title",
            usedPIDs: [
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0C), label: "obd.pid.01.0C.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x05), label: "obd.pid.01.05.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0D), label: "obd.pid.01.0D.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0B), label: "obd.pid.01.0B.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x07), label: "obd.pid.01.07.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x06), label: "obd.pid.01.06.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0E), label: "obd.pid.01.0E.name")
            ],
            extractionConditions: [
                "水温 (01/05) ≥ 80.0 °C かつ 車速 (01/0D) ≤ 1.0 km/h",
                "アクセル (01/49) ≤ 5.0% または スロットル (01/45 ≤ 5.0%, 01/11 ≤ 20.0%)",
                "エンジン回転数 (01/0C) 400〜2000 rpm（近接 ±3.0 秒以内で同期）"
            ],
            formulaExpression: "σ_rpm = sqrt( Σ(rpm_i - mean_rpm)^2 / (n - 1) )",
            referenceThresholds: [
                .init(label: "暖気完了水温下限", valueText: "80.0 °C"),
                .init(label: "停車車速上限", valueText: "1.0 km/h")
            ],
            sampleCount: sampleCount,
            limitations: limitations
        )
    }

    /// 減速負圧観察用の算出根拠記述モデルを生成します。
    ///
    /// 責務: 減速条件・使用 PID・MAP 統計式および物理限界を記録します。
    public static func decelerationVacuumDescriptor(sampleCount: Int) -> CalculationEvidenceDescriptor {
        let limitations = sampleCount == 0
            ? ["減速条件（車速・回転数・アクセル閉）および MAP (01/0B) を同時に満たすサンプルが不足しています。"]
            : ["過給機搭載車や勾配・補機負荷により減速負圧の到達水準は変動します。"]
        return CalculationEvidenceDescriptor(
            title: "analysis.engine.deceleration_vacuum.title",
            usedPIDs: [
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0B), label: "obd.pid.01.0B.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0D), label: "obd.pid.01.0D.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0C), label: "obd.pid.01.0C.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x49), label: "obd.pid.01.49.name")
            ],
            extractionConditions: [
                "車速 (01/0D) > 5.0 km/h かつ エンジン回転数 (01/0C) ≥ 1200 rpm",
                "アクセル (01/49) ≤ 2.0% または スロットル閉 (01/45 ≤ 2.0%, 01/11 ≤ 16.0%)"
            ],
            formulaExpression: "MAP_min = min(MAP_decel),  MAP_avg = (1/n) Σ MAP_decel",
            referenceThresholds: [
                .init(label: "減速判定車速下限", valueText: "5.0 km/h"),
                .init(label: "減速判定回転数下限", valueText: "1200 rpm")
            ],
            sampleCount: sampleCount,
            limitations: limitations
        )
    }

    /// 高負荷点火時期マージン観察用の算出根拠記述モデルを生成します。
    ///
    /// 責務: 高負荷抽出条件・進角統計式および ECU 制御特性に関する注記を記録します。
    public static func ignitionMarginDescriptor(sampleCount: Int) -> CalculationEvidenceDescriptor {
        let limitations = sampleCount == 0
            ? ["高負荷（01/04 または 01/43 ≥ 60%）と点火時期（01/0E）の同時サンプルが不足しています。"]
            : ["目標進角は吸気温・ノック学習・燃料オクタン価・ギア段に応じて ECU が動的に制御します。"]
        return CalculationEvidenceDescriptor(
            title: "analysis.engine.ignition_margin.title",
            usedPIDs: [
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0E), label: "obd.pid.01.0E.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x04), label: "obd.pid.01.04.name")
            ],
            extractionConditions: [
                "計算エンジン負荷 (01/04) または 絶対負荷 (01/43) ≥ 60.0 %（近接 ±3.0 秒以内）"
            ],
            formulaExpression: "Advance_avg = (1/n) Σ θ_i,  Advance_min = min(θ_i)",
            referenceThresholds: [
                .init(label: "高負荷判定下限", valueText: "60.0 %")
            ],
            sampleCount: sampleCount,
            limitations: limitations
        )
    }

    /// O2 センサー揺らぎ比観察用の算出根拠記述モデルを生成します。
    ///
    /// 責務: 信号種別・上下流標準偏差比の算出式とサンプル数を記録します。
    public static func o2FluctuationDescriptor(
        signalKind: EngineCombustionAnalysisResult.OxygenSensorFluctuationObservation.SignalKind,
        usedPIDs: [CalculationEvidenceDescriptor.PIDReference],
        sampleCount: Int
    ) -> CalculationEvidenceDescriptor {
        CalculationEvidenceDescriptor(
            title: "analysis.engine.o2_fluctuation.title",
            usedPIDs: usedPIDs,
            extractionConditions: [
                "同一信号種別（\(signalKind == .voltage ? "電圧 V" : "等価比 ratio")）の上流・下流センサーが各 2 点以上存在すること"
            ],
            formulaExpression: "FluctuationRatio = σ_downstream / σ_upstream",
            referenceThresholds: [
                .init(label: "下流振幅抑制傾向目安", valueText: "< 0.40")
            ],
            sampleCount: sampleCount,
            limitations: [
                "燃料カット中や冷間オープンループ中のデータも含めた全体標準偏差比であり、単独での部品良否判定には使用できません。"
            ]
        )
    }

    /// LTFT 補正の気象欠損状況に応じた未考慮事項一覧を生成します。
    ///
    /// 責務: 欠損パターンごとに適切な透明性注記を組み立てます。
    private static func ltftLimitations(
        sampleCount: Int,
        correctedCount: Int,
        uncorrectedCount: Int
    ) -> [String] {
        var list = [
            "MAF・空燃比フィードバックの個体差や燃料性状差は補正モデルに含まれません。",
            "標準状態空気密度 ρ0 = 1.225 kg/m³ を基準とした線形近似比較であり、参考目安として扱います。"
        ]
        if sampleCount == 0 {
            list.append("有効な LTFT（01/07 または 01/09）サンプルが取得されていないため算出対象外です。")
        } else if uncorrectedCount > 0 && correctedCount == 0 {
            list.append("気象データ（気温・気圧・相対湿度）が欠損しているため湿り空気密度補正を適用せず実測 LTFT を出力しています。")
        } else if uncorrectedCount > 0 {
            list.append("一部セッションで気象データが欠損しているため、該当サンプルは補正なしフォールバックで集計しています。")
        }
        return list
    }
}
