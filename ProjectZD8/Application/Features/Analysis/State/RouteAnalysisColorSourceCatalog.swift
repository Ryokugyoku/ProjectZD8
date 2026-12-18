/// そのセッションで選べる色分けの元(指標と重ね合わせ)の一覧を作ります。
///
/// - 指標は `RouteAnalysisColorMetric.allCases` の順に必ずすべて並べ、PID の値の列が1件以上ある時だけ選べます。
///   選べない指標は理由のキーを持ちます。GPS の速さなど別の値での代用はしません。
/// - 重ね合わせは、渡された順に指標の後ろへ並べ、常に選べます。
nonisolated struct RouteAnalysisColorSourceCatalog: Sendable {
    /// 値の列が無い指標の、選べない理由のキーです。
    private static let metricUnavailableKey = "analysis.route.metric.unavailable"
    /// 環境レイヤーの選択肢タイトルのキーです。
    private static let environmentTitleKey = "analysis.route.color_source.environment"
    /// 環境データが利用できない時の理由のキーです。
    private static let environmentUnavailableKey = "analysis.route.environment.unavailable"

    /// 色分けの元の選択肢を並べます。
    ///
    /// 責務: 指標ごとに値の列の有無で選べるかを決め、その後ろに重ね合わせと（必要時は）環境レイヤーを並べます。
    /// - Parameters:
    ///   - valueSeries: 指標ごとの値の列(無い指標は選べない)。
    ///   - overlays: 重ね合わせ(5c の判定結果など)。
    ///   - environmentResult: 走行環境データの取得結果（未取得・未注入時は `nil`）。
    ///   - includesEnvironmentOption: 環境選択肢を一覧へ含めるか（既存呼び出し互換のため既定 `false`）。
    /// - Returns: 指標(4つ)の後に重ね合わせ・環境選択肢が続く選択肢。
    func options(
        valueSeries: [RouteAnalysisColorMetric: RouteAnalysisValueSeries],
        overlays: [RouteAnalysisOverlay],
        environmentResult: SessionEnvironmentWeatherResult? = nil,
        includesEnvironmentOption: Bool = false
    ) -> [RouteAnalysisColorSourceOption] {
        let metricOptions = RouteAnalysisColorMetric.allCases.map { metric in
            let isEnabled = !(valueSeries[metric]?.isEmpty ?? true)
            return RouteAnalysisColorSourceOption(
                source: .metric(metric),
                titleKey: metric.titleKey,
                isEnabled: isEnabled,
                disabledReasonKey: isEnabled ? nil : Self.metricUnavailableKey
            )
        }
        let overlayOptions = overlays.map { overlay in
            RouteAnalysisColorSourceOption(source: .overlay(id: overlay.id), titleKey: overlay.titleKey, isEnabled: true, disabledReasonKey: nil)
        }
        guard includesEnvironmentOption || environmentResult != nil else {
            return metricOptions + overlayOptions
        }
        return metricOptions + overlayOptions + [environmentOption(for: environmentResult)]
    }

    /// 走行環境（雨・風）の選択肢を生成します。
    ///
    /// 責務: 環境スナップショットが `.available` の場合のみ選択可能にし、それ以外は無効理由キーを付与します。
    /// - Parameter environmentResult: 走行環境データの取得結果。
    /// - Returns: 環境色分けの選択肢。
    private func environmentOption(for environmentResult: SessionEnvironmentWeatherResult?) -> RouteAnalysisColorSourceOption {
        let isAvailable: Bool
        if case .available = environmentResult {
            isAvailable = true
        } else {
            isAvailable = false
        }
        return RouteAnalysisColorSourceOption(
            source: .environment,
            titleKey: Self.environmentTitleKey,
            isEnabled: isAvailable,
            disabledReasonKey: isAvailable ? nil : Self.environmentUnavailableKey
        )
    }

    /// 既定で選ぶ色分けの元を返します。
    ///
    /// 責務: 選べる最初の指標を選びます。重ね合わせは既定にしません。
    /// - Parameter options: 色分けの元の選択肢。
    /// - Returns: 選べる最初の指標。選べる指標が無ければ `nil`。
    func defaultSource(in options: [RouteAnalysisColorSourceOption]) -> RouteAnalysisColorSource? {
        options.first { option in
            guard option.isEnabled, case .metric = option.source else { return false }
            return true
        }?.source
    }
}
