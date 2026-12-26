import Foundation
import ZD8Domain

/// 端末内独自OBD PID定義（下書き含む）の登録・更新・一覧取得・論理削除を安全検証付きで実行します。
@MainActor
struct ManageCustomOBDPIDUseCase {
    /// 独自PID管理処理で明示的に通知する入力・存在エラーです。
    enum Error: Swift.Error, Equatable {
        /// アカウント識別子が空のため保存・照会・削除を実行できません。
        case emptyAccountIdentifier
        /// 指定IDの独自PID定義が存在しないか、既に論理削除済みです。
        case definitionNotFound
    }

    /// 独自PIDの新規登録および更新に必要な入力値です。
    struct DraftInput: Equatable, Sendable {
        /// 紐づく登録車両IDです（全車両共通または未割当時は `nil`）。
        let vehicleID: VehicleID?
        /// OBD要求のService番号です（`0x01`, `0x21`, `0x22` のみ許可）。
        let service: UInt8
        /// Service内のPID番号です（`0x01`/`0x21` は `0...0xFF`、`0x22` は `0...0xFFFF`）。
        let pid: UInt16
        /// 送信先11bit CANヘッダーです（`0x01` 時は `nil`、`0x21`/`0x22` 時は必須）。
        let header: UInt16?
        /// 受信フィルタ11bit CANヘッダーです。
        let responseHeader: UInt16?
        /// 対象車両型式コードです（`0x01` 時は `nil`、`0x21`/`0x22` 時は必須）。
        let vehicleModelCode: String?
        /// 共通指標キーです（任意）。
        let canonicalMetricKey: String?
        /// 明示5系統カテゴリです（任意）。
        let category: OBDPIDCategory?
        /// 対象トランスミッション区分です。
        let transmissionType: OBDPIDTransmissionFilter
        /// 適用開始年式です（任意）。
        let modelYearFrom: Int?
        /// 適用終了年式です（任意）。
        let modelYearTo: Int?
        /// 適用VIN接頭辞です（任意）。
        let vinPrefix: String?
        /// ユーザー設定の表示名です（1〜64文字・制御文字禁止）。
        let displayName: String
        /// 実車確認メモ・補足説明です（0〜280文字・制御文字禁止）。
        let notes: String
        /// 数式評価に必要な応答バイト数です（`nil` 時は数式なし）。
        let requiredByteCount: Int?
        /// 制限付き変換数式です。
        let formula: String?
        /// 計算結果の単位です。
        let unit: String
        /// 許容最小値です。
        let minimumValue: Double?
        /// 許容最大値です。
        let maximumValue: Double?
        /// ポーリング更新頻度階層です。
        let pollingTier: OBDPIDPollingTier
        /// 一次資料URIです（未指定または空白時はローカル予約URIを自動付与します）。
        let sourceURI: String?
        /// 代表生応答バイト列です。
        let sampleHexPayload: [UInt8]
        /// 下書き状態として保存する場合は `true`、確定保存する場合は `false` です。
        let isDraft: Bool
        /// 定義改訂番号です（未指定時は新規 `1`、更新時は既存値を維持します）。
        let revision: Int?

        /// 独自PID入力値を生成します。
        ///
        /// 責務: 独自PID登録・編集に必要な全入力項目を不変値として保持します。
        init(
            vehicleID: VehicleID? = nil,
            service: UInt8,
            pid: UInt16,
            header: UInt16? = nil,
            responseHeader: UInt16? = nil,
            vehicleModelCode: String? = nil,
            canonicalMetricKey: String? = nil,
            category: OBDPIDCategory? = nil,
            transmissionType: OBDPIDTransmissionFilter = .any,
            modelYearFrom: Int? = nil,
            modelYearTo: Int? = nil,
            vinPrefix: String? = nil,
            displayName: String,
            notes: String = "",
            requiredByteCount: Int?,
            formula: String?,
            unit: String = "",
            minimumValue: Double? = nil,
            maximumValue: Double? = nil,
            pollingTier: OBDPIDPollingTier = .normal,
            sourceURI: String? = nil,
            sampleHexPayload: [UInt8] = [],
            isDraft: Bool = true,
            revision: Int? = nil
        ) {
            self.vehicleID = vehicleID
            self.service = service
            self.pid = pid
            self.header = header
            self.responseHeader = responseHeader
            self.vehicleModelCode = vehicleModelCode
            self.canonicalMetricKey = canonicalMetricKey
            self.category = category
            self.transmissionType = transmissionType
            self.modelYearFrom = modelYearFrom
            self.modelYearTo = modelYearTo
            self.vinPrefix = vinPrefix
            self.displayName = displayName
            self.notes = notes
            self.requiredByteCount = requiredByteCount
            self.formula = formula
            self.unit = unit
            self.minimumValue = minimumValue
            self.maximumValue = maximumValue
            self.pollingTier = pollingTier
            self.sourceURI = sourceURI
            self.sampleHexPayload = sampleHexPayload
            self.isDraft = isDraft
            self.revision = revision
        }
    }

    /// 独自PID定義のローカル永続化境界です。
    private let repository: any CustomOBDPIDDefinitionRepository
    /// ローカル独自PIDの安全・範囲・数式・テキスト検証ポリシーです。
    private let validationPolicy: PIDDefinitionValidationPolicy
    /// 更新日時および削除墓石日時の生成処理です。
    private let now: @Sendable () -> Date
    /// 新規登録時のUUID生成処理です。
    private let makeUUID: @Sendable () -> UUID

    /// 独自PID管理ユースケースを生成します。
    ///
    /// 責務: 永続化境界・検証ポリシー・時刻/UUID生成器を注入してCRUD操作を初期化します。
    /// - Parameters:
    ///   - repository: 独自PID定義のローカル永続化境界。
    ///   - validationPolicy: ローカル独自PID契約バリデータ。
    ///   - now: 現在日時供給元。
    ///   - makeUUID: 新規独自PIDのUUID生成器。
    init(
        repository: any CustomOBDPIDDefinitionRepository,
        validationPolicy: PIDDefinitionValidationPolicy = .init(),
        now: @escaping @Sendable () -> Date = Date.init,
        makeUUID: @escaping @Sendable () -> UUID = UUID.init
    ) {
        self.repository = repository
        self.validationPolicy = validationPolicy
        self.now = now
        self.makeUUID = makeUUID
    }

    /// 指定アカウントに属する未削除の独自PID定義一覧を取得します。
    ///
    /// 責務: アカウント識別子を検証した上で、論理削除済みを除く全独自PID定義を返します。
    /// - Parameter accountIdentifier: 所有するAppleアカウント識別子。
    /// - Returns: 未削除の独自PID定義一覧。
    /// - Throws: `Error.emptyAccountIdentifier` または永続読込エラー。
    func activeDefinitions(for accountIdentifier: String) throws -> [CustomOBDPIDDefinition] {
        try requireNonEmptyAccountIdentifier(accountIdentifier)
        return try repository.activeDefinitions(for: accountIdentifier)
    }

    /// 指定アカウント・車両に対応する未削除の独自PID定義一覧を取得します。
    ///
    /// 責務: 車両専用および任意で全車両共通（`vehicleID == nil`）の独自PID定義一覧を返します。
    /// - Parameters:
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - vehicleID: 対象車両の識別子。
    ///   - includeShared: 全車両共通定義を含める場合は `true`。
    /// - Returns: 条件に一致する未削除の独自PID定義一覧。
    /// - Throws: `Error.emptyAccountIdentifier` または永続読込エラー。
    func activeDefinitions(
        for accountIdentifier: String,
        vehicleID: VehicleID,
        includeShared: Bool = true
    ) throws -> [CustomOBDPIDDefinition] {
        try requireNonEmptyAccountIdentifier(accountIdentifier)
        return try repository.activeDefinitions(
            for: accountIdentifier,
            vehicleID: vehicleID,
            includeShared: includeShared
        )
    }

    /// 指定IDの未削除独自PID定義を取得します。
    ///
    /// 責務: アカウント所有境界を検証した上で単一の独自PID定義を返します。
    /// - Parameters:
    ///   - id: 取得対象の独自PID UUID。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    /// - Returns: 一致する独自PID定義。存在しないか論理削除済みの場合は `nil`。
    /// - Throws: `Error.emptyAccountIdentifier` または永続読込エラー。
    func definition(id: UUID, for accountIdentifier: String) throws -> CustomOBDPIDDefinition? {
        try requireNonEmptyAccountIdentifier(accountIdentifier)
        return try repository.definition(id: id, for: accountIdentifier)
    }

    /// 新しいローカル独自PID定義（下書きまたは確定済み）を安全検証の上で登録します。
    ///
    /// 責務: `.experimental`・`.localCustom` 固定定義を構築して `validateCustomLocal` を通過した項目のみ保存します。
    /// - Parameters:
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - input: 登録する独自PID定義の入力値。
    /// - Returns: 検証・保存された独自PID定義。
    /// - Throws: `Error.emptyAccountIdentifier`、`PIDDefinitionValidationError`、または永続書込エラー。
    @discardableResult
    func create(
        accountIdentifier: String,
        input: DraftInput
    ) throws -> CustomOBDPIDDefinition {
        try requireNonEmptyAccountIdentifier(accountIdentifier)
        let customDefinition = try makeValidatedDefinition(
            id: makeUUID(),
            accountIdentifier: accountIdentifier,
            input: input,
            fallbackRevision: 1,
            communitySubmissionStatus: .notSubmitted,
            communityRecordName: nil
        )
        try repository.upsert(customDefinition)
        return customDefinition
    }

    /// 既存の未削除独自PID定義を安全検証の上で更新（編集・下書き保存/確定）します。
    ///
    /// 責務: 既存定義の存在とアカウント所有を確認し、`validateCustomLocal` 通過後に投稿状態を保持して更新保存します。
    /// - Parameters:
    ///   - id: 更新対象の独自PID UUID。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - input: 更新後の独自PID定義入力値。
    /// - Returns: 検証・更新された独自PID定義。
    /// - Throws: `Error.emptyAccountIdentifier`、`Error.definitionNotFound`、`PIDDefinitionValidationError`、または永続化エラー。
    @discardableResult
    func update(
        id: UUID,
        accountIdentifier: String,
        input: DraftInput
    ) throws -> CustomOBDPIDDefinition {
        try requireNonEmptyAccountIdentifier(accountIdentifier)
        guard let existing = try repository.definition(id: id, for: accountIdentifier) else {
            throw Error.definitionNotFound
        }
        let updatedDefinition = try makeValidatedDefinition(
            id: existing.id,
            accountIdentifier: accountIdentifier,
            input: input,
            fallbackRevision: existing.definition.revision,
            communitySubmissionStatus: existing.communitySubmissionStatus,
            communityRecordName: existing.communityRecordName
        )
        try repository.upsert(updatedDefinition)
        return updatedDefinition
    }

    /// 指定IDの下書き独自PIDを現在の内容のまま確定状態（`isDraft == false`）へ保存します。
    ///
    /// 責務: 既存定義の存在確認と `validateCustomLocal` 再検証を経て下書きを確定保存します。
    /// - Parameters:
    ///   - id: 確定対象の独自PID UUID。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    /// - Returns: 確定保存された独自PID定義。
    /// - Throws: `Error.emptyAccountIdentifier`、`Error.definitionNotFound`、`PIDDefinitionValidationError`、または永続化エラー。
    @discardableResult
    func finalizeDraft(id: UUID, for accountIdentifier: String) throws -> CustomOBDPIDDefinition {
        try requireNonEmptyAccountIdentifier(accountIdentifier)
        guard let existing = try repository.definition(id: id, for: accountIdentifier) else {
            throw Error.definitionNotFound
        }
        let finalized = CustomOBDPIDDefinition(
            id: existing.id,
            accountIdentifier: existing.accountIdentifier,
            vehicleID: existing.vehicleID,
            definition: existing.definition,
            displayName: existing.displayName,
            notes: existing.notes,
            sampleHexPayload: existing.sampleHexPayload,
            isDraft: false,
            communitySubmissionStatus: existing.communitySubmissionStatus,
            communityRecordName: existing.communityRecordName,
            updatedAt: now(),
            deletedAt: nil
        )
        try validationPolicy.validateCustomLocal(finalized)
        try repository.upsert(finalized)
        return finalized
    }

    /// 指定IDの独自PID定義を墓石論理削除し、関連未送信アウトボックスを整合キャンセルします。
    ///
    /// 責務: 所有定義の存在を確認した上で論理削除日時を記録します。
    /// - Parameters:
    ///   - id: 削除対象の独自PID UUID。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    /// - Throws: `Error.emptyAccountIdentifier`、`Error.definitionNotFound`、または永続書込エラー。
    func delete(id: UUID, for accountIdentifier: String) throws {
        try requireNonEmptyAccountIdentifier(accountIdentifier)
        guard try repository.definition(id: id, for: accountIdentifier) != nil else {
            throw Error.definitionNotFound
        }
        try repository.markDeleted(id: id, for: accountIdentifier, deletedAt: now())
    }

    /// アカウント識別子が空や空白のみでないことを検証します。
    ///
    /// 責務: 未サインインまたは空アカウントによる操作を境界入口で明示拒否します。
    private func requireNonEmptyAccountIdentifier(_ accountIdentifier: String) throws {
        let trimmed = accountIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw Error.emptyAccountIdentifier
        }
    }

    /// 入力値からローカル独自PID定義を構築し、`validateCustomLocal` で全契約を検証します。
    ///
    /// 責務: 固定 `nameKey`・予約 `sourceURI`・`.experimental`・`.localCustom` を設定し安全検証を適用します。
    private func makeValidatedDefinition(
        id: UUID,
        accountIdentifier: String,
        input: DraftInput,
        fallbackRevision: Int,
        communitySubmissionStatus: CommunitySubmissionStatus,
        communityRecordName: String?
    ) throws -> CustomOBDPIDDefinition {
        let obdDefinition = CustomOBDPIDDefinition.makeLocalOBDPIDDefinition(
            service: input.service,
            pid: input.pid,
            header: input.header,
            responseHeader: input.responseHeader,
            vehicleModelCode: input.vehicleModelCode,
            canonicalMetricKey: input.canonicalMetricKey,
            category: input.category,
            transmissionType: input.transmissionType,
            modelYearFrom: input.modelYearFrom,
            modelYearTo: input.modelYearTo,
            vinPrefix: input.vinPrefix,
            requiredByteCount: input.requiredByteCount,
            formula: input.formula,
            unit: input.unit,
            minimumValue: input.minimumValue,
            maximumValue: input.maximumValue,
            pollingTier: input.pollingTier,
            sourceURI: input.sourceURI,
            revision: input.revision ?? fallbackRevision
        )
        let customDefinition = CustomOBDPIDDefinition(
            id: id,
            accountIdentifier: accountIdentifier,
            vehicleID: input.vehicleID,
            definition: obdDefinition,
            displayName: input.displayName,
            notes: input.notes,
            sampleHexPayload: input.sampleHexPayload,
            isDraft: input.isDraft,
            communitySubmissionStatus: communitySubmissionStatus,
            communityRecordName: communityRecordName,
            updatedAt: now(),
            deletedAt: nil
        )
        try validationPolicy.validateCustomLocal(customDefinition)
        return customDefinition
    }
}
