import Foundation
import ZD8Domain

/// セッション詳細画面へ渡す走行KPI 1項目の表示モデルです。
///
/// 未取得指標（`nil`）は 0 埋めせずに項目一覧から除外し、高温目安到達時のみ `isHighlightedPeak` を `true` にします。
nonisolated struct ConnectionSessionDrivingKPIItem: Identifiable, Equatable, Sendable {
    /// 項目を識別する安定IDです。
    let id: String
    /// 項目の見出しを表すローカライズキーです。
    let titleKey: String
    /// 指定ロケール向けに整形済みの数値文字列です。
    let formattedValue: String
    /// 数値に添える単位文字列です。
    let unit: String
    /// 指標を表す SF Symbol 名です。
    let systemImage: String
    /// 高温目安に到達した視覚強調対象かどうかを示します。
    let isHighlightedPeak: Bool

    /// 走行KPI値型から表示可能な項目配列を生成します。
    ///
    /// 責務: `ConnectionSessionDrivingKPI` の有限な非 `nil` 指標だけを指定ロケール書式・単位・ピーク判定付きで構築します。
    /// - Parameters:
    ///   - kpi: 集計済みの走行KPI。
    ///   - locale: 数値整形に適用する Locale。既定は自動更新の現在ロケール。
    /// - Returns: 取得済み指標のみを保持する表示項目配列（最大4件、未取得のみなら空配列）。
    static func items(
        from kpi: ConnectionSessionDrivingKPI,
        locale: Locale = .autoupdatingCurrent
    ) -> [ConnectionSessionDrivingKPIItem] {
        var result: [ConnectionSessionDrivingKPIItem] = []
        if let maxRPM = kpi.maxRPM, maxRPM.isFinite {
            result.append(
                ConnectionSessionDrivingKPIItem(
                    id: "max-rpm",
                    titleKey: "analysis.summary_stats.max_rpm",
                    formattedValue: ConnectionSessionDetailTextFormatter.formattedDrivingKPIRPM(maxRPM, locale: locale),
                    unit: "rpm",
                    systemImage: "gauge.with.dots.needle.67percent",
                    isHighlightedPeak: false
                )
            )
        }
        if let maxSpeed = kpi.maxSpeedKilometersPerHour, maxSpeed.isFinite {
            result.append(
                makeDecimalItem(
                    id: "max-speed",
                    titleKey: "analysis.summary_stats.max_speed",
                    value: maxSpeed,
                    unit: "km/h",
                    systemImage: "road.lanes",
                    isHighlightedPeak: false,
                    locale: locale
                )
            )
        }
        if let maxOil = kpi.maxOilTemperatureCelsius, maxOil.isFinite {
            result.append(
                makeDecimalItem(
                    id: "max-oil",
                    titleKey: "analysis.summary_stats.max_oil",
                    value: maxOil,
                    unit: "°C",
                    systemImage: "oilcan.fill",
                    isHighlightedPeak: ConnectionSessionDrivingKPIExtractor.isOilPeakExceeded(maxOil, unit: "°C"),
                    locale: locale
                )
            )
        }
        if let maxCoolant = kpi.maxCoolantTemperatureCelsius, maxCoolant.isFinite {
            result.append(
                makeDecimalItem(
                    id: "max-coolant",
                    titleKey: "analysis.summary_stats.max_coolant",
                    value: maxCoolant,
                    unit: "°C",
                    systemImage: "thermometer.medium",
                    isHighlightedPeak: ConnectionSessionDrivingKPIExtractor.isCoolantPeakExceeded(maxCoolant, unit: "°C"),
                    locale: locale
                )
            )
        }
        return result
    }

    /// 小数対応指標（車速・油温・水温）の1項目を組み立てます。
    ///
    /// 責務: 小数0〜1桁整形とメタ情報をまとめて1件の `ConnectionSessionDrivingKPIItem` を生成します。
    private static func makeDecimalItem(
        id: String,
        titleKey: String,
        value: Double,
        unit: String,
        systemImage: String,
        isHighlightedPeak: Bool,
        locale: Locale
    ) -> ConnectionSessionDrivingKPIItem {
        ConnectionSessionDrivingKPIItem(
            id: id,
            titleKey: titleKey,
            formattedValue: ConnectionSessionDetailTextFormatter.formattedDrivingKPIDecimalMetric(value, locale: locale),
            unit: unit,
            systemImage: systemImage,
            isHighlightedPeak: isHighlightedPeak
        )
    }
}
