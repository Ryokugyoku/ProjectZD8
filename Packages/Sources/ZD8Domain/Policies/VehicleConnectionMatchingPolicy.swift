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

    /// 型式コード入力文字列を保存・照合用の正規形へ変換します。
    ///
    /// 責務: 前後の空白と改行を除去して大文字化し、`^[A-Z0-9-]{2,16}$` に一致する場合のみ返します。
    /// - Parameter code: 正規化する車両型式コード。
    /// - Returns: 規約を満たす大文字型式コード。未入力または形式不正時は `nil`。
    public func normalizedModelCode(_ code: String?) -> String? {
        guard let trimmed = code?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased(),
              trimmed.count >= 2,
              trimmed.count <= 16,
              trimmed.utf8.allSatisfy({ Self.isAllowedModelCodeASCII($0) }) else {
            return nil
        }
        return trimmed
    }

    /// 登録済み車両と観測スナップショットから適用すべき車種型式コードを判定します。
    ///
    /// 責務: `vehicle.modelCode` の正規化値を最優先で返し、未設定時のみVIN/OBD識別子へ `ZD8VehicleModelPolicy` を適用します。
    /// - Parameters:
    ///   - vehicle: 登録済み車両。未登録の場合は `nil`。
    ///   - identification: 接続時の識別スナップショット。未取得の場合は `nil`。
    /// - Returns: 確定した車両型式コード。該当しない場合は `nil`。
    public func vehicleModelCode(
        vehicle: VehicleProfile?,
        identification: VehicleIdentificationSnapshot? = nil
    ) -> String? {
        if let explicit = normalizedModelCode(vehicle?.modelCode) {
            return explicit
        }
        return vehicleModelCode(identifiers: [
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

    /// 1バイトASCII文字が型式コード許可文字（`A-Z`, `0-9`, `-`）かを判定します。
    ///
    /// 責務: 非ASCII文字や記号を除外した厳密なASCIIバイト判定を行います。
    /// - Parameter byte: 判定対象のUTF-8バイト。
    /// - Returns: 許可文字であれば `true`。
    private static func isAllowedModelCodeASCII(_ byte: UInt8) -> Bool {
        (byte >= 0x41 && byte <= 0x5A)
            || (byte >= 0x30 && byte <= 0x39)
            || byte == 0x2D
    }
}
