import Foundation
import ZD8Domain

/// 車両諸元差分プレビューでユーザーが採用を選択した項目だけを保持するパッチです。
struct VehicleSpecificationDraftPatch: Equatable, Sendable {
    /// 採用されたフィールド集合です。
    let adoptedFields: Set<VehicleSpecificationDiffPreview.Field>
    /// 採用されたメーカー名です（未採用時は `nil`）。
    let manufacturer: String?
    /// 採用された車種名です（未採用時は `nil`）。
    let name: String?
    /// 採用された車両型式コードです（未採用時は `nil`）。
    let modelCode: String?
    /// 採用されたエンジン型式です（未採用時は `nil`）。
    let engineModel: String?
    /// 採用された動力区分です（未採用時は `nil`）。
    let powertrain: VehiclePowertrainKind?
    /// 採用されたエネルギー源一覧です（未採用時は `nil`）。
    let energySources: [VehicleEnergySource]?
    /// 採用された燃料タンク容量（L）です（未採用時は `nil`）。
    let tankCapacityLiters: Double?
    /// 採用されたモデル年式です（未採用時は `nil`）。
    let modelYear: Int?

    /// 採用項目が 1 件も存在しないかどうかを返します。
    var isEmpty: Bool {
        adoptedFields.isEmpty
    }

    /// 採用された項目だけを既存 `VehicleProfile` へ非破壊で反映します。
    ///
    /// 責務: 未採用項目および `id`・`vin`・`obdIdentifier`・`photoData`・`note`・
    /// `inspectionDueDate`・`analysisPreferences`・`isDefault`・`updatedAt`・`deletedAt` を保持します。
    /// - Parameter profile: 反映先の車両プロフィール。
    /// - Returns: 採用項目のみを更新した新しい `VehicleProfile`。
    func applying(to profile: VehicleProfile) -> VehicleProfile {
        var updated = profile
        if let manufacturer { updated.manufacturer = manufacturer }
        if let name { updated.name = name }
        if let modelCode { updated.modelCode = modelCode }
        if let engineModel { updated.engineModel = engineModel }
        if let powertrain { updated.powertrain = powertrain }
        if let energySources { updated.energySources = energySources }
        if let tankCapacityLiters { updated.tankCapacityLiters = tankCapacityLiters }
        if let modelYear { updated.modelYear = modelYear }
        updated.energySources = normalizedEnergySourcesIfNeeded(for: updated)
        return updated
    }

    /// 動力区分またはエネルギー源が更新された場合、利用可能な範囲へエネルギー源を整合化します。
    ///
    /// 責務: 選択可能なエネルギー源一覧との不整合による UI ピッカー異常を防ぎます。
    private func normalizedEnergySourcesIfNeeded(for profile: VehicleProfile) -> [VehicleEnergySource] {
        guard powertrain != nil || energySources != nil else {
            return profile.energySources
        }
        let available = VehicleEnergySourcePolicy.availableSources(for: profile.powertrain)
        guard !profile.energySources.contains(where: { available.contains($0) }) else {
            return profile.energySources
        }
        return VehicleEnergySourcePolicy.normalizedSources(
            profile.energySources,
            for: profile.powertrain
        )
    }

    /// 採用された項目だけを編集中の `VehicleEditorDraft` へ反映します。
    ///
    /// 責務: `draft` の手入力中の未採用項目・写真・VIN 入力・メモ・検査期限を破壊せずに採用項目のみ同期します。
    /// - Parameter draft: 反映先の車両エディタドラフト。
    func applying(to draft: inout VehicleEditorDraft) {
        draft.profile = applying(to: draft.profile)
        if let modelCode {
            draft.modelCodeInput = modelCode
        }
    }
}
