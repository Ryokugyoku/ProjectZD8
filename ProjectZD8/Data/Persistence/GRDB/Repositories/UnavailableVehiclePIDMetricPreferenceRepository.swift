import ZD8Domain

/// 共通指標手動採用元DBを準備できない場合に明示的失敗を返します。
struct UnavailableVehiclePIDMetricPreferenceRepository: VehiclePIDMetricPreferenceRepository {
    /// 永続化境界が利用不能であることを示す内部エラーです。
    private struct UnavailableError: Error {}

    /// 利用不能境界を生成します。
    ///
    /// 責務: DB準備失敗時のフォールバックRepositoryを構築します。
    init() {}

    /// 常に読込失敗を通知します。
    ///
    /// 責務: 採用元選択読込を利用不能エラーへ変換します。
    /// - Parameter vehicleID: 使用しない車両識別子。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `UnavailableError`。
    func preferences(for vehicleID: VehicleID) throws -> [CanonicalMetricPreference] {
        throw UnavailableError()
    }

    /// 常に保存失敗を通知します。
    ///
    /// 責務: 採用元選択保存を利用不能エラーへ変換します。
    /// - Parameter preference: 保存しない選択情報。
    /// - Throws: 常に `UnavailableError`。
    func savePreference(_ preference: CanonicalMetricPreference) throws {
        throw UnavailableError()
    }

    /// 常に個別削除失敗を通知します。
    ///
    /// 責務: 採用元選択の個別削除を利用不能エラーへ変換します。
    /// - Parameters:
    ///   - canonicalMetricKey: 使用しない共通指標キー。
    ///   - vehicleID: 使用しない車両識別子。
    /// - Throws: 常に `UnavailableError`。
    func deletePreference(for canonicalMetricKey: String, vehicleID: VehicleID) throws {
        throw UnavailableError()
    }

    /// 常に一括削除失敗を通知します。
    ///
    /// 責務: 車両別採用元選択の一括削除を利用不能エラーへ変換します。
    /// - Parameter vehicleID: 使用しない車両識別子。
    /// - Throws: 常に `UnavailableError`。
    func deletePreferences(for vehicleID: VehicleID) throws {
        throw UnavailableError()
    }
}
