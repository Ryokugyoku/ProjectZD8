/// `CanonicalMetricCatalog` の期待単位契約で用いる標準単位定数群です。
///
/// Unicode記号（`°C`, `°`, `m/s²`, `°/s` 等）の表記揺れによる契約不一致を防ぎます。
nonisolated public enum CanonicalMetricUnit: Sendable {
    /// 摂氏温度（`°C`）です。
    public static let celsius = "°C"
    /// 回転数（`rpm`）です。
    public static let rpm = "rpm"
    /// 車速（`km/h`）です。
    public static let kilometersPerHour = "km/h"
    /// 百分率（`%`）です。
    public static let percent = "%"
    /// 電圧（`V`）です。
    public static let volts = "V"
    /// 比率・ギア比（`ratio`）です。
    public static let ratio = "ratio"
    /// 距離（`km`）です。
    public static let kilometers = "km"
    /// 角度（`°`）です。
    public static let degrees = "°"
    /// 状態フラグ（`state`）です。
    public static let state = "state"
    /// 質量流量（`g/s`）です。
    public static let gramsPerSecond = "g/s"
    /// 圧力（`kPa`）です。
    public static let kilopascals = "kPa"
    /// 燃料消費率（`L/h`）です。
    public static let litersPerHour = "L/h"
    /// トルク（`Nm`）です。
    public static let newtonMeters = "Nm"
    /// 回数・整数カウント（`count`）です。
    public static let count = "count"
    /// ギア段数（`gear`）です。
    public static let gear = "gear"
    /// 加速度（`m/s²`）です。
    public static let metersPerSecondSquared = "m/s²"
    /// 角速度（`°/s`）です。
    public static let degreesPerSecond = "°/s"
    /// 時間（`s`）です。
    public static let seconds = "s"
    /// 電流（`A`）です。
    public static let amperes = "A"
}
