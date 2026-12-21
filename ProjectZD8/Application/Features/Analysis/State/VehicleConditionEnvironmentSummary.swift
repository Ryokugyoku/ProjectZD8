import Foundation
import ZD8Domain

/// 車両コンディション総括画面の環境条件フィルタと 1〜2 行環境サマリーを構築する純粋表示モデルです。
nonisolated struct VehicleConditionEnvironmentSummary: Equatable, Sendable {
    /// 現在選択されている走行環境条件フィルタです。
    let selectedFilter: EnvironmentConditionFilter
    /// セグメントピッカーへ表示するフィルタ選択肢一覧です。
    let filterOptions: [EnvironmentConditionFilter]
    /// 1 行目に表示するフィルタ・件数サマリーメッセージです。
    let headline: VehicleConditionLocalizedMessage
    /// 2 行目に表示する気象数値サマリーメッセージです（取得不可時は `nil`）。
    let detail: VehicleConditionLocalizedMessage?
    /// 環境スナップショットが利用可能だった有効セッション数です。
    let availableSnapshotSessionCount: Int
    /// 「ドライ・穏やか」に該当する有効セッション数です。
    let dryAndCalmSessionCount: Int
    /// 「雨天・強風含む」に該当する有効セッション数です。
    let rainOrStrongWindSessionCount: Int
    /// 有効外気温の平均値（°C）です。
    let averageTemperatureCelsius: Double?
    /// 観測された最大風速（m/s）です。
    let maxWindSpeedMetersPerSecond: Double?
    /// 降雨が観測されたセッション数です。
    let rainySessionCount: Int

    /// 環境集計メタと選択フィルタから 1〜2 行環境サマリーを構築します。
    ///
    /// 責務: 雨風グラフを持たず、選択フィルタの該当件数と気象数値要約だけを 1〜2 行メッセージへ整形します。
    /// - Parameters:
    ///   - aggregate: ドメイン層で算出された環境集計メタ。
    ///   - selectedFilter: 現在適用中の環境フィルタ。
    /// - Returns: 画面描画用の純粋環境サマリー。
    static func build(
        from aggregate: VehiclePerformanceProfile.EnvironmentAggregate,
        selectedFilter: EnvironmentConditionFilter
    ) -> VehicleConditionEnvironmentSummary {
        let headline = buildHeadline(aggregate: aggregate, filter: selectedFilter)
        let detail = buildDetail(aggregate: aggregate)
        return VehicleConditionEnvironmentSummary(
            selectedFilter: selectedFilter,
            filterOptions: EnvironmentConditionFilter.allCases,
            headline: headline,
            detail: detail,
            availableSnapshotSessionCount: aggregate.availableSnapshotSessionCount,
            dryAndCalmSessionCount: aggregate.dryAndCalmSessionCount,
            rainOrStrongWindSessionCount: aggregate.rainOrStrongWindSessionCount,
            averageTemperatureCelsius: aggregate.averageTemperatureCelsius,
            maxWindSpeedMetersPerSecond: aggregate.maxWindSpeedMetersPerSecond,
            rainySessionCount: aggregate.rainySessionCount
        )
    }

    /// 1 行目のフィルタ要約メッセージを生成します。
    ///
    /// 責務: 環境データの有無と選択フィルタに応じた適切なローカライズキー・引数組を返します。
    private static func buildHeadline(
        aggregate: VehiclePerformanceProfile.EnvironmentAggregate,
        filter: EnvironmentConditionFilter
    ) -> VehicleConditionLocalizedMessage {
        let available = aggregate.availableSnapshotSessionCount
        guard available > 0 else {
            return VehicleConditionLocalizedMessage(key: "analysis.condition.environment.summary.unavailable")
        }
        switch filter {
        case .all:
            return VehicleConditionLocalizedMessage(
                key: "analysis.condition.environment.summary.all",
                arguments: [
                    .int(aggregate.dryAndCalmSessionCount),
                    .int(aggregate.rainOrStrongWindSessionCount)
                ]
            )
        case .dryAndCalm:
            if aggregate.dryAndCalmSessionCount > 0 {
                return VehicleConditionLocalizedMessage(
                    key: "analysis.condition.environment.summary.dry_active",
                    arguments: [.int(aggregate.dryAndCalmSessionCount), .int(available)]
                )
            }
            return VehicleConditionLocalizedMessage(
                key: "analysis.condition.environment.summary.dry_empty",
                arguments: [.int(available)]
            )
        case .rainOrStrongWind:
            if aggregate.rainOrStrongWindSessionCount > 0 {
                return VehicleConditionLocalizedMessage(
                    key: "analysis.condition.environment.summary.rain_wind_active",
                    arguments: [.int(aggregate.rainOrStrongWindSessionCount), .int(available)]
                )
            }
            return VehicleConditionLocalizedMessage(
                key: "analysis.condition.environment.summary.rain_wind_empty",
                arguments: [.int(available)]
            )
        }
    }

    /// 2 行目の気象数値サマリーメッセージを生成します。
    ///
    /// 責務: 気温・風速・降雨の可用性に応じたフォーマットキーと数値を返します。
    private static func buildDetail(
        aggregate: VehiclePerformanceProfile.EnvironmentAggregate
    ) -> VehicleConditionLocalizedMessage? {
        guard aggregate.availableSnapshotSessionCount > 0 else {
            return nil
        }
        let temp = aggregate.averageTemperatureCelsius.flatMap { $0.isFinite ? $0 : nil }
        let wind = aggregate.maxWindSpeedMetersPerSecond.flatMap { $0.isFinite ? $0 : nil }
        let rainyCount = aggregate.rainySessionCount

        switch (temp, wind) {
        case let (tempValue?, windValue?):
            return VehicleConditionLocalizedMessage(
                key: "analysis.condition.environment.summary.detail.full",
                arguments: [
                    .double(tempValue, fractionDigits: 1),
                    .double(windValue, fractionDigits: 1),
                    .int(rainyCount)
                ]
            )
        case let (tempValue?, nil):
            return VehicleConditionLocalizedMessage(
                key: "analysis.condition.environment.summary.detail.temperature_only",
                arguments: [.double(tempValue, fractionDigits: 1), .int(rainyCount)]
            )
        case let (nil, windValue?):
            return VehicleConditionLocalizedMessage(
                key: "analysis.condition.environment.summary.detail.wind_only",
                arguments: [.double(windValue, fractionDigits: 1), .int(rainyCount)]
            )
        case (nil, nil):
            guard rainyCount > 0 else { return nil }
            return VehicleConditionLocalizedMessage(
                key: "analysis.condition.environment.summary.detail.rain_only",
                arguments: [.int(rainyCount)]
            )
        }
    }
}
