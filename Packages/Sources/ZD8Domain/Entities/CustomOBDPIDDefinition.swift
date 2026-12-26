import Foundation

/// ユーザーが端末内で作成・保存する独自OBD PID定義と下書き・投稿状態です。
nonisolated public struct CustomOBDPIDDefinition: Identifiable, Equatable, Codable, Sendable {
    /// 独自PIDエンティティの一意識別子です。
    public let id: UUID
    /// 所有するAppleアカウント識別子です。
    public let accountIdentifier: String
    /// 紐づく登録車両IDです。全車両共通または未割当の場合は `nil` です。
    public let vehicleID: VehicleID?
    /// 実通信・数式評価に使用するOBD PID定義です（`.experimental` かつ `.localCustom`）。
    public let definition: OBDPIDDefinition
    /// ユーザーが入力した表示名です（1〜64文字・制御文字禁止）。
    public let displayName: String
    /// 実車確認メモや補足説明です（0〜280文字・制御文字禁止）。
    public let notes: String
    /// 数式プレビューおよび投稿確認用の代表生応答バイト列です。
    public let sampleHexPayload: [UInt8]
    /// 編集中または未確定の下書き状態かどうかです。
    public let isDraft: Bool
    /// コミュニティ投稿の進行・審査状態です。
    public let communitySubmissionStatus: CommunitySubmissionStatus
    /// コミュニティ投稿後に紐づくCloudKit Public DBレコード名です。
    public let communityRecordName: String?
    /// 最終更新日時です。
    public let updatedAt: Date
    /// 墓石論理削除日時です。未削除の場合は `nil` です。
    public let deletedAt: Date?

    /// ローカル独自PIDが `OBDPIDDefinition.nameKey` に設定する固定安定キーです。
    public static let defaultLocalNameKey = "obd.pid.custom.local"
    /// ローカル独自PIDの未入力時既定 `sourceURI` です。
    public static let defaultLocalSourceURI = "projectzd8://custom-local"
    /// 表示名の最大文字数です。
    public static let maxDisplayNameLength = 64
    /// 補足メモの最大文字数です。
    public static let maxNotesLength = 280

    /// 端末内独自OBD PID定義を生成します。
    ///
    /// 責務: アカウント所有・車両紐付け・独自定義・下書き/投稿状態を不変値として保持します。
    /// - Parameters:
    ///   - id: 独自PIDの安定UUID。
    ///   - accountIdentifier: 所有アカウント識別子。
    ///   - vehicleID: 対象車両ID（共通/未割当時は `nil`）。
    ///   - definition: 内包するOBD PID定義。
    ///   - displayName: ユーザー設定の表示名。
    ///   - notes: 補足メモ。
    ///   - sampleHexPayload: 代表生応答バイト列。
    ///   - isDraft: 下書きフラグ。
    ///   - communitySubmissionStatus: コミュニティ投稿状態。
    ///   - communityRecordName: CloudKit上の投稿レコード名。
    ///   - updatedAt: 更新日時。
    ///   - deletedAt: 論理削除日時（未削除時は `nil`）。
    public init(
        id: UUID = UUID(),
        accountIdentifier: String,
        vehicleID: VehicleID? = nil,
        definition: OBDPIDDefinition,
        displayName: String,
        notes: String = "",
        sampleHexPayload: [UInt8] = [],
        isDraft: Bool = true,
        communitySubmissionStatus: CommunitySubmissionStatus = .notSubmitted,
        communityRecordName: String? = nil,
        updatedAt: Date = Date(),
        deletedAt: Date? = nil
    ) {
        self.id = id
        self.accountIdentifier = accountIdentifier
        self.vehicleID = vehicleID
        self.definition = definition
        self.displayName = displayName
        self.notes = notes
        self.sampleHexPayload = sampleHexPayload
        self.isDraft = isDraft
        self.communitySubmissionStatus = communitySubmissionStatus
        self.communityRecordName = communityRecordName
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }

    /// 論理削除済み（墓石状態）かどうかです。
    public var isDeleted: Bool {
        deletedAt != nil
    }

    /// 特定車両へ固定されない全車両共通/未割当定義かどうかです。
    public var isSharedAcrossVehicles: Bool {
        vehicleID == nil
    }

    /// 管理者承認により公式マスタへ昇格済みかどうかです。
    public var isPromotedToPublicMaster: Bool {
        communitySubmissionStatus == .approved
    }

    /// ローカル独自PID保存規約に沿った `OBDPIDDefinition` を構築します。
    ///
    /// 責務: 固定 `nameKey`・予約 `sourceURI`・`.experimental`・`.localCustom` を設定した安全なローカル定義を生成します。
    /// - Parameters:
    ///   - service: OBD要求Service番号。
    ///   - pid: Service内PID番号。
    ///   - header: 送信11bit CANヘッダー（標準要求時は `nil`）。
    ///   - responseHeader: 受信フィルタ11bit CANヘッダー。
    ///   - vehicleModelCode: 対象車両型式コード（標準要求時は `nil`）。
    ///   - canonicalMetricKey: 共通指標キー（任意）。
    ///   - category: 5系統カテゴリ（任意）。
    ///   - transmissionType: 対象トランスミッション区分。
    ///   - modelYearFrom: 適用開始年式。
    ///   - modelYearTo: 適用終了年式。
    ///   - vinPrefix: 適用VIN接頭辞。
    ///   - requiredByteCount: 数式評価に必要なバイト数。
    ///   - formula: 制限付き数式。
    ///   - unit: 計算結果の単位。
    ///   - minimumValue: 許容最小値。
    ///   - maximumValue: 許容最大値。
    ///   - pollingTier: ポーリング頻度階層。
    ///   - sourceURI: 一次資料URI（未指定時は既定予約URI）。
    ///   - revision: 定義改訂番号。
    /// - Returns: `.experimental` かつ `.localCustom` の `OBDPIDDefinition`。
    public static func makeLocalOBDPIDDefinition(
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
        requiredByteCount: Int?,
        formula: String?,
        unit: String,
        minimumValue: Double?,
        maximumValue: Double?,
        pollingTier: OBDPIDPollingTier = .normal,
        sourceURI: String? = nil,
        revision: Int = 1
    ) -> OBDPIDDefinition {
        let resolvedURI = sourceURI?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveSourceURI = (resolvedURI?.isEmpty == false ? resolvedURI : nil) ?? defaultLocalSourceURI
        return OBDPIDDefinition(
            service: service,
            pid: pid,
            header: header,
            responseHeader: responseHeader,
            vehicleModelCode: vehicleModelCode,
            canonicalMetricKey: canonicalMetricKey,
            category: category,
            transmissionType: transmissionType,
            modelYearFrom: modelYearFrom,
            modelYearTo: modelYearTo,
            vinPrefix: vinPrefix,
            nameKey: defaultLocalNameKey,
            requiredByteCount: requiredByteCount,
            formula: formula,
            unit: unit,
            minimumValue: minimumValue,
            maximumValue: maximumValue,
            priority: 1,
            pollingTier: pollingTier,
            verificationStatus: .experimental,
            isDeprecated: false,
            masterSource: .bundled,
            sourceURI: effectiveSourceURI,
            revision: revision,
            originKind: .localCustom
        )
    }
}
