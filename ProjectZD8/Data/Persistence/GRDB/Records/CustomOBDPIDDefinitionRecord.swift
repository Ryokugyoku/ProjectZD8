import Foundation
import GRDB
import ZD8Domain

/// `custom_obd_pid_definitions` テーブルとDomain独自PID定義を相互変換するレコードです。
nonisolated struct CustomOBDPIDDefinitionRecord: Codable, FetchableRecord, PersistableRecord {
    /// 永続化先テーブル名です。
    static let databaseTableName = "custom_obd_pid_definitions"

    /// 独自PIDエンティティの一意識別子（小文字UUID文字列）です。
    let id: String
    /// 所有するAppleアカウント識別子です。
    let accountIdentifier: String
    /// 紐づく登録車両ID文字列（全車両共通または未割当時は `nil`）です。
    let vehicleID: String?
    /// 8列正規化キーから導出される参照用定義キーです。
    let definitionKey: String
    /// OBD Service番号（`1`, `33`, `34`）です。
    let service: Int
    /// Service内PID番号です。
    let pid: Int
    /// 送信先11bit CANヘッダーです。
    let header: Int?
    /// 複合索引・整合検証用の送信ヘッダー整数です（未指定時は `-1`）。
    let headerKey: Int
    /// 受信フィルタ用11bit CANヘッダーです。
    let responseHeader: Int?
    /// 複合索引・整合検証用の受信ヘッダー整数です（未指定時は `-1`）。
    let responseHeaderKey: Int
    /// 対象車両型式コードです。
    let vehicleModelCode: String?
    /// 同義指標統合用の共通指標キーです。
    let canonicalMetricKey: String?
    /// 明示5系統カテゴリ文字列です。
    let category: String?
    /// 対象トランスミッション区分です。
    let transmissionType: String
    /// 対象モデル年式下限です。
    let modelYearFrom: Int?
    /// 対象モデル年式上限です。
    let modelYearTo: Int?
    /// 対象VIN接頭辞です。
    let vinPrefix: String?
    /// ユーザー設定の表示名です。
    let displayName: String
    /// 実車確認メモ・補足説明です。
    let notes: String
    /// 変換に必要な応答バイト数です。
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
    let pollingTier: String
    /// データ元区分（`localCustom` 固定）です。
    let originKind: String
    /// 定義根拠のURI文字列です。
    let sourceURI: String
    /// 定義改訂番号です。
    let revision: Int
    /// 代表生応答バイト列のBLOBデータです。
    let sampleHexPayload: Data
    /// 下書きフラグです。
    let isDraft: Bool
    /// コミュニティ投稿の進行・審査状態です。
    let communitySubmissionStatus: String
    /// CloudKit Public DB上の投稿レコード名です。
    let communityRecordName: String?
    /// 最終更新日時です。
    let updatedAt: Date
    /// 墓石論理削除日時です。
    let deletedAt: Date?

    /// Domain独自PID定義から永続化レコードを生成します。
    ///
    /// 責務: 1件の `CustomOBDPIDDefinition` を全制約付きSQLite行型へ損失なく写像します。
    /// - Parameter customDefinition: 永続化する独自PID定義。
    init(customDefinition: CustomOBDPIDDefinition) {
        let definition = customDefinition.definition
        id = customDefinition.id.uuidString.lowercased()
        accountIdentifier = customDefinition.accountIdentifier
        vehicleID = customDefinition.vehicleID?.rawValue.uuidString.lowercased()
        definitionKey = definition.definitionKey
        service = Int(definition.service)
        pid = Int(definition.pid)
        let resolvedHeader = definition.header.map(Int.init)
        let resolvedResponseHeader = definition.responseHeader.map(Int.init)
        header = resolvedHeader
        headerKey = resolvedHeader ?? -1
        responseHeader = resolvedResponseHeader
        responseHeaderKey = resolvedResponseHeader ?? -1
        vehicleModelCode = definition.vehicleModelCode
        canonicalMetricKey = definition.canonicalMetricKey
        category = definition.category?.rawValue
        transmissionType = definition.transmissionType.rawValue
        modelYearFrom = definition.modelYearFrom
        modelYearTo = definition.modelYearTo
        vinPrefix = definition.vinPrefix
        displayName = customDefinition.displayName
        notes = customDefinition.notes
        requiredByteCount = definition.requiredByteCount
        formula = definition.formula
        unit = definition.unit
        minimumValue = definition.minimumValue
        maximumValue = definition.maximumValue
        pollingTier = definition.pollingTier.rawValue
        originKind = definition.originKind.rawValue
        sourceURI = definition.sourceURI
        revision = definition.revision
        sampleHexPayload = Data(customDefinition.sampleHexPayload)
        isDraft = customDefinition.isDraft
        communitySubmissionStatus = customDefinition.communitySubmissionStatus.rawValue
        communityRecordName = customDefinition.communityRecordName
        updatedAt = customDefinition.updatedAt
        deletedAt = customDefinition.deletedAt
    }

    /// レコードをDomain独自PID定義へ変換します。
    ///
    /// 責務: UUID、Service別PID範囲、11bit CANヘッダー整合、`.localCustom` 不変条件を検証してDomain型へ復元します。
    /// - Returns: 全識別子・列挙値が有効な場合の `CustomOBDPIDDefinition`。不正時は `nil`。
    func makeDomainDefinition() -> CustomOBDPIDDefinition? {
        guard let decodedID = UUID(uuidString: id),
              !accountIdentifier.isEmpty,
              let decodedVehicleID = decodeOptionalVehicleID(vehicleID),
              let decodedDefinition = buildLocalOBDPIDDefinition(),
              let decodedStatus = CommunitySubmissionStatus(rawValue: communitySubmissionStatus) else {
            return nil
        }
        return CustomOBDPIDDefinition(
            id: decodedID,
            accountIdentifier: accountIdentifier,
            vehicleID: decodedVehicleID,
            definition: decodedDefinition,
            displayName: displayName,
            notes: notes,
            sampleHexPayload: Array(sampleHexPayload),
            isDraft: isDraft,
            communitySubmissionStatus: decodedStatus,
            communityRecordName: communityRecordName,
            updatedAt: updatedAt,
            deletedAt: deletedAt
        )
    }

    /// 保存済み列から内包 `OBDPIDDefinition`（`.experimental` かつ `.localCustom`）を検証構築します。
    ///
    /// 責務: ServiceごとのPID範囲・11bitヘッダー・列挙値を検証し安全なローカルPID定義を組み立てます。
    /// - Returns: 全条件が妥当な場合の `OBDPIDDefinition`。範囲外または不正値時は `nil`。
    private func buildLocalOBDPIDDefinition() -> OBDPIDDefinition? {
        guard let target = decodeServiceAndPID(),
              let decodedHeader = Self.decodeCANHeader(header, key: headerKey),
              let decodedResponseHeader = Self.decodeCANHeader(responseHeader, key: responseHeaderKey),
              let attributes = decodeLocalAttributes() else {
            return nil
        }
        return OBDPIDDefinition(
            service: target.service,
            pid: target.pid,
            header: decodedHeader,
            responseHeader: decodedResponseHeader,
            vehicleModelCode: vehicleModelCode,
            canonicalMetricKey: canonicalMetricKey,
            category: category.flatMap(OBDPIDCategory.init(rawValue:)),
            transmissionType: attributes.transmission,
            modelYearFrom: modelYearFrom,
            modelYearTo: modelYearTo,
            vinPrefix: vinPrefix,
            nameKey: CustomOBDPIDDefinition.defaultLocalNameKey,
            requiredByteCount: requiredByteCount,
            formula: formula,
            unit: unit,
            minimumValue: minimumValue,
            maximumValue: maximumValue,
            priority: 1,
            pollingTier: attributes.pollingTier,
            verificationStatus: .experimental,
            isDeprecated: false,
            masterSource: .bundled,
            sourceURI: sourceURI,
            revision: revision,
            originKind: .localCustom
        )
    }

    /// 読取専用Service番号およびService別PIDバイト幅制約（`0x01`/`0x21` は `<= 0xFF`）を復号します。
    ///
    /// 責務: `service` と `pid` の型変換およびC-4範囲整合を検査します。
    /// - Returns: 有効な `(service, pid)` 組。範囲外時は `nil`。
    private func decodeServiceAndPID() -> (service: UInt8, pid: UInt16)? {
        guard let decodedService = UInt8(exactly: service),
              PIDDefinitionValidationPolicy.allowedReadOnlyServices.contains(decodedService),
              let decodedPID = UInt16(exactly: pid) else {
            return nil
        }
        let isWithinRange = decodedService == 0x22 || decodedPID <= 0xFF
        return isWithinRange ? (decodedService, decodedPID) : nil
    }

    /// ローカル独自PIDの列挙属性と `revision` および `.localCustom` 制約を検証します。
    ///
    /// 責務: トランスミッション・ポーリング階層・由来区分・改訂番号の整合性を検査します。
    /// - Returns: 妥当な列挙属性の組。不正時は `nil`。
    private func decodeLocalAttributes() -> (
        transmission: OBDPIDTransmissionFilter,
        pollingTier: OBDPIDPollingTier
    )? {
        guard let transmission = OBDPIDTransmissionFilter(rawValue: transmissionType),
              let pollingTier = OBDPIDPollingTier(rawValue: pollingTier),
              OBDPIDOriginKind(rawValue: originKind) == .localCustom,
              revision >= 1 else {
            return nil
        }
        return (transmission, pollingTier)
    }

    /// 任意車両ID文字列を検証付きで復元します。
    ///
    /// 責務: `nil` は `.some(nil)`、有効UUID文字列は `.some(VehicleID)`、不正文字列は `nil` とします。
    /// - Parameter rawVehicleID: 保存された任意車両ID文字列。
    /// - Returns: 復号結果。不正UUID文字列の場合は `nil`。
    private func decodeOptionalVehicleID(_ rawVehicleID: String?) -> VehicleID?? {
        guard let rawVehicleID else { return .some(nil) }
        guard let uuid = UUID(uuidString: rawVehicleID) else { return nil }
        return .some(VehicleID(rawValue: uuid))
    }

    /// 保存済み任意CANヘッダーと正規化キーの整合性を検証して復号します。
    ///
    /// 責務: `NULL` と `-1` の一致および `0...0x7FF` 範囲を検査します。
    /// - Parameters:
    ///   - rawHeader: 保存されたヘッダー値。
    ///   - key: 正規化キー整数。
    /// - Returns: 整合済みヘッダー。不正時は `nil`。
    private static func decodeCANHeader(_ rawHeader: Int?, key: Int) -> UInt16?? {
        guard let rawHeader else { return key == -1 ? .some(nil) : nil }
        guard key == rawHeader, let value = UInt16(exactly: rawHeader), value <= 0x7FF else { return nil }
        return .some(value)
    }
}
