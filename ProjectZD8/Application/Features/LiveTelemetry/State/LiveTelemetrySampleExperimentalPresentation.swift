import Foundation
import ZD8Domain

/// 1件の PID サンプルにおける実験的（`.experimental`）表示および値整形の共通プレゼンテーション仕様です。
///
/// iOS と macOS のサンプルカード・行で共通に使用し、View に判定分岐や文字列結合を持たせないための純粋型です。
nonisolated struct LiveTelemetrySampleExperimentalPresentation: Equatable, Sendable {
    /// 実験的バッジを表示するかどうかです（`showsExperimentalPIDs && sample.verificationStatus == .experimental`）。
    let showsExperimentalBadge: Bool
    /// 実験的バッジに使うローカライズキーです。
    let badgeTitleKey: String
    /// 小数0〜1桁で整形した代表値向け数値文字列です（単位を含みません）。
    let primaryValueText: String
    /// 小数0〜2桁で整形した詳細カード向け数値文字列です（単位を含みません）。
    let detailValueText: String
    /// 表示用の単位文字列です。実験的 PID かつ単位未設定時は `"raw"` を補います。
    let unitText: String
    /// 16進 HEX バイト列の表示ラベル用ローカライズキーです。
    let hexLabelKey: String
    /// `LiveTelemetrySampleFormatter.rawPayloadHexText(_:)` で整形した生バイト列 HEX 文字列です。非表示時または未保持時は `nil` です。
    let rawPayloadHexText: String?
    /// VoiceOver / アクセシビリティ読み上げ用の値文字列です。
    let accessibilityValueText: String

    /// サンプルと表示設定・ロケールから表示仕様を生成します。
    ///
    /// 責務: `showsExperimentalPIDs` と `sample.verificationStatus` に基づき、実験的バッジ・暫定生値・HEX 表示の有無を一貫して決定します。
    /// - Parameters:
    ///   - sample: 表示対象の PID サンプル。
    ///   - showsExperimentalPIDs: 実験的 PID の表示設定（既定は `false`）。
    ///   - locale: 数値整形に用いるロケール。
    init(sample: OBDPIDSample, showsExperimentalPIDs: Bool = false, locale: Locale) {
        let formatter = LiveTelemetrySampleFormatter()
        let isExperimentalVisible = showsExperimentalPIDs && sample.verificationStatus == .experimental
        let resolvedUnit = isExperimentalVisible && sample.unit.isEmpty ? "raw" : sample.unit
        let formattedDetail = formatter.detailValueText(sample, locale: locale)
        let hexText = isExperimentalVisible ? sample.rawPayload.flatMap { formatter.rawPayloadHexText($0) } : nil

        showsExperimentalBadge = isExperimentalVisible
        badgeTitleKey = "telemetry.badge.experimental"
        primaryValueText = formatter.primaryValueText(sample, locale: locale)
        detailValueText = formattedDetail
        unitText = resolvedUnit
        hexLabelKey = "telemetry.experimental.hex_label"
        rawPayloadHexText = hexText
        accessibilityValueText = Self.makeAccessibilityValueText(
            formattedValue: formattedDetail,
            unitText: resolvedUnit,
            hexText: hexText
        )
    }

    /// 数値・単位・HEX 列からアクセシビリティ読み上げ文字列を組み立てます。
    ///
    /// 責務: 単位と HEX バイト列の有無に応じて簡潔な読み上げ用値文字列を返します。
    /// - Parameters:
    ///   - formattedValue: ロケール整形済みの数値文字列。
    ///   - unitText: 表示用の単位文字列。
    ///   - hexText: 整形済みの16進 HEX バイト列。
    /// - Returns: 読み上げ用の値文字列。
    private static func makeAccessibilityValueText(
        formattedValue: String,
        unitText: String,
        hexText: String?
    ) -> String {
        let valueWithUnit = unitText.isEmpty ? formattedValue : "\(formattedValue) \(unitText)"
        guard let hexText else { return valueWithUnit }
        return "\(valueWithUnit) (\(hexText))"
    }
}
