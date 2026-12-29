import Foundation
import ZD8Domain

/// 単一セッション推移チャートの表現モードです。
nonisolated public enum TrendChartRenderMode: String, Codable, Sendable, Equatable {
    /// 状態フラグ（`state` 単位）を離散状態帯として描画するモードです。
    case discreteBinaryBand
    /// 低頻度・疎サンプリングの観測をステップ線または点列として描画するモードです。
    case sparseStepOrPoints
    /// 連続計測波形を適応ギャップ切断付きで描画するモードです。
    case continuousWaveformWithGapBreaks
}

/// 通信途絶や長大空白を跨がずに連続計測された推移チャートの 1 セグメントです。
nonisolated public struct SessionPIDSeriesSegment: Codable, Sendable, Equatable, Identifiable {
    /// セッション内でのセグメント連番（0 始まり）です。
    public let id: Int
    /// この連続区間に含まれる観測点列です。
    public let points: [SessionPIDSeries.Point]

    /// チャート描画セグメントを生成します。
    ///
    /// 責務: 単一連続計測区間に属する識別子と観測点列を保持します。
    public init(id: Int, points: [SessionPIDSeries.Point]) {
        self.id = id
        self.points = points
    }
}

/// PID時系列の1系列を用途別表示と折れ線グラフへ渡す状態です。
nonisolated public struct SessionPIDSeries: Identifiable, Codable, Equatable, Sendable {
    /// 折れ線上の1観測点です。
    nonisolated public struct Point: Identifiable, Codable, Equatable, Sendable {
        /// Rawログ順序に由来する安定識別子です。
        public let id: Int64
        /// 応答を観測した日時です。
        public let observedAt: Date
        /// 数式変換後の値です。
        public let value: Double

        /// 観測点を生成します。
        ///
        /// 責務: 順序識別子・観測日時・数式変換後値を不変の観測点として保持します。
        public init(id: Int64, observedAt: Date, value: Double) {
            self.id = id
            self.observedAt = observedAt
            self.value = value
        }
    }

    /// ServiceとPIDからなる系列識別子です。
    public let id: OBDPIDRequest
    /// PID定義が提供する表示名キーです。
    public let nameKey: String?
    /// 数値の単位です。
    public let unit: String
    /// 車種専用PIDの場合に表示する型式です。
    public let vehicleModelCode: String?
    /// 元タイムラインに存在するこのPIDの数値化済み総件数です。
    public let totalPointCount: Int
    /// 全数値化済み観測の最小値です。
    public let minimumValue: Double
    /// 全数値化済み観測の算術平均です。
    public let averageValue: Double
    /// 全数値化済み観測の最大値です。
    public let maximumValue: Double
    /// セッション内で最後に観測した数値です。
    public let latestValue: Double
    /// PIDの意味とグラフから観察できる内容を説明するローカライズキーです。
    public let interpretationKey: String
    /// 同義指標統合用の共通指標キーです（未設定時は `nil`）。
    public var canonicalMetricKey: String? = nil
    /// セッション内の観測順に並ぶ表示用代表点です。
    public let points: [Point]
    /// 推移チャートの推奨表現モードです。
    public let renderMode: TrendChartRenderMode
    /// 適応ギャップ切断で分割された連続観測セグメント列です。
    public let segments: [SessionPIDSeriesSegment]
    /// 観測点列全体から算出した実効サンプリング周波数（Hz）です。算出不能時は `nil` です。
    public let effectiveSampleRateHz: Double?
    /// 有効間隔（`dt > 0`）の実測中央値（秒）です。算出不能時は `nil` です。
    public let medianGapSeconds: TimeInterval?
    /// 描画セグメントを切断する適応ギャップしきい値（秒）です。算出不能時は `nil` です。
    public let breakGapSeconds: TimeInterval?
    /// `breakGapSeconds` を超えた未計測区間（開始〜終了時刻）の配列です。
    public let gapIntervals: [ClosedRange<Date>]

    /// PID時系列のグラフ表示状態を初期化します。
    ///
    /// 責務: 統計値・代表点列・3 表現モード・適応ギャップ切断セグメント情報を保持します。
    public init(
        id: OBDPIDRequest,
        nameKey: String?,
        unit: String,
        vehicleModelCode: String?,
        totalPointCount: Int,
        minimumValue: Double,
        averageValue: Double,
        maximumValue: Double,
        latestValue: Double,
        interpretationKey: String,
        canonicalMetricKey: String? = nil,
        points: [Point],
        renderMode: TrendChartRenderMode = .continuousWaveformWithGapBreaks,
        segments: [SessionPIDSeriesSegment] = [],
        effectiveSampleRateHz: Double? = nil,
        medianGapSeconds: TimeInterval? = nil,
        breakGapSeconds: TimeInterval? = nil,
        gapIntervals: [ClosedRange<Date>] = []
    ) {
        self.id = id
        self.nameKey = nameKey
        self.unit = unit
        self.vehicleModelCode = vehicleModelCode
        self.totalPointCount = totalPointCount
        self.minimumValue = minimumValue
        self.averageValue = averageValue
        self.maximumValue = maximumValue
        self.latestValue = latestValue
        self.interpretationKey = interpretationKey
        self.canonicalMetricKey = canonicalMetricKey
        self.points = points
        self.renderMode = renderMode
        self.segments = segments
        self.effectiveSampleRateHz = effectiveSampleRateHz
        self.medianGapSeconds = medianGapSeconds
        self.breakGapSeconds = breakGapSeconds
        self.gapIntervals = gapIntervals
    }
}

/// 観測値が属した数値帯と推定滞在時間です。
nonisolated struct SessionDurationBand: Identifiable, Codable, Equatable, Sendable {
    /// 数値帯の下限を安定識別子として使用します。
    var id: Double { lowerBound }
    /// 数値帯に含める下限値です。
    let lowerBound: Double
    /// 数値帯から除外する上限値です。
    let upperBound: Double
    /// 長い欠測を除いた観測間隔の合計秒数です。
    let duration: TimeInterval
    /// 同じPIDで集計できた全時間に占める割合です。
    let proportion: Double
}

/// 1セッションの走行傾向を表す集計状態です。
nonisolated struct SessionPerformanceSummary: Codable, Equatable, Sendable {
    /// データがない初期状態です。
    static let empty = SessionPerformanceSummary(
        speedBands: [],
        rpmBands: [],
        estimatedMovingDuration: nil,
        estimatedDistanceKilometers: nil
    )
    /// 車速を10 km/h単位へ集計した上位帯です。
    let speedBands: [SessionDurationBand]
    /// 回転数を500 rpm単位へ集計した上位帯です。
    let rpmBands: [SessionDurationBand]
    /// 車速が1 km/h以上だった信頼できる観測間隔の合計です。
    let estimatedMovingDuration: TimeInterval?
    /// 車速観測を時間積分した参考走行距離です。
    let estimatedDistanceKilometers: Double?
}

/// 車両部品・系統に結び付く1件の観測要約です。
nonisolated struct SessionComponentInsight: Identifiable, Codable, Equatable, Sendable {
    /// 部品・系統の表示分類です。
    nonisolated enum Component: String, Codable, Equatable, Sendable {
        /// ECU電源電圧から観察する充電・電源系です。
        case electrical
        /// 冷却水温または油温から観察する冷却・潤滑系です。
        case thermal
        /// 燃料補正または吸入空気量から観察する燃料・吸気系です。
        case fuelAndIntake
        /// 触媒またはDPF温度から観察する排気後処理系です。
        case exhaust
        /// 故障コード消去後またはMIL点灯中の累積距離から観察する診断履歴です。
        case diagnostics
    }

    /// 対象PIDを安定識別子として使用します。
    var id: OBDPIDRequest { series.id }
    /// 観察対象の部品・系統です。
    let component: Component
    /// 集計値と説明を提供するPID系列です。
    let series: SessionPIDSeries
}

/// 2件のPIDを近接時刻で対応付けた散布図状態です。
nonisolated struct SessionPIDRelationship: Identifiable, Codable, Equatable, Sendable {
    /// 散布図上の1対応点です。
    nonisolated struct Point: Identifiable, Codable, Equatable, Sendable {
        /// 対応元系列のRawログ順序に由来する安定識別子です。
        let id: Int64
        /// 横軸PIDの値です。
        let x: Double
        /// 縦軸PIDの値です。
        let y: Double
    }

    /// PID組を表す安定識別子です。
    let id: String
    /// 横軸へ使用するPID系列です。
    let xSeries: SessionPIDSeries
    /// 縦軸へ使用するPID系列です。
    let ySeries: SessionPIDSeries
    /// 近接時刻で対応付けられた散布点です。
    let points: [Point]
}

/// バックグラウンド集計から一括反映するグラフ表示状態です。
nonisolated struct SessionLogVisualizationSnapshot: Codable, Equatable, Sendable {
    /// Service/PID単位の折れ線系列です。
    let series: [SessionPIDSeries]
    /// 速度帯と回転域の推定滞在時間をまとめた走行サマリーです。
    let performanceSummary: SessionPerformanceSummary
    /// 取得できたPIDを部品・系統へ結び付けた観察候補です。
    let componentInsights: [SessionComponentInsight]
    /// 近接時刻で対応付けた代表PID組です。
    let relationships: [SessionPIDRelationship]
}

/// 数値化済みPID時系列を用途別系列と代表的な相関候補へ変換します。
nonisolated enum SessionLogVisualizationBuilder {
    /// 1系列のグラフへ渡す最大代表点数です。
    private static let maximumChartPointCount = 600
    /// 散布図で比較する標準PIDの組です。
    private static let relationshipPairs: [(OBDPIDRequest, OBDPIDRequest)] = [
        (.init(service: 0x01, pid: 0x0C), .init(service: 0x01, pid: 0x0D)),
        (.init(service: 0x01, pid: 0x0C), .init(service: 0x01, pid: 0x04)),
        (.init(service: 0x01, pid: 0x0C), .init(service: 0x01, pid: 0x10)),
        (.init(service: 0x01, pid: 0x11), .init(service: 0x01, pid: 0x04)),
        (.init(service: 0x01, pid: 0x06), .init(service: 0x01, pid: 0x07))
    ]

    /// 解析済みタイムラインから全グラフ表示状態を一度だけ構築します。
    ///
    /// 責務: `.experimental`・`.localCustom` 除外・同義指標重複排除のうえで、折れ線・走行サマリー・部品観察・相関を構築します。
    static func build(
        from timeline: [SessionLogAnalysisState.TimelineSample],
        metricPreferences: [String: OBDPIDRequest] = [:]
    ) -> SessionLogVisualizationSnapshot {
        let verifiedTimeline = verifiedOnlyTimeline(timeline)
        let series = series(from: verifiedTimeline, metricPreferences: metricPreferences)
        return SessionLogVisualizationSnapshot(
            series: series,
            performanceSummary: performanceSummary(from: verifiedTimeline),
            componentInsights: componentInsights(from: series),
            relationships: relationships(from: series, standardPairs: relationshipPairs)
        )
    }

    /// 数値化済みサンプルをService/PID単位の折れ線系列へまとめます。
    ///
    /// 責務: `.experimental`・`.localCustom` 除外と同一セッション内同義指標重複排除を行い、3 表現モードと適応ギャップ切断情報を含む数値系列を返します。
    static func series(
        from timeline: [SessionLogAnalysisState.TimelineSample],
        metricPreferences: [String: OBDPIDRequest] = [:]
    ) -> [SessionPIDSeries] {
        let verifiedTimeline = verifiedOnlyTimeline(timeline)
        let adoptedRequests = resolveAdoptedRequests(from: verifiedTimeline, metricPreferences: metricPreferences)
        let decoded = verifiedTimeline.compactMap { sample -> (OBDPIDRequest, SessionLogAnalysisState.TimelineSample, Double)? in
            let req = request(of: sample)
            guard adoptedRequests.contains(req),
                  let value = sample.value,
                  value.isFinite else {
                return nil
            }
            return (req, sample, value)
        }
        return Dictionary(grouping: decoded, by: { $0.0 })
            .map { request, samples in
                let first = samples[0].1
                let unit = first.unit ?? ""
                let values = samples.map(\.2)
                let rawPoints = samples.map {
                    SessionPIDSeries.Point(id: $0.1.sequence, observedAt: $0.1.observedAt, value: $0.2)
                }
                let metadata = seriesChartMetadata(
                    rawPoints: rawPoints,
                    unit: unit,
                    canonicalMetricKey: first.canonicalMetricKey,
                    maxChartPointCount: maximumChartPointCount
                )
                return SessionPIDSeries(
                    id: request,
                    nameKey: first.nameKey,
                    unit: unit,
                    vehicleModelCode: first.vehicleModelCode,
                    totalPointCount: samples.count,
                    minimumValue: values.min() ?? 0,
                    averageValue: values.reduce(0, +) / Double(values.count),
                    maximumValue: values.max() ?? 0,
                    latestValue: samples.last?.2 ?? 0,
                    interpretationKey: interpretationKey(for: request, canonicalMetricKey: first.canonicalMetricKey),
                    canonicalMetricKey: first.canonicalMetricKey,
                    points: metadata.points,
                    renderMode: metadata.renderMode,
                    segments: metadata.segments,
                    effectiveSampleRateHz: metadata.effectiveSampleRateHz,
                    medianGapSeconds: metadata.medianGapSeconds,
                    breakGapSeconds: metadata.breakGapSeconds,
                    gapIntervals: metadata.gapIntervals
                )
            }
            .sorted { lhs, rhs in
                (lhs.id.service, lhs.id.pid, lhs.id.header.map(Int.init) ?? -1)
                    < (rhs.id.service, rhs.id.pid, rhs.id.header.map(Int.init) ?? -1)
            }
    }

    /// 共通指標キーごとの観察ガイドローカライズキー対応表です。
    private static let canonicalInterpretationKeys: [CanonicalMetricKey: String] = [
        .atFluidTemperature: "analysis.trend.guide.zd8_atf",
        .odometer: "analysis.trend.guide.odometer",
        .engineSpeed: "analysis.trend.guide.rpm",
        .vehicleSpeed: "analysis.trend.guide.speed",
        .calculatedEngineLoad: "analysis.trend.guide.load",
        .engineCoolantTemperature: "analysis.trend.guide.coolant",
        .shortTermFuelTrimBank1: "analysis.trend.guide.fuel_trim",
        .longTermFuelTrimBank1: "analysis.trend.guide.fuel_trim",
        .shortTermFuelTrimBank2: "analysis.trend.guide.fuel_trim",
        .longTermFuelTrimBank2: "analysis.trend.guide.fuel_trim",
        .massAirFlowRate: "analysis.trend.guide.maf",
        .absoluteThrottlePosition: "analysis.trend.guide.throttle",
        .relativeThrottlePosition: "analysis.trend.guide.throttle",
        .acceleratorPedalPositionD: "analysis.trend.guide.throttle",
        .acceleratorPedalPositionE: "analysis.trend.guide.throttle",
        .acceleratorPedalPositionF: "analysis.trend.guide.throttle",
        .relativeAcceleratorPedalPosition: "analysis.trend.guide.throttle",
        .runTimeSinceEngineStart: "analysis.trend.guide.runtime",
        .distanceWithMILOn: "analysis.trend.guide.mil_distance",
        .distanceSinceCodesCleared: "analysis.trend.guide.codes_cleared_distance",
        .catalystTemperatureB1S1: "analysis.trend.guide.exhaust_temperature",
        .dieselParticulateFilterTemperature: "analysis.trend.guide.exhaust_temperature",
        .batteryVoltage: "analysis.trend.guide.voltage",
        .engineOilTemperature: "analysis.trend.guide.oil_temperature"
    ]

    /// Service/PID 識別子ごとの観察ガイドローカライズキー対応表です。
    private static let interpretationKeys: [OBDPIDRequest: String] = [
        .init(service: 0x21, pid: 0x02): "analysis.trend.guide.zd8_distance",
        .init(service: 0x21, pid: 0x17): "analysis.trend.guide.zd8_atf",
        .init(service: 0x01, pid: 0x0C): "analysis.trend.guide.rpm",
        .init(service: 0x01, pid: 0x0D): "analysis.trend.guide.speed",
        .init(service: 0x01, pid: 0x04): "analysis.trend.guide.load",
        .init(service: 0x01, pid: 0x05): "analysis.trend.guide.coolant",
        .init(service: 0x01, pid: 0x06): "analysis.trend.guide.fuel_trim",
        .init(service: 0x01, pid: 0x07): "analysis.trend.guide.fuel_trim",
        .init(service: 0x01, pid: 0x08): "analysis.trend.guide.fuel_trim",
        .init(service: 0x01, pid: 0x09): "analysis.trend.guide.fuel_trim",
        .init(service: 0x01, pid: 0x10): "analysis.trend.guide.maf",
        .init(service: 0x01, pid: 0x11): "analysis.trend.guide.throttle",
        .init(service: 0x01, pid: 0x45): "analysis.trend.guide.throttle",
        .init(service: 0x01, pid: 0x47): "analysis.trend.guide.throttle",
        .init(service: 0x01, pid: 0x48): "analysis.trend.guide.throttle",
        .init(service: 0x01, pid: 0x49): "analysis.trend.guide.throttle",
        .init(service: 0x01, pid: 0x4A): "analysis.trend.guide.throttle",
        .init(service: 0x01, pid: 0x4B): "analysis.trend.guide.throttle",
        .init(service: 0x01, pid: 0x4C): "analysis.trend.guide.throttle",
        .init(service: 0x01, pid: 0x5A): "analysis.trend.guide.throttle",
        .init(service: 0x01, pid: 0x8D): "analysis.trend.guide.throttle",
        .init(service: 0x01, pid: 0x1F): "analysis.trend.guide.runtime",
        .init(service: 0x01, pid: 0x21): "analysis.trend.guide.mil_distance",
        .init(service: 0x01, pid: 0x31): "analysis.trend.guide.codes_cleared_distance",
        .init(service: 0x01, pid: 0xA6): "analysis.trend.guide.odometer",
        .init(service: 0x01, pid: 0x3C): "analysis.trend.guide.exhaust_temperature",
        .init(service: 0x01, pid: 0x3D): "analysis.trend.guide.exhaust_temperature",
        .init(service: 0x01, pid: 0x3E): "analysis.trend.guide.exhaust_temperature",
        .init(service: 0x01, pid: 0x3F): "analysis.trend.guide.exhaust_temperature",
        .init(service: 0x01, pid: 0x7C): "analysis.trend.guide.exhaust_temperature",
        .init(service: 0x01, pid: 0x42): "analysis.trend.guide.voltage",
        .init(service: 0x01, pid: 0x5C): "analysis.trend.guide.oil_temperature"
    ]

    /// PIDの意味と折れ線から観察できる内容を説明キーへ変換します。
    ///
    /// 責務: 共通指標キーとPID識別子の双方から観察ガイドキーを解決します。
    private static func interpretationKey(for request: OBDPIDRequest, canonicalMetricKey: String?) -> String {
        if let explicit = interpretationKeys[request] {
            return explicit
        }
        if let canonicalMetricKey,
           let metric = CanonicalMetricKey(rawValue: canonicalMetricKey),
           let mapped = canonicalInterpretationKeys[metric] {
            return mapped
        }
        return "analysis.trend.guide.generic"
    }

    /// `.experimental` および `.localCustom` 定義サンプルを除外したタイムラインを返します。
    ///
    /// 責務: 統計・グラフ・相関から未校正実験PIDおよびローカルカスタムPIDを完全除外します。
    private static func verifiedOnlyTimeline(
        _ timeline: [SessionLogAnalysisState.TimelineSample]
    ) -> [SessionLogAnalysisState.TimelineSample] {
        timeline.filter {
            $0.verificationStatus != .experimental && $0.originKind != .localCustom
        }
    }

    /// タイムラインサンプルから `OBD` 要求識別子を組み立てます。
    ///
    /// 責務: `MainActor` 隔離計算プロパティを経由せず安全に `OBDPIDRequest` を生成します。
    private static func request(of sample: SessionLogAnalysisState.TimelineSample) -> OBDPIDRequest {
        OBDPIDRequest(service: sample.service, pid: sample.pid, header: sample.header)
    }

    /// タイムライン内の同義指標を重複排除し、採用する `OBDPIDRequest` 集合を返します。
    ///
    /// 責務: 採用元設定および標準優先ポリシーでセッション内同義指標を 1 件へ絞ります。
    private static func resolveAdoptedRequests(
        from timeline: [SessionLogAnalysisState.TimelineSample],
        metricPreferences: [String: OBDPIDRequest]
    ) -> Set<OBDPIDRequest> {
        var definitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
        var requests: Set<OBDPIDRequest> = []
        for sample in timeline {
            let req = request(of: sample)
            requests.insert(req)
            guard definitions[req] == nil, let metricKey = sample.canonicalMetricKey else { continue }
            definitions[req] = OBDPIDDefinition(
                service: sample.service,
                pid: sample.pid,
                header: sample.header,
                vehicleModelCode: sample.vehicleModelCode,
                canonicalMetricKey: metricKey,
                nameKey: sample.nameKey ?? "",
                requiredByteCount: nil,
                formula: nil,
                unit: sample.unit ?? "",
                minimumValue: nil,
                maximumValue: nil,
                verificationStatus: sample.verificationStatus ?? .verified,
                masterSource: sample.masterSource ?? .bundled,
                sourceURI: "local://timeline",
                revision: sample.appliedDefinitionRevision ?? 1,
                originKind: sample.originKind ?? .officialAdmin
            )
        }
        return AnalysisWorkspaceDefinitionResolver.resolveSessionAdoptedRequests(
            for: requests,
            definitions: definitions,
            preferences: metricPreferences
        )
    }
}
