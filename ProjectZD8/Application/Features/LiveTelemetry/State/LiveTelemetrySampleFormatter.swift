import Foundation
import ZD8Domain

/// PIDの現在値を、指定したロケールの数値文字列へ整形します。
///
/// iOSとmacOSで共通の整形規則です。View は `@Environment(\.locale)` を渡し、`Text(verbatim:)` で表示します。
nonisolated struct LiveTelemetrySampleFormatter: Equatable, Sendable {
    /// 状態を持たない整形器を生成します。
    ///
    /// 責務: 整形規則だけを持つ値を用意します。
    init() {}

    /// 主要値カードの数値を整形します。
    ///
    /// 責務: 1件のPID値を小数0〜1桁の数値文字列へ変換します。
    /// - Parameters:
    ///   - sample: 整形するPIDサンプル。
    ///   - locale: 小数点と桁区切りを決めるロケール。
    /// - Returns: 単位を含まない数値文字列。
    func primaryValueText(_ sample: OBDPIDSample, locale: Locale) -> String {
        sample.value.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
    }

    /// 詳細カードの数値を整形します。
    ///
    /// 責務: 1件のPID値を小数0〜2桁の数値文字列へ変換します。
    /// - Parameters:
    ///   - sample: 整形するPIDサンプル。
    ///   - locale: 小数点と桁区切りを決めるロケール。
    /// - Returns: 単位を含まない数値文字列。
    func detailValueText(_ sample: OBDPIDSample, locale: Locale) -> String {
        sample.value.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
    }

    /// 詳細カードの数値と単位を1行へ整形します。
    ///
    /// 責務: 1件のPID値を小数0〜2桁の数値と単位の文字列へ変換します。
    /// - Parameters:
    ///   - sample: 整形するPIDサンプル。
    ///   - locale: 小数点と桁区切りを決めるロケール。
    /// - Returns: `"<数値> <単位>"`。単位が空なら数値だけ。
    func detailValueWithUnitText(_ sample: OBDPIDSample, locale: Locale) -> String {
        let value = detailValueText(sample, locale: locale)
        return sample.unit.isEmpty ? value : "\(value) \(sample.unit)"
    }

    /// 任意バイト列を大文字16進HEX文字列（例: `"0A 1F"`）へ整形します。
    ///
    /// 責務: 未校正PID確認用の生応答バイト列を空白区切りの等幅表示向けHEX列へ変換します。
    /// - Parameter bytes: 整形対象のバイト列。
    /// - Returns: `"0A 1F"` 形式のHEX文字列。空配列時は `nil`。
    func rawPayloadHexText(_ bytes: [UInt8]) -> String? {
        guard !bytes.isEmpty else { return nil }
        return bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    /// PIDサンプルが保持する生応答バイト列を16進HEX文字列へ整形します。
    ///
    /// 責務: `.experimental` サンプルに保持された `rawPayload` を空白区切りHEX文字列として返します。
    /// - Parameter sample: 整形対象のPIDサンプル。
    /// - Returns: `"0A 1F"` 形式のHEX文字列。未保持または空配列時は `nil`。
    func rawPayloadHexText(_ sample: OBDPIDSample) -> String? {
        guard let rawPayload = sample.rawPayload else { return nil }
        return rawPayloadHexText(rawPayload)
    }

    /// 実験的PIDの暫定生値と16進HEXバイト列を1行文字列へ整形します。
    ///
    /// 責務: 暫定単位付き数値と `rawPayload` のHEX表記を併記して確認用表示文字列を返します。
    /// - Parameters:
    ///   - sample: 整形するPIDサンプル。
    ///   - locale: 小数点と桁区切りを決めるロケール。
    /// - Returns: HEX保持時は `"<値> <単位> (<HEX>)"`、未保持時は `detailValueWithUnitText`。
    func experimentalDetailText(_ sample: OBDPIDSample, locale: Locale) -> String {
        let valueText = detailValueWithUnitText(sample, locale: locale)
        guard let hex = rawPayloadHexText(sample) else { return valueText }
        return "\(valueText) (\(hex))"
    }
}
