import Foundation

/// 既存車両プロフィールへ観測した OBD 識別子を紐づける際に発生し得る拒否理由です。
nonisolated public enum VehicleProfileIdentifierLinkingError: Error, Equatable, Sendable {
    /// 削除墓石が設定された車両へは識別子を紐づけられません。
    case deletedVehicle
    /// 観測された VIN および OBD 識別子がいずれも有効な値ではありません。
    case missingIdentifiers
    /// 既に異なる VIN が登録されている車両へ別の VIN を紐づけようとしました。
    case conflictingVIN
    /// 既に異なる OBD 識別子が登録されている車両へ別の OBD 識別子を紐づけようとしました。
    case conflictingOBDIdentifier
}
