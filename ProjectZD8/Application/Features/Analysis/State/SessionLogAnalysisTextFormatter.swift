import Foundation
import ZD8Domain

/// セッション解析画面の文字列整形とローカライズキーの選択を返します。
///
/// iOS と macOS の解析画面で共通に使う純粋な表示変換です。ローカライズキーは `String` で返し、View 側で `LocalizedStringKey` に包みます。
struct SessionLogAnalysisTextFormatter {
    /// 数値・書式の整形に使う Locale です。
    private let locale: Locale
    /// 文言解決に使うローカライズ済みバンドルです。
    private let bundle: Bundle

    /// 整形に使う Locale を固定して生成します。
    ///
    /// 責務: 書式付き文字列と数値の整形に使う Locale と、対応する言語バンドルを保持します。
    /// - Parameter locale: 整形に使う Locale。既定は現在の設定に追従する Locale。
    init(locale: Locale = .autoupdatingCurrent) {
        self.locale = locale
        self.bundle = Self.resolvedBundle(for: locale)
    }

    /// 指定された Locale に対応するローカライズ済みバンドルを解決します。
    ///
    /// 責務: カスタムバンドルまたはシステム設定追従時は基準バンドルを返し、`.main` かつ明示 Locale 指定時は一致する `.lproj` バンドルを返します。
    /// - Parameters:
    ///   - locale: 解決対象の Locale。
    ///   - baseBundle: 基準とするバンドル。既定は `.main`。
    /// - Returns: 文言解決に使用する `Bundle`。
    nonisolated static func resolvedBundle(for locale: Locale, baseBundle: Bundle = .main) -> Bundle {
        guard baseBundle == .main else {
            return baseBundle
        }
        if locale == .autoupdatingCurrent || locale == .current {
            return baseBundle
        }
        var preferences = [locale.identifier]
        if let languageCode = locale.language.languageCode?.identifier,
           !preferences.contains(languageCode) {
            preferences.append(languageCode)
        }
        guard let match = Bundle.preferredLocalizations(
            from: baseBundle.localizations,
            forPreferences: preferences
        ).first,
              let path = baseBundle.path(forResource: match, ofType: "lproj"),
              let lprojBundle = Bundle(path: path) else {
            return baseBundle
        }
        return lprojBundle
    }

    /// 部品・系統分類の見出しキーを返します。
    ///
    /// 責務: 1件の部品・系統分類をローカライズキーへ変換します。
    /// - Parameter component: 表示する部品・系統分類。
    /// - Returns: 対応する見出しキー。
    func componentTitleKey(_ component: SessionComponentInsight.Component) -> String {
        switch component {
        case .electrical: "analysis.components.electrical.title"
        case .thermal: "analysis.components.thermal.title"
        case .fuelAndIntake: "analysis.components.fuel_intake.title"
        case .exhaust: "analysis.components.exhaust.title"
        case .diagnostics: "analysis.components.diagnostics.title"
        }
    }

    /// 部品・系統分類の説明キーを返します。
    ///
    /// 責務: 1件の部品・系統分類を安全な観察目的のローカライズキーへ変換します。
    /// - Parameter component: 説明する部品・系統分類。
    /// - Returns: 対応する説明キー。
    func componentDescriptionKey(_ component: SessionComponentInsight.Component) -> String {
        switch component {
        case .electrical: "analysis.components.electrical.body"
        case .thermal: "analysis.components.thermal.body"
        case .fuelAndIntake: "analysis.components.fuel_intake.body"
        case .exhaust: "analysis.components.exhaust.body"
        case .diagnostics: "analysis.components.diagnostics.body"
        }
    }

    /// 部品・系統分類の SF Symbol 名を返します。
    ///
    /// 責務: 1件の部品・系統分類を識別用シンボルへ変換します。
    /// - Parameter component: 表示する部品・系統分類。
    /// - Returns: 対応する SF Symbol 名。
    func componentSymbol(_ component: SessionComponentInsight.Component) -> String {
        switch component {
        case .electrical: "bolt.12"
        case .thermal: "thermometer.medium"
        case .fuelAndIntake: "wind"
        case .exhaust: "aqi.medium"
        case .diagnostics: "wrench.and.screwdriver"
        }
    }

    /// PID 組を散布図で観察できる内容のローカライズキーを返します。
    ///
    /// 責務: 1件の既定 PID 相関候補へ対応する観察目的を選択します。
    /// - Parameter relationship: 解説対象の PID 相関候補。
    /// - Returns: PID 組固有の観察目的キー。既定の組でなければ共通の読み方のキー。
    func relationshipGuideKey(_ relationship: SessionPIDRelationship) -> String {
        if relationship.xSeries.id.service == 0x01,
           relationship.xSeries.id.pid == 0x0D,
           relationship.ySeries.canonicalMetricKey == CanonicalMetricKey.atFluidTemperature.rawValue {
            return "analysis.relationship.guide.speed_zd8_atf"
        }
        return switch (
            relationship.xSeries.id.service,
            relationship.xSeries.id.pid,
            relationship.ySeries.id.service,
            relationship.ySeries.id.pid
        ) {
        case (0x01, 0x0C, 0x01, 0x0D): "analysis.relationship.guide.rpm_speed"
        case (0x01, 0x0C, 0x01, 0x04): "analysis.relationship.guide.rpm_load"
        case (0x01, 0x0C, 0x01, 0x10): "analysis.relationship.guide.rpm_maf"
        case (0x01, 0x11, 0x01, 0x04): "analysis.relationship.guide.throttle_load"
        case (0x01, 0x06, 0x01, 0x07): "analysis.relationship.guide.trim_banks"
        case (0x01, 0x0D, 0x21, 0x17), (0x01, 0x0D, 0x22, 0x10D2): "analysis.relationship.guide.speed_zd8_atf"
        default: "analysis.relationship.guide.common"
        }
    }

    /// PID 系列の定義名または識別子を返します。
    ///
    /// 責務: 1件の PID 系列をローカライズ済み表示名へ変換します。
    /// - Parameter series: 表示名を求める PID 系列。
    /// - Returns: 定義名。定義名が無ければ Service/PID 識別子。
    func seriesName(_ series: SessionPIDSeries) -> String {
        series.nameKey.map { bundle.localizedString(forKey: $0, value: nil, table: nil) }
            ?? pidLabel(service: series.id.service, pid: series.id.pid, header: series.id.header)
    }

    /// 散布図の2軸名を短い組名へ変換します。
    ///
    /// 責務: 1件の PID 相関候補を横軸名と縦軸名の表示文字列へ変換します。
    /// - Parameter relationship: 表示する PID 相関候補。
    /// - Returns: 2件の PID 名を `×` で結んだ文字列。
    func relationshipName(_ relationship: SessionPIDRelationship) -> String {
        "\(seriesName(relationship.xSeries)) × \(seriesName(relationship.ySeries))"
    }

    /// PID 識別子を16進表現へ変換します。
    ///
    /// 責務: 1件の Service/PID/ヘッダーをローカライズ可能な表示識別子へ変換します。
    /// - Parameters:
    ///   - service: OBD Service 番号。
    ///   - pid: Service 内 PID 番号（`0...65535`）。
    ///   - header: 送信先 ECU ヘッダー（標準 PID 時は `nil`）。
    /// - Returns: Service と PID（または拡張 DID＋ECU ヘッダー）を16進表記した文字列。
    func pidLabel(service: UInt8, pid: UInt16, header: UInt16? = nil) -> String {
        if service == 0x22 || pid > 0xFF || header != nil {
            return OBDPIDRequest(service: service, pid: pid, header: header).formattedCode
        }
        let format = bundle.localizedString(forKey: "analysis.pid.identifier", value: nil, table: nil)
        return String(format: format, locale: locale, service, pid)
    }

    /// PID 系列の最新・最小・平均・最大を1行へ整形します。
    ///
    /// 責務: 1件の PID 系列統計を部品カード用の短い表示へ変換します。
    /// - Parameter series: 整形する PID 系列。
    /// - Returns: 統計値を単位付きで示す文字列。
    func statisticsText(_ series: SessionPIDSeries) -> String {
        String(
            format: bundle.localizedString(forKey: "analysis.components.statistics", value: nil, table: nil),
            locale: locale,
            series.latestValue,
            series.minimumValue,
            series.averageValue,
            series.maximumValue,
            series.unit
        )
    }

    /// 数値帯を下限と上限を持つ表示文字列へ変換します。
    ///
    /// 責務: 1件の数値帯をローカライズ済み範囲表記へ変換します。
    /// - Parameters:
    ///   - band: 表示する数値帯。
    ///   - key: 単位ごとの書式キー。
    /// - Returns: 下限以上かつ上限未満を表す文字列。
    func bandText(_ band: SessionDurationBand, key: String) -> String {
        String(
            format: bundle.localizedString(forKey: key, value: nil, table: nil),
            locale: locale,
            band.lowerBound,
            band.upperBound
        )
    }

    /// 秒数を時分秒の短い表示へ変換します。
    ///
    /// 責務: 1件の秒数を、1時間以上は時分、1分以上は分秒、それ未満は秒の省略単位形式へ変換します。
    /// - Parameter duration: 表示する秒数。
    /// - Returns: 最大2単位の省略単位形式。整形できなければ取得不可の文言。
    func durationText(_ duration: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        var calendar = Calendar.autoupdatingCurrent
        calendar.locale = locale
        formatter.calendar = calendar
        formatter.allowedUnits = duration >= 3_600 ? [.hour, .minute] : duration >= 60 ? [.minute, .second] : [.second]
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 2
        return formatter.string(from: duration)
            ?? bundle.localizedString(forKey: "analysis.value.unavailable", value: nil, table: nil)
    }

    /// 数値と単位を現在ロケールの短い表示へ変換します。
    ///
    /// 責務: 1件の有限数値と単位を小数0〜1桁の表示へ変換します。
    /// - Parameters:
    ///   - value: 表示する数値。
    ///   - unit: PID 定義の単位。
    /// - Returns: 数値と単位を空白で結合した文字列。
    func measurementText(_ value: Double, unit: String) -> String {
        "\(value.formatted(.number.precision(.fractionLength(0...1)).locale(locale))) \(unit)"
    }

    /// セッション開始から終了までの接続時間を表示文字列へ変換します。
    ///
    /// 責務: 1件のセッションの接続時間を、進行中の文言または負の値を0に切り詰めた時間表示へ変換します。
    /// - Parameter session: 接続時間を表示するセッション。
    /// - Returns: 終了時刻が無ければ進行中の文言、あれば時間表示。
    func sessionDurationText(_ session: ConnectionSession) -> String {
        guard let endedAt = session.endedAt else {
            return bundle.localizedString(forKey: "analysis.value.in_progress", value: nil, table: nil)
        }
        return durationText(max(endedAt.timeIntervalSince(session.startedAt), 0))
    }

    /// 車速観測から推定した走行時間を表示文字列へ変換します。
    ///
    /// 責務: 1件の走行サマリーの推定走行時間を、時間表示または取得不可の文言へ変換します。
    /// - Parameter summary: 推定走行時間を持つ走行サマリー。
    /// - Returns: 推定値があれば時間表示、無ければ取得不可の文言。
    func movingDurationText(_ summary: SessionPerformanceSummary) -> String {
        summary.estimatedMovingDuration.map(durationText)
            ?? bundle.localizedString(forKey: "analysis.value.unavailable", value: nil, table: nil)
    }

    /// 保存済み距離差または車速積算の参考距離を表示文字列へ変換します。
    ///
    /// 責務: 記録距離・推定距離・取得不可の3分岐から距離の表示を1つ選びます。
    /// - Parameters:
    ///   - session: 記録距離を持ち得るセッション。
    ///   - summary: 推定距離を持ち得る走行サマリー。
    /// - Returns: 記録距離があれば km 表示、無ければ推定距離の書式、どちらも無ければ取得不可の文言。
    func distanceText(session: ConnectionSession, summary: SessionPerformanceSummary) -> String {
        if let distance = session.recordedDistanceKilometers { return measurementText(distance, unit: "km") }
        guard let distance = summary.estimatedDistanceKilometers else {
            return bundle.localizedString(forKey: "analysis.value.unavailable", value: nil, table: nil)
        }
        let format = bundle.localizedString(forKey: "analysis.value.estimated_distance", value: nil, table: nil)
        return String(format: format, locale: locale, distance)
    }

    /// 距離値の取得元に対応する見出しキーを返します。
    ///
    /// 責務: 記録距離の有無から距離の見出しキーを選びます。
    /// - Parameter session: 記録距離を持ち得るセッション。
    /// - Returns: 記録距離があれば `analysis.overview.distance`、無ければ `analysis.overview.estimated_distance`。
    func distanceTitleKey(_ session: ConnectionSession) -> String {
        session.recordedDistanceKilometers == nil ? "analysis.overview.estimated_distance" : "analysis.overview.distance"
    }

    /// 記録距離または推定距離がある場合のみ距離の表示文字列を返します。
    ///
    /// 責務: 記録距離と推定距離の双方が欠損している場合は `nil` を返し、いずれかが存在する場合は表示文字列を返します。
    /// - Parameters:
    ///   - session: 記録距離を持ち得るセッション。
    ///   - summary: 推定距離を持ち得る走行サマリー。
    /// - Returns: 記録距離があれば km 表示、無ければ推定距離の書式、どちらも無ければ `nil`。
    func availableDistanceText(session: ConnectionSession, summary: SessionPerformanceSummary) -> String? {
        guard session.recordedDistanceKilometers != nil || summary.estimatedDistanceKilometers != nil else {
            return nil
        }
        return distanceText(session: session, summary: summary)
    }

    /// 途中失敗時の読み込み済み件数に関する補足文を返します。
    ///
    /// 責務: 全件数の有無に応じて進捗比率形式または読み込み済み件数のみの形式へ切り替えて整形します。
    /// - Parameters:
    ///   - loadedCount: 読み込み済みのサンプル件数。
    ///   - totalCount: 全サンプル件数。不明時は `nil`。
    /// - Returns: ロケール適用済みの補足説明文字列。
    func partialFailureDetailText(loadedCount: Int, totalCount: Int?) -> String {
        if let totalCount {
            let format = bundle.localizedString(forKey: "analysis.timeline.error.partial.progress", value: nil, table: nil)
            return String(format: format, locale: locale, loadedCount, totalCount)
        }
        let format = bundle.localizedString(forKey: "analysis.timeline.error.partial.loaded_only", value: nil, table: nil)
        return String(format: format, locale: locale, loadedCount)
    }

    /// iCloud 上の Raw ログ取得確認カードに表示する説明文を返します。
    ///
    /// 責務: 予定バイト数をファイル容量表現へ整形し、現在ロケールの確認案内文へ埋め込みます。
    /// - Parameter byteCount: 取得予定の Raw ログのバイト数。負の値は 0 として扱います。
    /// - Returns: ロケール適用済みの取得確認説明文字列。
    func awaitingDownloadBodyText(byteCount: Int64) -> String {
        let formattedBytes = max(0, byteCount).formatted(.byteCount(style: .file).locale(locale))
        let format = bundle.localizedString(forKey: "analysis.awaiting_download.body", value: nil, table: nil)
        return String(format: format, locale: locale, formattedBytes)
    }
}
