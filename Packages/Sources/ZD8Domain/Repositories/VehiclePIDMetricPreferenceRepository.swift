/// 車両単位の共通指標（`canonicalMetricKey`）ごとの手動採用元PID選択を永続化する能力です。
@MainActor
public protocol VehiclePIDMetricPreferenceRepository: Sendable {
    /// 指定車両に登録されている共通指標別の手動採用元選択を取得します。
    ///
    /// 責務: 1件の車両IDに属する手動採用元選択を返します。
    /// - Parameter vehicleID: 照会するアプリ内車両識別子。
    /// - Returns: 保存済みの手動採用元選択一覧。
    /// - Throws: 永続読込に失敗した場合のエラー。
    func preferences(for vehicleID: VehicleID) throws -> [CanonicalMetricPreference]

    /// 指定車両の共通指標に対する手動採用元選択を保存または更新します。
    ///
    /// 責務: `(vehicleID, canonicalMetricKey)` を単位として優先採用PIDと更新日時を永続化します。
    /// - Parameter preference: 保存する手動採用元選択。
    /// - Throws: 永続書込に失敗した場合のエラー。
    func savePreference(_ preference: CanonicalMetricPreference) throws

    /// 指定車両の特定共通指標に対する手動採用元選択を削除します。
    ///
    /// 責務: 1件の共通指標の優先設定を既定解決（標準優先）へ戻すために選択を削除します。
    /// - Parameters:
    ///   - canonicalMetricKey: 削除対象の共通指標キー。
    ///   - vehicleID: 削除対象のアプリ内車両識別子。
    /// - Throws: 永続削除に失敗した場合のエラー。
    func deletePreference(for canonicalMetricKey: String, vehicleID: VehicleID) throws

    /// 指定車両に紐づく手動採用元選択をすべて削除します。
    ///
    /// 責務: 車両削除またはアカウント削除時に残留選択を一括消去します。
    /// - Parameter vehicleID: 削除対象のアプリ内車両識別子。
    /// - Throws: 永続削除に失敗した場合のエラー。
    func deletePreferences(for vehicleID: VehicleID) throws
}
