import Foundation
import ZD8Domain

/// 整備記録のエンジンオイル粘度・規格とユーザー手動設定から `OilThermalThresholdProfile` を解決する純粋型です。
nonisolated enum OilThermalPresetResolver {
    /// 解決ソース種別です。
    nonisolated enum ResolutionSource: Equatable, Sendable {
        /// ユーザー手動設定（`VehicleAnalysisPreferences.oilThermalProfile`）を優先適用しました。
        case userOverride
        /// 最新のエンジンオイル整備記録（粘度・規格）から自動解決しました。
        case maintenanceRecord
        /// 手動設定および整備記録が不在のため標準既定値を適用しました。
        case defaultStandard
    }

    /// プリセット解決結果です。
    nonisolated struct Resolution: Equatable, Sendable {
        /// 最終的に解析へ適用するしきい値プロファイルです。
        let profile: OilThermalThresholdProfile
        /// 適用元のソース種別です。
        let source: ResolutionSource
        /// 参照した整備記録の粘度文字列です（存在時）。
        let matchedViscosity: String?
        /// 参照した整備記録の規格文字列です（存在時）。
        let matchedStandard: String?
    }

    private static let heavyDutyKeywords: [String] = [
        "racing",
        "track",
        "circuit",
        "competition",
        "motorsport",
        "heavy",
        "ester",
        "エステル",
        "レーシング",
        "サーキット",
        "競技",
        "耐久"
    ]

    /// 手動設定とオイル整備メタデータから適用すべき `OilThermalThresholdProfile` を決定します。
    ///
    /// 責務: 手動設定が存在する場合は最優先し、未設定時は最新オイル整備記録の粘度・規格からプリセットを自動判定します。
    /// - Parameters:
    ///   - manualProfile: 車両設定に保存されたユーザー手動しきい値。
    ///   - maintenanceMetadata: 最新の `engine.lubrication.engine_oil` 整備記録メタデータ。
    /// - Returns: 解決された温度しきい値プロファイルと適用根拠。
    static func resolve(
        manualProfile: OilThermalThresholdProfile?,
        maintenanceMetadata: AnalysisOilMaintenanceMetadata?
    ) -> Resolution {
        if let manualProfile {
            return Resolution(
                profile: manualProfile,
                source: .userOverride,
                matchedViscosity: maintenanceMetadata?.viscosityCode,
                matchedStandard: maintenanceMetadata?.oilStandard
            )
        }
        guard let metadata = maintenanceMetadata,
              let presetKind = inferPresetKind(from: metadata) else {
            return Resolution(
                profile: .standard,
                source: .defaultStandard,
                matchedViscosity: nil,
                matchedStandard: nil
            )
        }
        return Resolution(
            profile: .preset(for: presetKind),
            source: .maintenanceRecord,
            matchedViscosity: metadata.viscosityCode,
            matchedStandard: metadata.oilStandard
        )
    }

    /// オイル整備メタデータ（粘度・規格・製品名・仕様）からプリセット種別を推定します。
    ///
    /// 責務: SAE 粘度（`0W-16` / `0W-20` / `5W-30` / `5W-40` / `10W-50` 等）と高負荷系規格キーワードから適正帯域を判定します。
    static func inferPresetKind(from metadata: AnalysisOilMaintenanceMetadata) -> OilThermalPresetKind? {
        let hotGrade = parseHotViscosityGrade(from: metadata.viscosityCode)
            ?? parseHotViscosityGrade(from: metadata.specification)
        let combinedText = [
            metadata.oilStandard,
            metadata.productName,
            metadata.specification
        ]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .joined(separator: " ")
        let isHeavyDutySpec = heavyDutyKeywords.contains { combinedText.contains($0) }

        if let hotGrade {
            if hotGrade >= 50 || (hotGrade >= 40 && isHeavyDutySpec) {
                return .heavyDuty
            }
            if hotGrade >= 40 {
                return .highViscosity
            }
            if hotGrade <= 16 {
                return .lowViscosity
            }
            return .standard
        }
        if isHeavyDutySpec {
            return .heavyDuty
        }
        return nil
    }

    private static let viscosityRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?<![0-9])[0-9]{1,2}\s*W\s*-?\s*([0-9]{1,2})(?![0-9])"#,
        options: [.caseInsensitive]
    )

    /// 粘度文字列（例: `"0w20"`, `"5W-40"`, `"Low Ash 5W-40"`）から高温側 SAE 番手整数を抽出します。
    ///
    /// 責務: `\d+W-\d+` 相当の厳密なパターンで高温側番手を取り出し、単語中の `W` への誤マッチを防ぎます。
    static func parseHotViscosityGrade(from raw: String?) -> Int? {
        guard let raw, let regex = viscosityRegex else { return nil }
        let range = NSRange(raw.startIndex..., in: raw)
        guard let match = regex.firstMatch(in: raw, range: range),
              match.numberOfRanges > 1,
              let hotRange = Range(match.range(at: 1), in: raw) else {
            return nil
        }
        return Int(raw[hotRange])
    }
}
