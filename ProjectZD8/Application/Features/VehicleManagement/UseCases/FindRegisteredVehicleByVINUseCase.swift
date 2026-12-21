import ZD8Domain
/// 観測したVINまたは非VINのOBD識別子に一致する登録済み車両を、サインイン中アカウントの車両一覧から探します。
@MainActor
struct FindRegisteredVehicleByVINUseCase {
    /// アカウント単位の車両保存先です。
    private let repository: any VehicleRepository
    /// 手動接続と常駐リンク自動接続で共通の照合規則です。
    private let matchingPolicy = VehicleConnectionMatchingPolicy()

    /// 車両保存先を固定して生成します。
    ///
    /// 責務: 照合に使う車両一覧の読込元を固定します。
    /// - Parameter repository: アカウント単位の車両保存先。
    init(repository: any VehicleRepository) {
        self.repository = repository
    }

    /// VINまたはOBD由来識別子に一致する登録済み車両を返します。
    ///
    /// 責務: 共通照合ポリシーで識別子を正規化し、読込済み車両または保存先の車両一覧から一致車両を返します。
    /// - Parameters:
    ///   - vin: 観測したVIN。`nil` や空白だけの場合はOBD識別子へフォールバックします。
    ///   - obdIdentifier: 観測した非VINのOBD由来識別子。
    ///   - accountIdentifier: サインイン中アカウントの識別子。`nil` や空の場合は照合しません。
    ///   - cachedVehicles: 既に読込済みの車両一覧。指定時は保存先を再取得せず照合します。
    /// - Returns: 一致した最初の車両(一覧の並び順)。照合しない場合と一致しない場合は `nil`。
    /// - Throws: 車両一覧を読み込めなかった場合の保存先エラー。
    func execute(
        vin: String?,
        obdIdentifier: String? = nil,
        accountIdentifier: String?,
        cachedVehicles: [VehicleProfile]? = nil
    ) async throws -> VehicleProfile? {
        guard let accountIdentifier, !accountIdentifier.isEmpty,
              matchingPolicy.normalizedIdentifier(vin) != nil
                || matchingPolicy.normalizedIdentifier(obdIdentifier) != nil else { return nil }
        let vehicles: [VehicleProfile]
        if let cachedVehicles {
            vehicles = cachedVehicles
        } else {
            vehicles = try await repository.loadVehicles(for: accountIdentifier)
        }
        return matchingPolicy.matchVehicle(vin: vin, obdIdentifier: obdIdentifier, in: vehicles)
    }

    /// 比較用に識別子を正規化します。
    ///
    /// 責務: 前後の空白を除いて大文字へ揃え、空なら比較対象外にします。
    /// - Parameter vin: 正規化する識別文字列。
    /// - Returns: 正規化した文字列。`nil` や空白だけの場合は `nil`。
    static func comparableVIN(_ vin: String?) -> String? {
        VehicleConnectionMatchingPolicy().normalizedIdentifier(vin)
    }
}
