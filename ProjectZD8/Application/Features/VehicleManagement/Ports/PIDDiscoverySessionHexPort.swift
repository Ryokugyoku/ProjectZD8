import Foundation
import ZD8Domain

/// 過去セッションの生ログHex抽出処理で明示的に通知する所有権・入力エラーです。
nonisolated enum PIDDiscoverySessionHexError: Error, Equatable, Sendable {
    /// アカウント識別子が空のため抽出を実行できません。
    case emptyAccountIdentifier
    /// 指定セッションが存在しないか、現在サインイン中アカウントの所有ではありません。
    case unauthorizedOrMissingSession
}

/// 過去セッションのRawログから抽出した実験的または未定義PIDの集約生Hexエントリです。
nonisolated struct PIDDiscoverySessionRawHexEntry: Identifiable, Equatable, Hashable, Sendable {
    /// OBD要求のService番号です。
    let service: UInt8
    /// Service内のPIDまたはDID番号です。
    let pid: UInt16
    /// 送信先ECUを識別する11bit CANヘッダーです。標準機能アドレス時は `nil` です。
    let header: UInt16?
    /// 車両一致定義から照合復元した受信11bit CANヘッダーです。未定義時は `nil` です。
    let responseHeader: UInt16?
    /// セッション内で観測された異なる応答値の数です。
    let distinctValueCount: Int
    /// 時系列上で隣接サンプル間の値が変化した回数です。
    let changeCount: Int
    /// 観測された総サンプル数です。
    let sampleCount: Int
    /// 直近に観測された生応答バイト列です。
    let latestHexPayload: [UInt8]
    /// `obd_pid_definitions` に既存定義（`.experimental`）が存在する場合は `true`、未定義応答（`missingDefinition`）は `false` です。
    let hasExistingDefinition: Bool
    /// 照合した定義のデータ元区分です。未定義応答時は `nil` です。
    let originKind: OBDPIDOriginKind?
    /// `obd_pid_definitions` に既存定義がある場合の表示名キーです。
    let existingNameKey: String?
    /// セッション内で当該PIDを最後に観測した日時です。
    let lastObservedAt: Date

    /// 候補表示および詳細識別用の一意識別子（送信/受信ヘッダーを含む複合キー）です。
    var id: String {
        let headerKey = header.map(Int.init) ?? -1
        let responseKey = responseHeader.map(Int.init) ?? -1
        return "s\(service)-p\(pid)-h\(headerKey)-rh\(responseKey)"
    }

    /// 送信ヘッダーを含むOBD要求識別子です。
    var request: OBDPIDRequest {
        OBDPIDRequest(service: service, pid: pid, header: header)
    }

    /// 最新生応答バイト列の空白区切り大文字16進表記です。
    var latestHexString: String {
        latestHexPayload.map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    /// `obd_pid_definitions` に定義が存在しない未定義応答かどうかです。
    var isUnregistered: Bool {
        !hasExistingDefinition
    }

    /// 生Hex抽出エントリを生成します。
    ///
    /// 責務: 過去セッションから抽出したPID別の変化統計・最新Hexバイト列・定義有無を不変保持します。
    /// - Parameters:
    ///   - service: OBD要求Service番号。
    ///   - pid: Service内PID番号。
    ///   - header: 送信11bit CANヘッダー。
    ///   - responseHeader: 照合復元した受信11bit CANヘッダー。
    ///   - distinctValueCount: ユニーク応答値数。
    ///   - changeCount: 隣接サンプルの変化回数。
    ///   - sampleCount: 観測サンプル総数。
    ///   - latestHexPayload: 最新生応答バイト列。
    ///   - hasExistingDefinition: `obd_pid_definitions` に既存定義が存在するかどうか。
    ///   - originKind: 照合定義のデータ元区分。
    ///   - existingNameKey: 既存定義の表示名キー。
    ///   - lastObservedAt: 最終観測日時。
    init(
        service: UInt8,
        pid: UInt16,
        header: UInt16? = nil,
        responseHeader: UInt16? = nil,
        distinctValueCount: Int,
        changeCount: Int,
        sampleCount: Int,
        latestHexPayload: [UInt8],
        hasExistingDefinition: Bool,
        originKind: OBDPIDOriginKind? = nil,
        existingNameKey: String? = nil,
        lastObservedAt: Date
    ) {
        self.service = service
        self.pid = pid
        self.header = header
        self.responseHeader = responseHeader
        self.distinctValueCount = distinctValueCount
        self.changeCount = changeCount
        self.sampleCount = sampleCount
        self.latestHexPayload = latestHexPayload
        self.hasExistingDefinition = hasExistingDefinition
        self.originKind = originKind
        self.existingNameKey = existingNameKey
        self.lastObservedAt = lastObservedAt
    }

    /// 探索画面・数式エディタで共通利用できる `PIDDiscoveryCandidate` へ変換します。
    ///
    /// 責務: 過去セッション抽出結果をライブ探索候補と同一のドメイン表現へ射影します。
    /// - Parameter isSelectedForSampling: 個別選択サンプリング対象として扱う場合は `true`。
    /// - Returns: 変換された `PIDDiscoveryCandidate`。
    func makeDiscoveryCandidate(isSelectedForSampling: Bool = false) -> PIDDiscoveryCandidate {
        PIDDiscoveryCandidate(
            service: service,
            pid: pid,
            header: header,
            responseHeader: responseHeader,
            distinctValueCount: distinctValueCount,
            changeCount: changeCount,
            sampleCount: sampleCount,
            latestHexPayload: latestHexPayload,
            isSelectedForSampling: isSelectedForSampling,
            lastObservedAt: lastObservedAt
        )
    }
}

/// `VehicleManagement` から `Analysis` 側の具象UseCaseへ依存せず、過去セッションの実験的・未定義Raw Hexを抽出する狭いポートです。
@MainActor
protocol PIDDiscoverySessionHexPort: Sendable {
    /// 指定セッションのRawログから実験的PIDおよび未定義応答の生Hex一覧を抽出します。
    ///
    /// 責務: アカウント所有権を事前検証した上で、`verified` 定義を除く未定義/実験的応答の集約生Hexを返します。
    /// - Parameters:
    ///   - sessionID: 抽出対象の接続セッションID。
    ///   - accountIdentifier: 現在サインイン中のAppleアカウント識別子。
    ///   - vehicleModelCode: 呼び出し元が把握している車両型式コード（未指定時は `nil`）。
    /// - Returns: 変化回数・ユニーク数降順で整列された生Hex抽出エントリ一覧。
    /// - Throws: 非所有・不在・空アカウント時は `PIDDiscoverySessionHexError`、その他読込失敗・取消時エラー。
    func extractExperimentalRawHex(
        sessionID: ConnectionSessionID,
        accountIdentifier: String,
        vehicleModelCode: String?
    ) async throws -> [PIDDiscoverySessionRawHexEntry]
}

@MainActor
extension PIDDiscoverySessionHexPort {
    /// 型式コード指定を省略して過去セッションの生Hex一覧を抽出します。
    ///
    /// 責務: セッションとアカウント情報のみの呼び出し元を3引数契約へ委譲します。
    /// - Parameters:
    ///   - sessionID: 抽出対象の接続セッションID。
    ///   - accountIdentifier: 現在サインイン中のAppleアカウント識別子。
    /// - Returns: 変化回数・ユニーク数降順で整列された生Hex抽出エントリ一覧。
    /// - Throws: `PIDDiscoverySessionHexError` または保存先読込エラー。
    func extractExperimentalRawHex(
        sessionID: ConnectionSessionID,
        accountIdentifier: String
    ) async throws -> [PIDDiscoverySessionRawHexEntry] {
        try await extractExperimentalRawHex(
            sessionID: sessionID,
            accountIdentifier: accountIdentifier,
            vehicleModelCode: nil
        )
    }
}
