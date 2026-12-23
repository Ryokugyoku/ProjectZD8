import Foundation
import ZD8Domain

/// iOS / macOS 車両エディタの編集ドラフト状態と `VehicleProfile` 往復変換を保持する純粋型です。
struct VehicleEditorDraft: Equatable, Sendable {
    /// 編集対象の車両プロフィール本体です。
    var profile: VehicleProfile
    /// 手動新規登録時に編集する VIN 文字列です。
    var vinInput: String
    /// ユーザー入力中の車両型式コード文字列です。
    var modelCodeInput: String
    /// 法定検査期限を設定するかどうかです。
    var hasInspectionDueDate: Bool
    /// ピッカー表示用の法定検査満了日（選択カレンダー上の年月日 00:00）です。
    var inspectionPickerDate: Date

    /// 車両プロフィールからエディタ用の初期ドラフトを生成します。
    ///
    /// 責務: `modelCode` の入力文字列化と、保存済み `inspectionDueDate`（UTC 00:00）の対象カレンダー日付への復元を行います。
    /// - Parameters:
    ///   - vehicle: 編集対象の車両プロフィール。
    ///   - calendar: ピッカー表示に用いるカレンダー。既定は `.autoupdatingCurrent` です。
    ///   - referenceDate: 検査期限未設定時のピッカー初期日に用いる基準日時。既定は `Date()` です。
    init(
        vehicle: VehicleProfile,
        calendar: Calendar = .autoupdatingCurrent,
        referenceDate: Date = Date()
    ) {
        self.profile = vehicle
        self.vinInput = vehicle.vin
        self.modelCodeInput = vehicle.modelCode ?? ""
        if let dueDate = vehicle.inspectionDueDate {
            self.hasInspectionDueDate = true
            self.inspectionPickerDate = VehicleInspectionDeadlineStatus.pickerDate(from: dueDate, in: calendar)
        } else {
            self.hasInspectionDueDate = false
            self.inspectionPickerDate = calendar.startOfDay(for: referenceDate)
        }
    }

    /// 現在の編集入力を統合し、保存用の `VehicleProfile` を生成します。
    ///
    /// 責務: 手動入力 VIN・正規化済み `modelCode`・UTC 00:00 正規化済み `inspectionDueDate`（未設定時は `nil`）を欠落なく引き継ぎます。
    /// - Parameters:
    ///   - isVINEditable: 手動入力 VIN を採用するかどうか。
    ///   - calendar: ピッカー日付の年月日解釈に用いるカレンダー。既定は `.autoupdatingCurrent` です。
    /// - Returns: 編集内容を反映した保存用 `VehicleProfile`。
    func makeProfile(
        isVINEditable: Bool,
        calendar: Calendar = .autoupdatingCurrent
    ) -> VehicleProfile {
        let resolvedVIN = isVINEditable ? vinInput : profile.vin
        let trimmedModelCode = modelCodeInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedModelCode = trimmedModelCode.isEmpty ? nil : trimmedModelCode
        let resolvedInspectionDueDate = hasInspectionDueDate
            ? VehicleInspectionDeadlineStatus.normalizedStorageDate(from: inspectionPickerDate, in: calendar)
            : nil

        return VehicleProfile(
            id: profile.id,
            vin: resolvedVIN,
            obdIdentifier: profile.obdIdentifier,
            name: profile.name,
            manufacturer: profile.manufacturer,
            engineModel: profile.engineModel,
            powertrain: profile.powertrain,
            energySources: profile.energySources,
            tankCapacityLiters: profile.tankCapacityLiters,
            modelYear: profile.modelYear,
            note: profile.note,
            photoData: profile.photoData,
            isDefault: profile.isDefault,
            updatedAt: profile.updatedAt,
            deletedAt: profile.deletedAt,
            analysisPreferences: profile.analysisPreferences,
            modelCode: resolvedModelCode,
            inspectionDueDate: resolvedInspectionDueDate
        )
    }

    /// 諸元差分適用世代が進んだ場合のみ、採用項目パッチを編集中ドラフトへ安全に反映します。
    ///
    /// 責務: 未採用項目・写真・VIN 入力・メモ・検査期限・各種識別子を破壊せず、新しい世代の採用差分だけを同期します。
    /// - Parameters:
    ///   - patch: 適用対象の採用項目パッチ。
    ///   - latestRevision: 状態管理側が公開する最新の適用世代番号。
    ///   - lastAppliedRevision: ビュー側が既に反映済みの世代番号。
    /// - Returns: ドラフト内容が更新された場合は `true`。
    @discardableResult
    mutating func applySpecificationPatchIfNeeded(
        _ patch: VehicleSpecificationDraftPatch?,
        latestRevision: Int,
        lastAppliedRevision: inout Int
    ) -> Bool {
        guard latestRevision > lastAppliedRevision else { return false }
        lastAppliedRevision = latestRevision
        guard let patch, !patch.isEmpty else { return false }
        patch.applying(to: &self)
        return true
    }
}
