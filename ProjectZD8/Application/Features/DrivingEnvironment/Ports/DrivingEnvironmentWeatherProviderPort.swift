import Foundation
import ZD8Domain

/// サンプリング地点列に対して気象データを取得し、環境サンプルを構築するポートです。
nonisolated protocol DrivingEnvironmentWeatherProviderPort: Sendable {
    /// 指定されたサンプリング地点列の気象データを取得します。
    ///
    /// 責務: 最大 10 地点までのサンプリング点に対応する気象観測値を取得し、風向投影を含む環境サンプル列を返します。
    /// 1 地点でも必須の取得に失敗した場合は成功した他地点だけで補完せずエラーを返します。
    /// - Parameter points: 気象を取得するサンプリング地点列（1〜10 点）。
    /// - Returns: 入力地点列に対応する環境サンプル列。
    /// - Throws: `DrivingEnvironmentError`（利用不可・取得失敗・不正入力等）または `CancellationError`。
    func fetchWeather(at points: [DrivingEnvironmentSamplePoint]) async throws -> [DrivingEnvironmentSample]
}
