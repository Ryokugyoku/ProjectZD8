import Foundation

/// 手動接続および常駐リンク自動接続で共通使用する車両識別子照合と型式コード判定の規則です。
nonisolated public struct VehicleConnectionMatchingPolicy: Sendable {
    /// 型式コード判定に使用するZD8判定規則です。
    private let zd8Policy = ZD8VehicleModelPolicy()

    /// 共通照合ポリシーを生成します。
    ///
    /// 責務: ステートレスな照合および型式判定規則を構築します。
    public init() {}

    /// 比較用に識別子（VINまたはOBD由来識別子）を正規化します。
    ///
    /// 責務: 前後の空白と改行を除去し、空文字なら `nil`、非空なら大文字へ揃えた比較用文字列を返します。
    /// - Parameter identifier: 正規化する車両識別文字列。
    /// - Returns: 正規化された比較用文字列。`nil` または空白だけの場合は `nil`。
    public func normalizedIdentifier(_ identifier: String?) -> String? {
        guard let trimmed = identifier?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed.uppercased()
    }

    /// 観測したVINおよび非VINのOBD識別子を、登録済み車両一覧から同種識別子で照合します。
    ///
    /// 責務: VINが有効な場合は車両のVINと、VINが無くOBD識別子が有効な場合は車両のOBD識別子と大文字小文字を区別せず照合します。
    /// - Parameters:
    ///   - vin: 観測したVIN。
    ///   - obdIdentifier: 観測した非VINのOBD由来識別子。
    ///   - vehicles: 照合対象の登録済み車両一覧。
    /// - Returns: 一致した最初の車両（並び順優先）。照合対象が空または一致しない場合は `nil`。
    public func matchVehicle(
        vin: String?,
        obdIdentifier: String?,
        in vehicles: [VehicleProfile]
    ) -> VehicleProfile? {
        if let comparableVIN = normalizedIdentifier(vin) {
            return vehicles.first { normalizedIdentifier($0.vin) == comparableVIN }
        }
        if let comparableOBD = normalizedIdentifier(obdIdentifier) {
            return vehicles.first { normalizedIdentifier($0.obdIdentifier) == comparableOBD }
        }
        return nil
    }

    /// 車両識別スナップショットを登録済み車両一覧へ照合します。
    ///
    /// 責務: 観測スナップショットのVINおよびOBD識別子を用いて一致する登録済み車両を返します。
    /// - Parameters:
    ///   - snapshot: OBD識別で取得した観測スナップショット。
    ///   - vehicles: 照合対象の登録済み車両一覧。
    /// - Returns: 一致した最初の車両。一致しない場合は `nil`。
    public func matchVehicle(
        for snapshot: VehicleIdentificationSnapshot,
        in vehicles: [VehicleProfile]
    ) -> VehicleProfile? {
        matchVehicle(vin: snapshot.vin, obdIdentifier: snapshot.obdIdentifier, in: vehicles)
    }

    /// 登録済み車両と観測スナップショットから適用すべき車種型式コードを判定します。
    ///
    /// 責務: 登録車両および観測スナップショットの識別子群へ `ZD8VehicleModelPolicy` を適用し、型式コードの有無を返します。
    /// - Parameters:
    ///   - vehicle: 登録済み車両。未登録の場合は `nil`。
    ///   - identification: 接続時の識別スナップショット。未取得の場合は `nil`。
    /// - Returns: ZD8に該当する場合は `ZD8VehicleModelPolicy.modelCode`、該当しない場合は `nil`。
    public func vehicleModelCode(
        vehicle: VehicleProfile?,
        identification: VehicleIdentificationSnapshot? = nil
    ) -> String? {
        vehicleModelCode(identifiers: [
            vehicle?.vin,
            vehicle?.obdIdentifier,
            identification?.vin,
            identification?.obdIdentifier
        ])
    }

    /// 任意の識別子列から車種型式コードを判定します。
    ///
    /// 責務: 1件でも `ZD8VehicleModelPolicy` に一致する識別子があれば `ZD8VehicleModelPolicy.modelCode` を返します。
    /// - Parameter identifiers: VINやOBD由来識別子の列。
    /// - Returns: いずれかがZD8に一致すれば `ZD8VehicleModelPolicy.modelCode`、不一致なら `nil`。
    public func vehicleModelCode(identifiers: [String?]) -> String? {
        identifiers.contains { zd8Policy.matches($0) } ? ZD8VehicleModelPolicy.modelCode : nil
    }
}
