import Foundation

/// ライブ探索または生ログから収集された単一PIDの観測履歴です。
nonisolated public struct PIDDiscoveryObservation: Equatable, Codable, Sendable {
    /// OBD要求のService番号です。
    public let service: UInt8
    /// Service内のPIDまたはDID番号です。
    public let pid: UInt16
    /// 送信先ECUの11bit CANヘッダーです。標準機能アドレス時は `nil` です。
    public let header: UInt16?
    /// 応答を受信した11bit CANヘッダーです。未指定時は `nil` です。
    public let responseHeader: UInt16?
    /// 時系列順（古いものから新しいもの）に蓄積された応答ペイロードバイト列です。
    public let payloadHistory: [[UInt8]]
    /// 最終観測日時です。
    public let lastObservedAt: Date

    /// 探索観測履歴を生成します。
    ///
    /// 責務: 特定PIDへの時系列生バイト観測履歴を変化集計の入力値として保持します。
    /// - Parameters:
    ///   - service: OBD要求Service番号。
    ///   - pid: Service内PID番号。
    ///   - header: 送信11bit CANヘッダー。
    ///   - responseHeader: 受信11bit CANヘッダー。
    ///   - payloadHistory: 時系列順の生応答バイト列配列。
    ///   - lastObservedAt: 最終観測日時。
    public init(
        service: UInt8,
        pid: UInt16,
        header: UInt16? = nil,
        responseHeader: UInt16? = nil,
        payloadHistory: [[UInt8]],
        lastObservedAt: Date = Date()
    ) {
        self.service = service
        self.pid = pid
        self.header = header
        self.responseHeader = responseHeader
        self.payloadHistory = payloadHistory
        self.lastObservedAt = lastObservedAt
    }

    /// 送信ヘッダーを含むOBD要求識別子です。
    public var request: OBDPIDRequest {
        OBDPIDRequest(service: service, pid: pid, header: header)
    }
}

/// 変化統計およびサンプリング選択状態を付与したPID探索候補です。
nonisolated public struct PIDDiscoveryCandidate: Identifiable, Equatable, Hashable, Codable, Sendable {
    /// OBD要求のService番号です。
    public let service: UInt8
    /// Service内のPIDまたはDID番号です。
    public let pid: UInt16
    /// 送信先ECUの11bit CANヘッダーです。標準機能アドレス時は `nil` です。
    public let header: UInt16?
    /// 応答を受信した11bit CANヘッダーです。未指定時は `nil` です。
    public let responseHeader: UInt16?
    /// 観測履歴内に現れた異なるペイロード値の総数です。
    public let distinctValueCount: Int
    /// 時系列上で隣接サンプル間の値が変化した回数です。
    public let changeCount: Int
    /// 観測した総サンプル数です。
    public let sampleCount: Int
    /// 直近に観測された生応答バイト列です。
    public let latestHexPayload: [UInt8]
    /// 個別選択サンプリング対象として選択されているかどうかです。
    public let isSelectedForSampling: Bool
    /// 最終観測日時です。
    public let lastObservedAt: Date

    /// 候補の一意識別子（送信/受信ヘッダーを含む複合キー）です。
    public var id: String {
        let headerKey = header.map(Int.init) ?? -1
        let responseKey = responseHeader.map(Int.init) ?? -1
        return "s\(service)-p\(pid)-h\(headerKey)-rh\(responseKey)"
    }

    /// 探索候補を生成します。
    ///
    /// 責務: 変化集計結果・代表生バイト列・選択状態を1件の探索候補として不変保持します。
    /// - Parameters:
    ///   - service: OBD要求Service番号。
    ///   - pid: Service内PID番号。
    ///   - header: 送信11bit CANヘッダー。
    ///   - responseHeader: 受信11bit CANヘッダー。
    ///   - distinctValueCount: ユニーク値数。
    ///   - changeCount: 隣接サンプルの変化回数。
    ///   - sampleCount: 観測サンプル数。
    ///   - latestHexPayload: 最新生応答バイト列。
    ///   - isSelectedForSampling: 選択サンプリング対象フラグ。
    ///   - lastObservedAt: 最終観測日時。
    public init(
        service: UInt8,
        pid: UInt16,
        header: UInt16? = nil,
        responseHeader: UInt16? = nil,
        distinctValueCount: Int,
        changeCount: Int,
        sampleCount: Int,
        latestHexPayload: [UInt8],
        isSelectedForSampling: Bool = false,
        lastObservedAt: Date = Date()
    ) {
        self.service = service
        self.pid = pid
        self.header = header
        self.responseHeader = responseHeader
        self.distinctValueCount = distinctValueCount
        self.changeCount = changeCount
        self.sampleCount = sampleCount
        self.latestHexPayload = latestHexPayload
        self.isSelectedForSampling = isSelectedForSampling
        self.lastObservedAt = lastObservedAt
    }

    /// 複数種類の値が観測されており変化しているPIDかどうかです。
    public var hasChangedValues: Bool {
        distinctValueCount > 1
    }

    /// 送信ヘッダーを含むOBD要求識別子です。
    public var request: OBDPIDRequest {
        OBDPIDRequest(service: service, pid: pid, header: header)
    }

    /// 最新生応答バイト列の空白区切り大文字16進表記です。
    public var latestHexString: String {
        latestHexPayload.map { String(format: "%02X", $0) }.joined(separator: " ")
    }
}

/// 個別選択サンプリング対象として検証される1件のPID指定です。
nonisolated public struct PIDDiscoverySamplingTarget: Equatable, Hashable, Codable, Sendable {
    /// OBD要求のService番号（`0x01`, `0x21`, `0x22`）です。
    public let service: UInt8
    /// Service内のPID番号です。
    public let pid: UInt16
    /// 送信先ECUの11bit CANヘッダーです。標準機能アドレス（`0x01`）時は `nil` です。
    public let header: UInt16?
    /// 受信フィルタに用いる11bit CANヘッダーです。未指定時は `nil` です。
    public let responseHeader: UInt16?

    /// 選択サンプリング対象を生成します。
    ///
    /// 責務: ライブ探索のポーリング対象となる1件の要求パラメータを保持します。
    /// - Parameters:
    ///   - service: OBD要求Service番号。
    ///   - pid: Service内PID番号。
    ///   - header: 送信11bit CANヘッダー。
    ///   - responseHeader: 受信11bit CANヘッダー。
    public init(
        service: UInt8,
        pid: UInt16,
        header: UInt16? = nil,
        responseHeader: UInt16? = nil
    ) {
        self.service = service
        self.pid = pid
        self.header = header
        self.responseHeader = responseHeader
    }

    /// 送信ヘッダーを含むOBD要求識別子です。
    public var request: OBDPIDRequest {
        OBDPIDRequest(service: service, pid: pid, header: header)
    }

    /// 標準機能アドレス（`0x01` / `0x7DF`）で照会すべき対象かどうかです。
    public var isStandardFunctionalRequest: Bool {
        service == 0x01
    }
}

/// 安全検証とECU順序整列を完了した個別選択サンプリング実行計画です。
nonisolated public struct PIDDiscoverySamplingPlan: Equatable, Codable, Sendable {
    /// ECUヘッダー順に整列された検証済みサンプリング対象一覧です。
    public let targets: [PIDDiscoverySamplingTarget]

    /// サンプリング実行計画を生成します。
    ///
    /// 責務: 検証済みサンプリング対象列をイミュータブルな計画として固定します。
    /// - Parameter targets: 整列済みのサンプリング対象配列。
    public init(targets: [PIDDiscoverySamplingTarget]) {
        self.targets = targets
    }
}
