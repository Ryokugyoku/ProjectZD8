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

    /// 編集開始時点の正規化済み基準プロフィール（未保存変更判定の比較基準）です。
    private let initialComparableProfile: VehicleProfile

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
        let resolvedPickerDate: Date
        if let dueDate = vehicle.inspectionDueDate {
            self.hasInspectionDueDate = true
            resolvedPickerDate = VehicleInspectionDeadlineStatus.pickerDate(from: dueDate, in: calendar)
        } else {
            self.hasInspectionDueDate = false
            resolvedPickerDate = calendar.startOfDay(for: referenceDate)
        }
        self.inspectionPickerDate = resolvedPickerDate
        self.initialComparableProfile = Self.comparableProfile(
            from: Self.buildProfile(
                base: vehicle,
                resolvedVIN: vehicle.vin,
                modelCodeInput: vehicle.modelCode ?? "",
                hasInspectionDueDate: vehicle.inspectionDueDate != nil,
                inspectionPickerDate: resolvedPickerDate,
                calendar: calendar
            )
        )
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
        Self.buildProfile(
            base: profile,
            resolvedVIN: isVINEditable ? vinInput : profile.vin,
            modelCodeInput: modelCodeInput,
            hasInspectionDueDate: hasInspectionDueDate,
            inspectionPickerDate: inspectionPickerDate,
            calendar: calendar
        )
    }

    /// 初期化時点の基準プロフィールと比較し、未保存の編集変更があるかどうかを返します。
    ///
    /// 責務: エネルギー源の編集開始時既定補完や前後空白正規化による誤検知を排除しつつ、
    /// 入力項目・写真・諸元補完パッチの差分を判定します。
    /// - Parameters:
    ///   - isVINEditable: 手動入力 VIN を保存対象に含めるかどうか。
    ///   - calendar: ピッカー日付の年月日解釈に用いるカレンダー。既定は `.autoupdatingCurrent` です。
    /// - Returns: 基準プロフィールと実質的な差分がある場合は `true`。
    func hasUnsavedChanges(
        isVINEditable: Bool,
        calendar: Calendar = .autoupdatingCurrent
    ) -> Bool {
        let current = Self.comparableProfile(
            from: makeProfile(isVINEditable: isVINEditable, calendar: calendar)
        )
        return current != initialComparableProfile
    }

    /// 編集値と正規化ルールを適用した `VehicleProfile` を組み立てます。
    ///
    /// 責務: `makeProfile` と基準プロフィール構築で同一の正規化・全項目引き継ぎを保証します。
    private static func buildProfile(
        base: VehicleProfile,
        resolvedVIN: String,
        modelCodeInput: String,
        hasInspectionDueDate: Bool,
        inspectionPickerDate: Date,
        calendar: Calendar
    ) -> VehicleProfile {
        let trimmedModelCode = modelCodeInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedModelCode = trimmedModelCode.isEmpty ? nil : trimmedModelCode
        let resolvedInspectionDueDate = hasInspectionDueDate
            ? VehicleInspectionDeadlineStatus.normalizedStorageDate(from: inspectionPickerDate, in: calendar)
            : nil

        return VehicleProfile(
            id: base.id,
            vin: resolvedVIN,
            obdIdentifier: base.obdIdentifier,
            name: base.name,
            manufacturer: base.manufacturer,
            engineModel: base.engineModel,
            powertrain: base.powertrain,
            energySources: base.energySources,
            tankCapacityLiters: base.tankCapacityLiters,
            modelYear: base.modelYear,
            note: base.note,
            photoData: base.photoData,
            isDefault: base.isDefault,
            updatedAt: base.updatedAt,
            deletedAt: base.deletedAt,
            analysisPreferences: base.analysisPreferences,
            modelCode: resolvedModelCode,
            inspectionDueDate: resolvedInspectionDueDate,
            collectsExperimentalPIDs: base.collectsExperimentalPIDs
        )
    }

    /// 比較前にエネルギー源の編集開始時既定補完を適用し、初回描画時の誤検知を防ぎます。
    ///
    /// 責務: 未入力のエネルギー源だけを動力区分の既定値で補完し、未編集状態の比較基準を揃えます。
    private static func comparableProfile(from profile: VehicleProfile) -> VehicleProfile {
        var normalized = profile
        normalized.energySources = VehicleEnergySourcePolicy.sourcesForEditing(
            profile.energySources,
            powertrain: profile.powertrain
        )
        return normalized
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
