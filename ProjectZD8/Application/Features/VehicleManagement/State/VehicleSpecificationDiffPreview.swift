import Foundation
import ZD8Domain

/// 編集中プロフィールと諸元候補を比較し、ユーザー確認と項目別採用制御を担う純粋モデルです。
struct VehicleSpecificationDiffPreview: Equatable, Sendable {
    /// 差分プレビューおよびドラフト適用の対象となる車両諸元項目です。
    enum Field: String, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
        case manufacturer
        case name
        case modelCode
        case engineModel
        case powertrain
        case energySources
        case tankCapacityLiters
        case modelYear

        /// 一意識別子を返します。
        var id: String { rawValue }

        /// 項目ラベルに対応するローカライズキーを返します。
        var labelKey: String {
            switch self {
            case .manufacturer: return "garage.field.manufacturer"
            case .name: return "garage.field.name"
            case .modelCode: return "garage.field.model_code"
            case .engineModel: return "garage.field.engine_model"
            case .powertrain: return "garage.field.powertrain"
            case .energySources: return "garage.field.energy"
            case .tankCapacityLiters: return "garage.field.tank"
            case .modelYear: return "garage.field.model_year"
            }
        }
    }

    /// 差分項目が保持する型付き値です。
    enum FieldValue: Equatable, Sendable {
        case text(String)
        case powertrain(VehiclePowertrainKind)
        case energySources([VehicleEnergySource])
        case tankCapacityLiters(Double)
        case modelYear(Int)
    }

    /// 既存値と候補値の比較区分です。
    enum ChangeKind: Equatable, Sendable {
        /// 既存値が空/未設定のため初期選択される新規補完項目です。
        case fillEmpty
        /// 既存値が存在するため誤上書き防止として初期未選択になる項目です。
        case overwriteExisting
        /// 現在値と候補値が同一で変更不要な項目です。
        case unchanged
    }

    /// 1 項目分の差分比較結果と採用選択状態です。
    struct FieldItem: Equatable, Sendable, Identifiable {
        /// 対象フィールドです。
        let field: Field
        /// 現在の編集中プロフィール側の値です（空/未設定なら `nil`）。
        let currentValue: FieldValue?
        /// 補完候補側の値です。
        let suggestedValue: FieldValue
        /// 既存値との比較区分です。
        let changeKind: ChangeKind
        /// 適用対象として選択されているかを示します。
        var isAdopted: Bool

        /// 一意識別子を返します。
        var id: Field { field }

        /// 既存値と候補値に差分があるかを返します。
        var hasDifference: Bool {
            changeKind != .unchanged
        }
    }

    /// 出典情報を含む採用対象の車両諸元候補です。
    let suggestion: VehicleSpecificationSuggestion
    /// 候補に値が含まれる項目ごとの差分一覧です。
    private(set) var items: [FieldItem]

    /// 提案元種別です。
    var sourceKind: VehicleSpecificationSuggestion.SourceKind {
        suggestion.sourceKind
    }

    /// 参照元の検証済み URL です（書類 OCR・オフライン辞書は `nil`）。
    var sourceURL: URL? {
        suggestion.sourceURL
    }

    /// 提案の信頼度区分です。
    var confidence: VehicleSpecificationSuggestion.Confidence {
        suggestion.confidence
    }

    /// ユーザー確認を必須とするかを示します。
    var requiresConfirmation: Bool {
        suggestion.requiresConfirmation
    }

    /// オンデバイス生成モデルによる推測結果か（「AI 推測（要確認）」バッジ対象）を返します。
    var isAIGenerated: Bool {
        suggestion.isAIGenerated
            || suggestion.sourceKind == .documentOCRLLM
            || suggestion.sourceKind == .webTextLLM
    }

    /// 出典種別に対応するローカライズキーを返します。
    var sourceLabelKey: String {
        VehicleSpecificationLookupPresentation.sourceLabelKey(for: suggestion.sourceKind)
    }

    /// 変更可能な差分項目が 1 件以上あるかを返します。
    var hasAdoptableChanges: Bool {
        items.contains { $0.hasDifference }
    }

    /// 適用対象として選択済みの項目が 1 件以上あるかを返します。
    var hasAdoptedChanges: Bool {
        items.contains { $0.isAdopted }
    }

    /// 採用対象として選択中のフィールド集合を返します。
    var adoptedFields: Set<Field> {
        Set(items.filter(\.isAdopted).map(\.field))
    }

    /// 編集中プロフィールと諸元候補から安全な初期選択済みの差分プレビューを生成します。
    ///
    /// 責務: 空欄項目のみ初期選択し、既存入力あり項目は誤上書き防止のため初期未選択、同一値項目は変更不要として分類します。
    /// - Parameters:
    ///   - currentProfile: 現在の編集中プロフィール（ドラフト値）。
    ///   - suggestion: 確認対象の車両諸元候補。
    init(currentProfile: VehicleProfile, suggestion: VehicleSpecificationSuggestion) {
        self.suggestion = suggestion
        self.items = Self.buildItems(currentProfile: currentProfile, suggestion: suggestion)
    }

    /// 指定項目の採用状態を反転した新しいプレビューを返します（変更不要項目は無効）。
    ///
    /// 責務: ユーザーによる個別採用・解除操作を純粋値として反映します。
    /// - Parameter field: 採用を切り替える対象フィールド。
    /// - Returns: 採用状態更新後の差分プレビュー。
    func toggling(field: Field) -> VehicleSpecificationDiffPreview {
        var copy = self
        guard let index = copy.items.firstIndex(where: { $0.field == field }),
              copy.items[index].hasDifference else {
            return copy
        }
        copy.items[index].isAdopted.toggle()
        return copy
    }

    /// 指定項目の採用状態を明示的に設定した新しいプレビューを返します（変更不要項目は無効）。
    ///
    /// 責務: テストや UI トグルから任意項目の採用可否を直接指定できるようにします。
    /// - Parameters:
    ///   - adopted: 設定する採用フラグ。
    ///   - field: 対象フィールド。
    /// - Returns: 更新後の差分プレビュー。
    func settingAdoption(_ adopted: Bool, for field: Field) -> VehicleSpecificationDiffPreview {
        var copy = self
        guard let index = copy.items.firstIndex(where: { $0.field == field }),
              copy.items[index].hasDifference else {
            return copy
        }
        copy.items[index].isAdopted = adopted
        return copy
    }

    /// 変更不要を除く全候補項目を一括で採用選択します。
    ///
    /// 責務: ユーザーが明示的に一括選択した時のみ既存値上書き項目も含めて採用可能にします。
    /// - Returns: 全差分項目を採用状態にした差分プレビュー。
    func selectingAll() -> VehicleSpecificationDiffPreview {
        var copy = self
        for index in copy.items.indices where copy.items[index].hasDifference {
            copy.items[index].isAdopted = true
        }
        return copy
    }

    /// すべての採用選択を解除します。
    ///
    /// 責務: プレビュー上の全選択を安全な未採用状態へ戻します。
    /// - Returns: 全項目を未採用にした差分プレビュー。
    func deselectingAll() -> VehicleSpecificationDiffPreview {
        var copy = self
        for index in copy.items.indices {
            copy.items[index].isAdopted = false
        }
        return copy
    }

    /// 採用選択済みの項目だけを抜き出したドラフトパッチを生成します。
    ///
    /// 責務: `VehicleEditorDraft` および `editingVehicle` へ未採用項目や他属性を壊さず反映できるパッチを返します。
    /// - Returns: 採用項目のみを含む `VehicleSpecificationDraftPatch`。
    func makeDraftPatch() -> VehicleSpecificationDraftPatch {
        let adopted = Dictionary(
            uniqueKeysWithValues: items.filter(\.isAdopted).map { ($0.field, $0.suggestedValue) }
        )
        return VehicleSpecificationDraftPatch(
            adoptedFields: Set(adopted.keys),
            manufacturer: textValue(from: adopted[.manufacturer]),
            name: textValue(from: adopted[.name]),
            modelCode: textValue(from: adopted[.modelCode]),
            engineModel: textValue(from: adopted[.engineModel]),
            powertrain: powertrainValue(from: adopted[.powertrain]),
            energySources: energySourcesValue(from: adopted[.energySources]),
            tankCapacityLiters: tankCapacityValue(from: adopted[.tankCapacityLiters]),
            modelYear: modelYearValue(from: adopted[.modelYear])
        )
    }

    /// 採用選択済みの項目だけを指定プロフィールへ反映した新しいプロフィールを返します。
    ///
    /// 責務: 未採用項目および車両識別子・写真・メモ・検査期限・解析設定等を一切変更せず採用結果のみを適用します。
    /// - Parameter profile: 反映先の車両プロフィール。
    /// - Returns: 採用項目のみ更新済みの `VehicleProfile`。
    func applyingAdoptedFields(to profile: VehicleProfile) -> VehicleProfile {
        makeDraftPatch().applying(to: profile)
    }

    /// 8 項目すべての比較結果を正規順序で構築します。
    ///
    /// 責務: 候補に非空値が存在する項目だけを抽出し、既存値保護規則に従って初期状態を設定します。
    private static func buildItems(
        currentProfile: VehicleProfile,
        suggestion: VehicleSpecificationSuggestion
    ) -> [FieldItem] {
        var result: [FieldItem] = []
        if let item = textItem(
            field: .manufacturer,
            current: currentProfile.manufacturer,
            suggested: suggestion.manufacturer
        ) {
            result.append(item)
        }
        if let item = textItem(
            field: .name,
            current: currentProfile.name,
            suggested: suggestion.name
        ) {
            result.append(item)
        }
        if let item = textItem(
            field: .modelCode,
            current: currentProfile.modelCode,
            suggested: suggestion.modelCode
        ) {
            result.append(item)
        }
        if let item = textItem(
            field: .engineModel,
            current: currentProfile.engineModel,
            suggested: suggestion.engineModel
        ) {
            result.append(item)
        }
        if let item = powertrainItem(current: currentProfile.powertrain, suggested: suggestion.powertrain) {
            result.append(item)
        }
        if let item = energySourcesItem(current: currentProfile.energySources, suggested: suggestion.energySources) {
            result.append(item)
        }
        if let item = tankItem(
            current: currentProfile.tankCapacityLiters,
            suggested: suggestion.tankCapacityLiters
        ) {
            result.append(item)
        }
        if let item = yearItem(current: currentProfile.modelYear, suggested: suggestion.modelYear) {
            result.append(item)
        }
        return result
    }

    /// 文字列項目1件分の差分項目を生成します。
    ///
    /// 責務: 前後空白を除去して空欄・同一値・既存値ありを判定します。
    private static func textItem(field: Field, current: String?, suggested: String?) -> FieldItem? {
        guard let trimmedSuggested = suggested?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmedSuggested.isEmpty else {
            return nil
        }
        let trimmedCurrent = current?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmedCurrent.isEmpty {
            return FieldItem(
                field: field,
                currentValue: nil,
                suggestedValue: .text(trimmedSuggested),
                changeKind: .fillEmpty,
                isAdopted: true
            )
        }
        let isSame = trimmedCurrent == trimmedSuggested
        return FieldItem(
            field: field,
            currentValue: .text(trimmedCurrent),
            suggestedValue: .text(trimmedSuggested),
            changeKind: isSame ? .unchanged : .overwriteExisting,
            isAdopted: false
        )
    }

    /// 動力区分項目の差分を生成します。
    ///
    /// 責務: 非オプショナルな既存動力区分を保護対象として比較します。
    private static func powertrainItem(
        current: VehiclePowertrainKind,
        suggested: VehiclePowertrainKind?
    ) -> FieldItem? {
        guard let suggested else { return nil }
        let isSame = current == suggested
        return FieldItem(
            field: .powertrain,
            currentValue: .powertrain(current),
            suggestedValue: .powertrain(suggested),
            changeKind: isSame ? .unchanged : .overwriteExisting,
            isAdopted: false
        )
    }

    /// エネルギー源配列項目の差分を生成します。
    ///
    /// 責務: 空配列を未設定として初期選択し、既存エネルギー源がある場合は初期未選択で保護します。
    private static func energySourcesItem(
        current: [VehicleEnergySource],
        suggested: [VehicleEnergySource]
    ) -> FieldItem? {
        guard !suggested.isEmpty else { return nil }
        if current.isEmpty {
            return FieldItem(
                field: .energySources,
                currentValue: nil,
                suggestedValue: .energySources(suggested),
                changeKind: .fillEmpty,
                isAdopted: true
            )
        }
        let isSame = current == suggested
        return FieldItem(
            field: .energySources,
            currentValue: .energySources(current),
            suggestedValue: .energySources(suggested),
            changeKind: isSame ? .unchanged : .overwriteExisting,
            isAdopted: false
        )
    }

    /// 燃料タンク容量項目の差分を生成します。
    ///
    /// 責務: 浮動小数点の微小誤差を考慮して同一値・未設定・既存値ありを分類します。
    private static func tankItem(current: Double?, suggested: Double?) -> FieldItem? {
        guard let suggested, suggested.isFinite else { return nil }
        guard let current else {
            return FieldItem(
                field: .tankCapacityLiters,
                currentValue: nil,
                suggestedValue: .tankCapacityLiters(suggested),
                changeKind: .fillEmpty,
                isAdopted: true
            )
        }
        let isSame = abs(current - suggested) < 0.0001
        return FieldItem(
            field: .tankCapacityLiters,
            currentValue: .tankCapacityLiters(current),
            suggestedValue: .tankCapacityLiters(suggested),
            changeKind: isSame ? .unchanged : .overwriteExisting,
            isAdopted: false
        )
    }

    /// モデル年式項目の差分を生成します。
    ///
    /// 責務: 未設定時のみ初期選択し、既存年式がある場合は保護します。
    private static func yearItem(current: Int?, suggested: Int?) -> FieldItem? {
        guard let suggested else { return nil }
        guard let current else {
            return FieldItem(
                field: .modelYear,
                currentValue: nil,
                suggestedValue: .modelYear(suggested),
                changeKind: .fillEmpty,
                isAdopted: true
            )
        }
        let isSame = current == suggested
        return FieldItem(
            field: .modelYear,
            currentValue: .modelYear(current),
            suggestedValue: .modelYear(suggested),
            changeKind: isSame ? .unchanged : .overwriteExisting,
            isAdopted: false
        )
    }

    /// `FieldValue` から文字列を取り出します。
    ///
    /// 責務: パッチ構築時の型安全な文字列フィールド抽出を担います。
    private func textValue(from value: FieldValue?) -> String? {
        if case let .text(text) = value { return text }
        return nil
    }

    /// `FieldValue` から動力区分を取り出します。
    ///
    /// 責務: パッチ構築時の型安全な動力区分抽出を担います。
    private func powertrainValue(from value: FieldValue?) -> VehiclePowertrainKind? {
        if case let .powertrain(kind) = value { return kind }
        return nil
    }

    /// `FieldValue` からエネルギー源配列を取り出します。
    ///
    /// 責務: パッチ構築時の型安全なエネルギー源抽出を担います。
    private func energySourcesValue(from value: FieldValue?) -> [VehicleEnergySource]? {
        if case let .energySources(sources) = value { return sources }
        return nil
    }

    /// `FieldValue` から燃料タンク容量を取り出します。
    ///
    /// 責務: パッチ構築時の型安全なタンク容量抽出を担います。
    private func tankCapacityValue(from value: FieldValue?) -> Double? {
        if case let .tankCapacityLiters(liters) = value { return liters }
        return nil
    }

    /// `FieldValue` からモデル年式を取り出します。
    ///
    /// 責務: パッチ構築時の型安全なモデル年式抽出を担います。
    private func modelYearValue(from value: FieldValue?) -> Int? {
        if case let .modelYear(year) = value { return year }
        return nil
    }
}
