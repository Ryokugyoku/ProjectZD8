import Foundation

/// オフライン車種辞書または外部参照へ渡す車両諸元検索条件です。
nonisolated struct VehicleSpecificationQuery: Equatable, Sendable {
    /// 検索対象の VIN（任意）です。
    let vin: String?
    /// 検索対象の車両型式コード（任意）です。
    let modelCode: String?
    /// 検索対象のメーカー名（任意）です。
    let manufacturer: String?
    /// 検索対象の車種名（任意）です。
    let name: String?
    /// 検索対象のモデル年式（任意）です。
    let modelYear: Int?
    /// 表示・解釈に使用するロケールです。
    let locale: Locale
    /// 外部通信を伴う検索時に VIN 送信を明示許可するかです（既定値は必ず `false`）。
    let allowVINTransmission: Bool

    /// 車両諸元検索条件を生成します。
    ///
    /// 責務: VIN 送信許可を既定 `false` とした安全な検索クエリを構築します。
    /// - Parameters:
    ///   - vin: 17 桁 VIN 文字列。
    ///   - modelCode: 型式コード。
    ///   - manufacturer: メーカー名。
    ///   - name: 車種名。
    ///   - modelYear: モデル年式。
    ///   - locale: 基準ロケール。
    ///   - allowVINTransmission: 外部への VIN 送信許可フラグ（既定値 `false`）。
    init(
        vin: String? = nil,
        modelCode: String? = nil,
        manufacturer: String? = nil,
        name: String? = nil,
        modelYear: Int? = nil,
        locale: Locale = .autoupdatingCurrent,
        allowVINTransmission: Bool = false
    ) {
        self.vin = vin
        self.modelCode = modelCode
        self.manufacturer = manufacturer
        self.name = name
        self.modelYear = modelYear
        self.locale = locale
        self.allowVINTransmission = allowVINTransmission
    }
}

/// 車両諸元検索ポートで発生しうる、機微情報を含まない型付き失敗理由です。
nonisolated enum VehicleSpecificationLookupError: Error, Equatable, Sendable {
    /// VIN が 17 桁形式（`I`/`O`/`Q` 除外）に一致しません。
    case invalidVINFormat
    /// 外部照会サービスに対象車両が見つかりませんでした。
    case noResultFound
    /// 外部照会サービスの通信・解析に失敗しました。
    case externalLookupFailed
}

/// 車両諸元候補をカタログや VIN 判定等から照会するポートです。
nonisolated protocol VehicleSpecificationLookupPort: Sendable {
    /// 条件に一致する車両諸元候補を検索します。
    ///
    /// 責務: 検索条件に合致する既知候補を返し、該当なしの場合は捏造せず空配列を返します。
    /// - Parameter query: 車両諸元検索条件。
    /// - Returns: 一致した車両諸元候補の一覧。
    /// - Throws: キャンセルや通信異常等のエラー。
    func lookupSpecifications(matching query: VehicleSpecificationQuery) async throws -> [VehicleSpecificationSuggestion]
}
