import Foundation

/// 未デコードRawログとPID定義から走行KPI 4指標の最大値および高温ピーク閾値判定を提供します。
///
/// 対象は標準OBD Service 01 の 4 PID（回転数・車速・油温・水温）に限定し、
/// 未取得や変換不能・非有限値のエントリは 0 埋めせず安全にスキップします。
nonisolated public struct ConnectionSessionDrivingKPIExtractor: Sendable {
    /// 最高エンジン回転数（`0x01 / 0x0C`）のPID識別子です。
    public static let rpmRequest = OBDPIDRequest(service: 0x01, pid: 0x0C)
    /// 最高車速（`0x01 / 0x0D`）のPID識別子です。
    public static let speedRequest = OBDPIDRequest(service: 0x01, pid: 0x0D)
    /// 最高エンジン油温（`0x01 / 0x5C`）のPID識別子です。
    public static let oilTemperatureRequest = OBDPIDRequest(service: 0x01, pid: 0x5C)
    /// 最高冷却水温（`0x01 / 0x05`）のPID識別子です。
    public static let coolantTemperatureRequest = OBDPIDRequest(service: 0x01, pid: 0x05)

    /// 走行KPI集計対象となる4 PIDの集合です。
    public static let targetRequests: Set<OBDPIDRequest> = [
        rpmRequest,
        speedRequest,
        oilTemperatureRequest,
        coolantTemperatureRequest
    ]

    /// 冷却水温の視覚ピーク強調を行う参考高温閾値（°C）です。
    public static let coolantPeakThresholdCelsius: Double = 100
    /// エンジン油温の視覚ピーク強調を行う参考高温閾値（°C）です。
    public static let oilPeakThresholdCelsius: Double = 120

    /// ページング読取で走行KPI 4指標を段階集計する蓄積状態です。
    public struct Accumulator: Equatable, Sendable {
        /// これまで観測した最高エンジン回転数（rpm）です。
        public private(set) var maxRPM: Double?
        /// これまで観測した最高車速（km/h）です。
        public private(set) var maxSpeedKilometersPerHour: Double?
        /// これまで観測した最高エンジン油温（°C）です。
        public private(set) var maxOilTemperatureCelsius: Double?
        /// これまで観測した最高冷却水温（°C）です。
        public private(set) var maxCoolantTemperatureCelsius: Double?

        /// 空の蓄積状態を生成します。
        ///
        /// 責務: 全4指標が未取得（`nil`）の初期蓄積状態を生成します。
        public init() {}

        /// 1件のデコード済み有限値を該当指標の最大値へ反映します。
        ///
        /// 責務: 対象4 PIDの有限値のみを `nil` 始まりの最大値比較で更新し、負の温度も正しく保持します。
        /// - Parameters:
        ///   - request: 観測したOBD Service/PID。
        ///   - value: 制限付き数式で変換済みの数値。
        public mutating func record(request: OBDPIDRequest, value: Double) {
            guard value.isFinite else { return }
            switch request {
            case ConnectionSessionDrivingKPIExtractor.rpmRequest:
                maxRPM = Self.updatedMax(maxRPM, candidate: value)
            case ConnectionSessionDrivingKPIExtractor.speedRequest:
                maxSpeedKilometersPerHour = Self.updatedMax(maxSpeedKilometersPerHour, candidate: value)
            case ConnectionSessionDrivingKPIExtractor.oilTemperatureRequest:
                maxOilTemperatureCelsius = Self.updatedMax(maxOilTemperatureCelsius, candidate: value)
            case ConnectionSessionDrivingKPIExtractor.coolantTemperatureRequest:
                maxCoolantTemperatureCelsius = Self.updatedMax(maxCoolantTemperatureCelsius, candidate: value)
            default:
                break
            }
        }

        /// これまでの蓄積結果から確定済みの走行KPI値型を生成します。
        ///
        /// 責務: 蓄積した4指標（未取得は `nil`）と算出確定日時を不変の `ConnectionSessionDrivingKPI` へ変換します。
        /// - Parameter computedAt: KPIを集計確定した日時。
        /// - Returns: 集計済みの走行KPI値型。
        public func finalize(computedAt: Date = Date()) -> ConnectionSessionDrivingKPI {
            ConnectionSessionDrivingKPI(
                maxRPM: maxRPM,
                maxSpeedKilometersPerHour: maxSpeedKilometersPerHour,
                maxOilTemperatureCelsius: maxOilTemperatureCelsius,
                maxCoolantTemperatureCelsius: maxCoolantTemperatureCelsius,
                computedAt: computedAt
            )
        }

        /// 現在値と候補値の大きい方を返します。
        ///
        /// 責務: `0` との比較バグを防ぐため `Double?` ベースで最大値を比較更新します。
        /// - Parameters:
        ///   - current: 現在の最大値（未取得時は `nil`）。
        ///   - candidate: 新しく得られた有限値。
        /// - Returns: 更新後の最大値。
        private static func updatedMax(_ current: Double?, candidate: Double) -> Double {
            guard let current else { return candidate }
            return max(current, candidate)
        }
    }

    /// PID数式を評価するDomainポリシーです。
    private let evaluator: OBDPIDFormulaEvaluator

    /// 式評価器を注入して抽出器を生成します。
    ///
    /// 責務: 制限付きPID数式の評価器を固定します。
    /// - Parameter evaluator: 応答バイトを数値化する評価器。
    public init(evaluator: OBDPIDFormulaEvaluator = .init()) {
        self.evaluator = evaluator
    }

    /// 新しい蓄積状態を生成します。
    ///
    /// 責務: ページング集計の開始時に使用する空の `Accumulator` を返します。
    /// - Returns: 初期状態の `Accumulator`。
    public func makeAccumulator() -> Accumulator {
        Accumulator()
    }

    /// Rawログ配列から走行KPI 4指標を一括抽出します。
    ///
    /// 責務: 与えられたRawログとPID定義から対象4 PIDの最大値を抽出し、確定日時付きの走行KPIを返します。
    /// - Parameters:
    ///   - entries: 集計対象の未デコードRawログ配列。
    ///   - definitions: Service/PIDで索引化したPID定義マップ。
    ///   - computedAt: 集計確定日時。
    /// - Returns: 集計済みの走行KPI値型。
    public func extract(
        from entries: [ConnectionSessionRawLogEntry],
        definitions: [OBDPIDRequest: OBDPIDDefinition],
        computedAt: Date = Date()
    ) -> ConnectionSessionDrivingKPI {
        var accumulator = makeAccumulator()
        ingest(entries, definitions: definitions, into: &accumulator)
        return accumulator.finalize(computedAt: computedAt)
    }

    /// Rawログ配列を既存の蓄積状態へ順次取り込みます。
    ///
    /// 責務: ページ読取で得た各Rawエントリを安全にデコードし、有効値のみ蓄積状態へ反映します。
    /// - Parameters:
    ///   - entries: 取り込むRawログ配列。
    ///   - definitions: Service/PIDで索引化したPID定義マップ。
    ///   - accumulator: 更新対象の蓄積状態。
    public func ingest(
        _ entries: [ConnectionSessionRawLogEntry],
        definitions: [OBDPIDRequest: OBDPIDDefinition],
        into accumulator: inout Accumulator
    ) {
        for entry in entries {
            let request = OBDPIDRequest(service: entry.service, pid: entry.pid)
            guard Self.targetRequests.contains(request),
                  let value = decodeValue(for: entry, request: request, definitions: definitions) else {
                continue
            }
            accumulator.record(request: request, value: value)
        }
    }

    /// 登録済みPID定義配列から走行KPI 4 PID用の高速検索マップを構築します。
    ///
    /// 責務: 対象4 PIDに該当する定義だけを先頭優先で索引化し、抽出処理の参照コストを最小化します。
    /// - Parameter definitions: 取得したPID定義配列。
    /// - Returns: 対象4 PIDに限定した定義マップ。
    public static func definitionLookup(from definitions: [OBDPIDDefinition]) -> [OBDPIDRequest: OBDPIDDefinition] {
        let pairs = definitions.compactMap { definition -> (OBDPIDRequest, OBDPIDDefinition)? in
            let request = OBDPIDRequest(service: definition.service, pid: definition.pid)
            guard targetRequests.contains(request) else { return nil }
            return (request, definition)
        }
        return Dictionary(pairs, uniquingKeysWith: { first, _ in first })
    }

    /// 指定PIDに対応する参考高温ピーク閾値（°C）を返します。
    ///
    /// 責務: 走行KPI 4指標のうち高温強調対象（水温・油温）の閾値定数を一元提供します。
    /// - Parameter request: 判定対象のOBD Service/PID。
    /// - Returns: 閾値（°C）。強調対象外のPIDでは `nil`。
    public static func peakThresholdCelsius(for request: OBDPIDRequest) -> Double? {
        switch request {
        case coolantTemperatureRequest:
            coolantPeakThresholdCelsius
        case oilTemperatureRequest:
            oilPeakThresholdCelsius
        default:
            nil
        }
    }

    /// 摂氏単位の温度が参考高温ピーク閾値へ到達しているかを判定します。
    ///
    /// 責務: 摂氏単位（`"C"` または `"℃"` を含む）かつ有限値が閾値以上の場合にのみピーク強調可と判定します。
    /// - Parameters:
    ///   - value: 判定する指標値。
    ///   - unit: 指標の単位文字列。
    ///   - threshold: 参考高温閾値（°C）。強調対象外では `nil`。
    /// - Returns: 摂氏単位かつ有限値で閾値以上のとき `true`。
    public static func isPeakExceeded(value: Double, unit: String, threshold: Double?) -> Bool {
        guard value.isFinite, let threshold else { return false }
        let isCelsius = unit.contains("C") || unit.contains("℃")
        return isCelsius && value >= threshold
    }

    /// 冷却水温が参考高温閾値（100°C）以上かを判定します。
    ///
    /// 責務: 冷却水温のピーク強調判定を共通閾値・単位条件へ委譲します。
    /// - Parameters:
    ///   - celsius: 冷却水温。
    ///   - unit: 単位文字列（既定 `"°C"`）。
    /// - Returns: 強調対象であれば `true`。
    public static func isCoolantPeakExceeded(_ celsius: Double, unit: String = "°C") -> Bool {
        isPeakExceeded(value: celsius, unit: unit, threshold: coolantPeakThresholdCelsius)
    }

    /// エンジン油温が参考高温閾値（120°C）以上かを判定します。
    ///
    /// 責務: エンジン油温のピーク強調判定を共通閾値・単位条件へ委譲します。
    /// - Parameters:
    ///   - celsius: エンジン油温。
    ///   - unit: 単位文字列（既定 `"°C"`）。
    /// - Returns: 強調対象であれば `true`。
    public static func isOilPeakExceeded(_ celsius: Double, unit: String = "°C") -> Bool {
        isPeakExceeded(value: celsius, unit: unit, threshold: oilPeakThresholdCelsius)
    }

    /// 1件のRawログエントリを定義数式で安全に数値化します。
    ///
    /// 責務: 定義不在・数式未設定・不正バイト長・評価エラー・非有限値を失敗例外ではなく `nil` として安全にスキップします。
    /// - Parameters:
    ///   - entry: デコード対象のRawログエントリ。
    ///   - request: 対象のService/PID。
    ///   - definitions: PID定義マップ。
    /// - Returns: 評価できた有限数値。デコード不能時は `nil`。
    private func decodeValue(
        for entry: ConnectionSessionRawLogEntry,
        request: OBDPIDRequest,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> Double? {
        guard let definition = definitions[request],
              definition.isDecodable,
              let value = try? evaluator.evaluate(definition, bytes: entry.payload),
              value.isFinite else {
            return nil
        }
        return value
    }
}
