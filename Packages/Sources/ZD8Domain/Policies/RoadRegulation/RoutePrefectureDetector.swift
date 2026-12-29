import Foundation

/// 走行位置の軌跡から、通過した都道府県コード(JIS X 0401 `"01"`…`"47"`)をオフラインで推定するポリシーです。
///
/// 47都道府県の本土と主要離島を分割した外接矩形テーブルを用い、離れた離島によって本土や他県が誤検出されないように判定します。
/// 連続する有効座標の間隔がしきい値を超える場合は、県境跨ぎの取りこぼしを防ぐため線分上を補間して判定します。
nonisolated public struct RoutePrefectureDetector: Sendable {
    /// 都道府県コードと、その陸域・離島を表す外接矩形群の組です。
    private struct PrefectureRegion: Sendable {
        let code: JapanesePrefectureCode
        let boxes: [GeoBoundingBox]
    }

    /// 座標の水平精度しきい値です。
    private let thresholds: RoadRegulationMatchingThresholds
    /// 隣接2点間を補間する間隔の上限(m)です。
    private let maximumInterpolationSpacingMeters: Double
    /// 1区間あたりの最大分割数です。
    private let maximumInterpolationSegmentsPerSpan: Int
    /// 2点間距離の計算器です。
    private let distanceCalculator = GeoDistanceCalculator()

    /// 検出ポリシーを生成します。
    ///
    /// 責務: 有効座標の判定しきい値と線分補間の刻みを保持します。
    /// - Parameters:
    ///   - thresholds: 水平精度上限などのしきい値。
    ///   - maximumInterpolationSpacingMeters: 2点間がこの距離を超える場合に補間を行う間隔(m)。
    ///   - maximumInterpolationSegmentsPerSpan: 1区間あたりの最大分割数。
    public init(
        thresholds: RoadRegulationMatchingThresholds = .standard,
        maximumInterpolationSpacingMeters: Double = 2_000.0,
        maximumInterpolationSegmentsPerSpan: Int = 200
    ) {
        self.thresholds = thresholds
        let sanitizedSpacing = maximumInterpolationSpacingMeters.isFinite
            ? Swift.max(1.0, maximumInterpolationSpacingMeters)
            : 2_000.0
        self.maximumInterpolationSpacingMeters = sanitizedSpacing
        self.maximumInterpolationSegmentsPerSpan = Swift.max(1, maximumInterpolationSegmentsPerSpan)
    }

    /// 位置サンプル列から通過した都道府県コードを推定します。
    ///
    /// 責務: 水平精度が許容範囲内で座標が有効なサンプルのみを抽出し、通過都道府県を判定します。
    /// - Parameter samples: 接続セッションの位置サンプル列。
    /// - Returns: 検出された都道府県コードの集合。有効座標がない場合は空集合。
    public func detect(samples: [ConnectionSessionLocationSample]) -> Set<JapanesePrefectureCode> {
        let coordinates = samples.compactMap(usableCoordinate(from:))
        return detect(coordinates: coordinates)
    }

    /// 座標列から通過した都道府県コードを推定します。
    ///
    /// 責務: 軌跡全体の外接矩形で候補県を絞り込み、各点および長距離区間の補間点が含まれる都道府県を返します。
    /// - Parameter coordinates: 緯度・経度の座標列。
    /// - Returns: 検出された都道府県コードの集合。空列または日本国内領域外の場合は空集合。
    public func detect(coordinates: [GeoCoordinate]) -> Set<JapanesePrefectureCode> {
        guard let trackBounds = GeoBoundingBox(enclosing: coordinates) else { return [] }
        let candidates = candidateRegions(intersecting: trackBounds)
        guard !candidates.isEmpty else { return [] }

        var matched: Set<JapanesePrefectureCode> = []
        evaluatePoint(coordinates[0], candidates: candidates, matched: &matched)

        for (start, end) in zip(coordinates, coordinates.dropFirst()) {
            if matched.count == candidates.count { break }
            evaluateSpan(from: start, to: end, candidates: candidates, matched: &matched)
            evaluatePoint(end, candidates: candidates, matched: &matched)
        }
        return matched
    }

    /// サンプル1点から利用可能な座標を取り出します。
    ///
    /// 責務: 水平精度と緯度・経度の妥当性を検証し、使える点だけを座標へ変換します。
    private func usableCoordinate(from sample: ConnectionSessionLocationSample) -> GeoCoordinate? {
        let fix = sample.fix
        guard fix.horizontalAccuracyMeters <= thresholds.maximumUsableHorizontalAccuracyMeters else {
            return nil
        }
        return GeoCoordinate(latitude: fix.latitude, longitude: fix.longitude)
    }

    /// 軌跡の外接矩形と交差する候補都道府県を抽出します。
    ///
    /// 責務: 47都道府県テーブルから事前粗枝刈りを行います。
    private func candidateRegions(intersecting bounds: GeoBoundingBox) -> [PrefectureRegion] {
        Self.allRegions.filter { region in
            region.boxes.contains { Self.intersects($0, bounds) }
        }
    }

    /// 1座標に対して未検出の候補県を判定します。
    ///
    /// 責務: まだ検出されていない候補県の分割矩形のいずれかに座標が含まれるかを調べます。
    private func evaluatePoint(
        _ coordinate: GeoCoordinate,
        candidates: [PrefectureRegion],
        matched: inout Set<JapanesePrefectureCode>
    ) {
        for candidate in candidates where !matched.contains(candidate.code) {
            if candidate.boxes.contains(where: { $0.contains(coordinate) }) {
                matched.insert(candidate.code)
            }
        }
    }

    /// 連続する2点間が離れている場合に中間点を補間して判定します。
    ///
    /// 責務: 県境跨ぎの取りこぼしを防ぐため、距離に応じて線形補間した点を評価します。
    private func evaluateSpan(
        from start: GeoCoordinate,
        to end: GeoCoordinate,
        candidates: [PrefectureRegion],
        matched: inout Set<JapanesePrefectureCode>
    ) {
        let distance = distanceCalculator.distanceMeters(start, end)
        guard distance > maximumInterpolationSpacingMeters else { return }
        let rawSegments = Int((distance / maximumInterpolationSpacingMeters).rounded(.up))
        let segments = Swift.min(maximumInterpolationSegmentsPerSpan, Swift.max(2, rawSegments))
        let latSpan = end.latitude - start.latitude
        let lonSpan = end.longitude - start.longitude

        for step in 1..<segments {
            if matched.count == candidates.count { break }
            let fraction = Double(step) / Double(segments)
            guard let mid = GeoCoordinate(
                latitude: start.latitude + latSpan * fraction,
                longitude: start.longitude + lonSpan * fraction
            ) else { continue }
            evaluatePoint(mid, candidates: candidates, matched: &matched)
        }
    }

    /// 2つの外接矩形が境界を含めて重なるかを返します。
    ///
    /// 責務: 緯度・経度両軸の区間重なりを判定します。
    private static func intersects(_ lhs: GeoBoundingBox, _ rhs: GeoBoundingBox) -> Bool {
        lhs.minLatitude <= rhs.maxLatitude
            && lhs.maxLatitude >= rhs.minLatitude
            && lhs.minLongitude <= rhs.maxLongitude
            && lhs.maxLongitude >= rhs.minLongitude
    }

    /// 都道府県定義エントリを生成します。
    ///
    /// 責務: 静的テーブルのコードと矩形群を `PrefectureRegion` へ変換します。
    private static func region(_ rawCode: Int, _ boxes: [GeoBoundingBox?]) -> PrefectureRegion? {
        guard let code = JapanesePrefectureCode(rawCode) else { return nil }
        return PrefectureRegion(code: code, boxes: boxes.compactMap { $0 })
    }

    /// 4辺から外接矩形を生成します。
    ///
    /// 責務: 静的テーブル定義の可読性を保つため矩形生成を簡潔にします。
    private static func box(
        _ minLat: Double,
        _ maxLat: Double,
        _ minLon: Double,
        _ maxLon: Double
    ) -> GeoBoundingBox? {
        GeoBoundingBox(
            minLatitude: minLat,
            maxLatitude: maxLat,
            minLongitude: minLon,
            maxLongitude: maxLon
        )
    }

    /// 47都道府県の分割陸域・離島外接矩形テーブルです。
    private static let allRegions: [PrefectureRegion] = [
        // 01 北海道（道南松前・道南函館・道央・道北・道東・奥尻・利尻礼文）
        region(1, [
            box(41.39, 41.80, 139.75, 140.50), box(41.68, 42.65, 140.35, 141.20),
            box(41.90, 44.10, 140.20, 143.60), box(43.70, 45.56, 141.25, 143.50),
            box(42.75, 44.50, 142.80, 145.82), box(42.04, 42.26, 139.40, 139.56),
            box(45.08, 45.52, 140.95, 141.35)
        ]),
        // 02 青森県
        region(2, [box(40.22, 41.56, 140.65, 141.69), box(40.40, 41.27, 139.85, 140.95)]),
        // 03 岩手県
        region(3, [box(38.74, 40.46, 140.65, 142.08)]),
        // 04 宮城県
        region(4, [
            box(38.30, 39.01, 140.55, 141.68), box(38.00, 38.45, 140.52, 141.55),
            box(37.77, 38.18, 140.27, 141.00)
        ]),
        // 05 秋田県
        region(5, [box(38.87, 40.52, 139.69, 141.00)]),
        // 06 山形県
        region(6, [box(38.25, 39.22, 139.52, 140.65), box(37.73, 38.35, 139.55, 140.40)]),
        // 07 福島県
        region(7, [box(36.79, 37.82, 139.16, 140.30), box(36.85, 37.98, 140.10, 141.05)]),
        // 08 茨城県
        region(8, [
            box(36.25, 36.95, 140.10, 140.85), box(35.88, 36.35, 139.68, 140.70),
            box(35.73, 36.15, 140.50, 140.86)
        ]),
        // 09 栃木県
        region(9, [box(36.19, 37.16, 139.32, 140.30)]),
        // 10 群馬県
        region(10, [box(36.06, 37.06, 138.39, 139.67)]),
        // 11 埼玉県
        region(11, [box(35.75, 36.28, 138.70, 139.55), box(35.78, 36.28, 139.35, 139.90)]),
        // 12 千葉県
        region(12, [
            box(35.90, 36.11, 139.82, 139.95), box(35.50, 35.95, 139.86, 140.88),
            box(34.89, 35.60, 139.73, 140.66)
        ]),
        // 13 東京都（西多摩・南/北多摩・南町田・23区西中・23区東羽田・伊豆諸島・小笠原・火山列島・沖ノ鳥島・南鳥島）
        region(13, [
            box(35.68, 35.90, 138.94, 139.36), box(35.545, 35.78, 139.15, 139.60),
            box(35.508, 35.565, 139.43, 139.50), box(35.550, 35.818, 139.56, 139.75),
            box(35.530, 35.818, 139.74, 139.92),
            box(34.18, 34.80, 139.10, 139.48), box(33.84, 34.15, 139.46, 139.66),
            box(32.43, 33.17, 139.71, 139.87), box(26.55, 27.76, 142.08, 142.26),
            box(24.20, 25.46, 141.25, 141.50), box(20.41, 20.44, 136.06, 136.10),
            box(24.27, 24.31, 153.96, 154.01)
        ]),
        // 14 神奈川県
        region(14, [box(35.12, 35.60, 139.42, 139.80), box(35.13, 35.68, 138.91, 139.55)]),
        // 15 新潟県（本土・佐渡・粟島）
        region(15, [
            box(36.73, 37.35, 137.63, 139.05), box(37.25, 38.05, 138.45, 139.35),
            box(37.10, 38.55, 138.95, 139.90), box(37.78, 38.36, 138.18, 138.58),
            box(38.44, 38.49, 139.22, 139.27)
        ]),
        // 16 富山県
        region(16, [box(36.26, 36.99, 136.76, 137.77)]),
        // 17 石川県
        region(17, [box(36.06, 36.85, 136.24, 136.90), box(36.75, 37.86, 136.60, 137.38)]),
        // 18 福井県
        region(18, [box(35.60, 36.30, 135.90, 136.84), box(35.42, 35.76, 135.43, 136.20)]),
        // 19 山梨県
        region(19, [box(35.16, 35.98, 138.17, 139.14)]),
        // 20 長野県
        region(20, [box(35.95, 37.03, 137.70, 138.75), box(35.19, 36.75, 137.32, 138.55)]),
        // 21 岐阜県
        region(21, [
            box(35.70, 36.47, 136.75, 137.66), box(35.13, 35.85, 136.27, 136.84),
            box(35.26, 35.85, 136.78, 137.60)
        ]),
        // 22 静岡県
        region(22, [
            box(34.58, 35.25, 137.47, 138.25), box(34.75, 35.65, 138.05, 138.73),
            box(34.57, 35.42, 138.68, 139.18)
        ]),
        // 23 愛知県
        region(23, [
            box(34.68, 35.33, 136.67, 137.05), box(35.15, 35.42, 136.78, 137.18),
            box(34.57, 35.33, 136.95, 137.84)
        ]),
        // 24 三重県
        region(24, [box(34.40, 35.26, 136.02, 136.85), box(33.71, 34.55, 135.85, 136.99)]),
        // 25 滋賀県
        region(25, [box(34.78, 35.71, 135.76, 136.46)]),
        // 26 京都府
        region(26, [
            box(35.18, 35.78, 134.85, 135.56), box(34.82, 35.32, 135.35, 135.85),
            box(34.70, 34.92, 135.70, 136.06)
        ]),
        // 27 大阪府
        region(27, [box(34.55, 35.05, 135.39, 135.75), box(34.27, 34.61, 135.09, 135.66)]),
        // 28 兵庫県（北部・南部本土・淡路島）
        region(28, [
            box(35.05, 35.68, 134.36, 135.47), box(34.60, 35.20, 134.25, 135.47),
            box(34.15, 34.62, 134.65, 135.04)
        ]),
        // 29 奈良県
        region(29, [box(33.85, 34.77, 135.54, 136.23)]),
        // 30 和歌山県
        region(30, [box(33.80, 34.39, 135.01, 135.75), box(33.43, 34.05, 135.20, 136.01)]),
        // 31 鳥取県
        region(31, [box(35.05, 35.62, 133.13, 134.51)]),
        // 32 島根県（東部・西部益田・西部浜田・隠岐）
        region(32, [
            box(34.80, 35.58, 132.35, 133.39), box(34.30, 34.80, 131.66, 132.10),
            box(34.75, 35.15, 132.00, 132.68), box(35.98, 36.36, 132.94, 133.41)
        ]),
        // 33 岡山県（本土・笠岡諸島）
        region(33, [box(34.41, 35.36, 133.26, 134.42), box(34.28, 34.48, 133.45, 133.62)]),
        // 34 広島県
        region(34, [box(34.03, 35.11, 132.03, 133.47)]),
        // 35 山口県
        region(35, [
            box(33.71, 34.79, 130.77, 131.85), box(34.05, 34.45, 131.75, 132.26),
            box(33.78, 34.12, 131.75, 132.49)
        ]),
        // 36 徳島県
        region(36, [box(33.54, 34.25, 133.65, 134.82)]),
        // 37 香川県
        region(37, [box(34.01, 34.57, 133.44, 134.45)]),
        // 38 愛媛県
        region(38, [
            box(33.82, 34.30, 132.90, 133.69), box(33.55, 34.10, 132.55, 133.25),
            box(32.89, 33.70, 132.01, 132.95)
        ]),
        // 39 高知県
        region(39, [box(32.70, 33.50, 132.47, 133.20), box(33.20, 33.89, 133.10, 134.32)]),
        // 40 福岡県
        region(40, [box(33.40, 34.01, 130.03, 131.19), box(33.00, 33.50, 130.30, 130.95)]),
        // 41 佐賀県
        region(41, [box(33.15, 33.63, 129.73, 130.15), box(32.95, 33.46, 129.95, 130.55)]),
        // 42 長崎県（北部本土・南部本土・五島・壱岐・対馬）
        region(42, [
            box(33.10, 33.55, 129.35, 129.93), box(32.54, 33.15, 129.62, 130.39),
            box(32.54, 33.32, 128.59, 129.21), box(33.70, 33.87, 129.62, 129.80),
            box(34.08, 34.72, 129.15, 129.50)
        ]),
        // 43 熊本県（本土・天草）
        region(43, [box(32.08, 33.20, 130.40, 131.33), box(32.14, 32.60, 129.95, 130.50)]),
        // 44 大分県
        region(44, [box(32.71, 33.74, 130.82, 132.09)]),
        // 45 宮崎県
        region(45, [box(32.30, 32.84, 131.05, 131.89), box(31.35, 32.40, 130.70, 131.65)]),
        // 46 鹿児島県（本土・種子屋久・トカラ・奄美）
        region(46, [
            box(30.98, 32.22, 129.65, 131.21), box(30.18, 30.85, 130.18, 131.08),
            box(29.10, 30.05, 129.05, 130.00), box(27.01, 28.55, 128.38, 130.06)
        ]),
        // 47 沖縄県（沖縄本島・伊平屋伊是名・久米島・宮古・八重山・大東・沖大東）
        region(47, [
            box(26.05, 26.90, 127.25, 128.36), box(26.89, 27.10, 127.88, 128.05),
            box(26.29, 26.40, 126.70, 126.84), box(24.63, 24.93, 125.14, 125.49),
            box(24.04, 24.63, 122.93, 124.36), box(25.80, 25.98, 131.20, 131.34),
            box(24.45, 24.50, 131.16, 131.21)
        ])
    ].compactMap { $0 }
}
