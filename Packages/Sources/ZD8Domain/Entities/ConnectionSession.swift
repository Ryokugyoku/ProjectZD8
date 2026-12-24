import Foundation

/// HOME接続開始から通信終了までの1回の接続履歴です。
nonisolated public struct ConnectionSession: Identifiable, Equatable, Codable, Sendable {
    /// 履歴画面が表示するセッション状態です。
    public enum Status: Equatable, Sendable {
        /// 現在も接続と取得が継続しています。
        case connected
        /// ユーザー操作によって正常に終了しました。
        case completed
        /// 通信または処理上の理由で中断しました。
        case interrupted
    }

    /// セッションの安定識別子です。
    public let id: ConnectionSessionID
    /// セッションを所有するAppleアカウント識別子です。
    public let accountIdentifier: String
    /// HOMEで接続開始を押した日時です。
    public let startedAt: Date
    /// 終了が確定した日時です。
    public var endedAt: Date?
    /// 終了が確定した直接原因です。
    public var endReason: ConnectionSessionEndReason?
    /// 自動判別できない終了に対するユーザー確認結果です。
    public var stopReviewDecision: ConnectionSessionStopReviewDecision?
    /// 接続時点の登録車両表示情報です。
    public var vehicle: ConnectionSessionVehicle?
    /// 接続車両情報が最後に更新された日時です。後付け車両紐付け時の端末間競合解決に用います。
    public var vehicleUpdatedAt: Date?
    /// 車両未確定のまま記録したセッションが観測したVINです。
    ///
    /// 前後の空白を除いた非空文字列か `nil` だけを保持します。代入値は同じ規則で正規化します。
    /// このキーを持たない旧CloudKitメタデータは `nil` として復号します。
    public var observedVIN: String? {
        didSet {
            let normalized = Self.normalizedObservedVIN(observedVIN)
            if normalized != observedVIN {
                observedVIN = normalized
            }
        }
    }
    /// ログ取得を開始した端末の表示情報です。
    public var acquisitionDevice: ConnectionSessionAcquisitionDevice?
    /// セッション内で最初に取得できた累積走行距離です。
    public var startingOdometerKilometers: Double?
    /// セッション内で最後に取得できた累積走行距離です。
    public var endingOdometerKilometers: Double?
    /// 累積走行距離を車種専用PIDから取得した場合の型式です。
    public var distanceSourceModelCode: String?
    /// 未デコードRawログの件数と端末間保管状態です。
    public var rawLogSummary: ConnectionSessionRawLogSummary
    /// セッションの走行KPI（最高回転数・最高速度・最高油温・最高水温）と算出日時です。未集計時は `nil` です。
    public var drivingKPI: ConnectionSessionDrivingKPI?
    /// セッション終了後の実測取得レート・高負荷振り返り要約です（ローカル専用、未集計時は `nil`）。
    public var acquisitionLoadSummary: ConnectionSessionAcquisitionLoadSummary?
    /// 拡張PID（16bit DID または送信ヘッダー付き応答）を含む転送v3形式が必要なセッションかを示します。
    public var requiresExtendedPIDFormat: Bool

    /// 終了情報から履歴表示用の現在状態を返します。
    public var status: Status {
        guard let endReason else { return .connected }
        return endReason == .userDisconnected || stopReviewDecision == .userInitiated
            ? .completed
            : .interrupted
    }

    /// ユーザー操作の可能性があるため確認を提示できる終了かを示します。
    public var needsStopReview: Bool {
        guard stopReviewDecision == nil else { return false }
        return endReason == .vehicleNoResponse || endReason == .connectionLost
    }

    /// セッション中の累積走行距離差分です。
    public var recordedDistanceKilometers: Double? {
        guard let startingOdometerKilometers, let endingOdometerKilometers,
              startingOdometerKilometers.isFinite, endingOdometerKilometers.isFinite,
              startingOdometerKilometers >= 0, endingOdometerKilometers >= startingOdometerKilometers else {
            return nil
        }
        return endingOdometerKilometers - startingOdometerKilometers
    }

    /// セッションの所有者と開始時刻を固定して生成します。
    ///
    /// 責務: 1回のHOME接続開始を未終了の接続セッションへ変換します。
    /// - Parameters:
    ///   - id: セッションへ割り当てる安定識別子。
    ///   - accountIdentifier: セッションを所有するAppleアカウント識別子。
    ///   - startedAt: HOMEで接続開始を押した日時。
    ///   - vehicle: 開始時点で確定済みの場合に保持する車両情報。
    ///   - acquisitionDevice: ログ取得を開始した端末の表示情報。
    ///   - observedVIN: 車両未確定のまま観測したVIN。前後の空白を除き、空なら `nil` として保持します。
    ///   - vehicleUpdatedAt: 接続車両情報の最終更新日時。後付け紐付け時以外は `nil`。
    ///   - drivingKPI: 集計済みの走行KPI。未集計時は `nil`。
    ///   - acquisitionLoadSummary: セッション終了後の実測取得負荷要約。未集計時は `nil`。
    ///   - requiresExtendedPIDFormat: 拡張PID用v3転送形式が必要かどうか。
    public init(
        id: ConnectionSessionID = ConnectionSessionID(),
        accountIdentifier: String,
        startedAt: Date = Date(),
        vehicle: ConnectionSessionVehicle? = nil,
        acquisitionDevice: ConnectionSessionAcquisitionDevice? = nil,
        observedVIN: String? = nil,
        vehicleUpdatedAt: Date? = nil,
        drivingKPI: ConnectionSessionDrivingKPI? = nil,
        acquisitionLoadSummary: ConnectionSessionAcquisitionLoadSummary? = nil,
        requiresExtendedPIDFormat: Bool = false
    ) {
        self.id = id
        self.accountIdentifier = accountIdentifier
        self.startedAt = startedAt
        endedAt = nil
        endReason = nil
        stopReviewDecision = nil
        self.vehicle = vehicle
        self.vehicleUpdatedAt = vehicleUpdatedAt
        self.observedVIN = Self.normalizedObservedVIN(observedVIN)
        self.acquisitionDevice = acquisitionDevice
        startingOdometerKilometers = nil
        endingOdometerKilometers = nil
        distanceSourceModelCode = nil
        rawLogSummary = .empty
        self.drivingKPI = drivingKPI
        self.acquisitionLoadSummary = acquisitionLoadSummary
        self.requiresExtendedPIDFormat = requiresExtendedPIDFormat
    }

    /// 符号化キーです。合成Codableと同じキー名を明示し、既存の符号化形式を維持します。
    private enum CodingKeys: String, CodingKey {
        /// セッションの安定識別子のキーです。
        case id
        /// 所有するAppleアカウント識別子のキーです。
        case accountIdentifier
        /// 接続開始日時のキーです。
        case startedAt
        /// 終了確定日時のキーです。
        case endedAt
        /// 終了原因のキーです。
        case endReason
        /// 終了に対するユーザー確認結果のキーです。
        case stopReviewDecision
        /// 接続時点の登録車両表示情報のキーです。
        case vehicle
        /// 接続車両情報の最終更新日時のキーです。旧データには存在しません。
        case vehicleUpdatedAt
        /// 車両未割当のまま観測したVINのキーです。旧データには存在しません。
        case observedVIN
        /// ログ取得端末の表示情報のキーです。
        case acquisitionDevice
        /// 最初に取得した累積走行距離のキーです。
        case startingOdometerKilometers
        /// 最後に取得した累積走行距離のキーです。
        case endingOdometerKilometers
        /// 累積走行距離の取得元型式のキーです。
        case distanceSourceModelCode
        /// 未デコードRawログの件数と保管状態のキーです。
        case rawLogSummary
        /// 走行KPI（最高回転数・最高速度・最高油温・最高水温・算出日時）のキーです。旧データには存在しません。
        case drivingKPI
        /// 実測取得レート・高負荷振り返り要約のキーです。旧データには存在しません。
        case acquisitionLoadSummary
        /// 拡張PID転送形式v3要否フラグのキーです。旧データには存在しません。
        case requiresExtendedPIDFormat
    }

    /// 符号化済みセッションを復号し、観測VINと拡張PIDフラグを正規化・補完します。
    ///
    /// 責務: 合成Codableと同じキーで復号し、観測VINを正規化・旧データの `requiresExtendedPIDFormat` 欠落時は `false` として補完します。
    /// - Parameter decoder: 復号元のdecoder。`observedVIN` や `requiresExtendedPIDFormat` が無い旧データはそれぞれ `nil` / `false` として扱います。
    /// - Throws: 必須キー欠落または値の型不一致の場合の `DecodingError`。
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(ConnectionSessionID.self, forKey: .id)
        accountIdentifier = try container.decode(String.self, forKey: .accountIdentifier)
        startedAt = try container.decode(Date.self, forKey: .startedAt)
        endedAt = try container.decodeIfPresent(Date.self, forKey: .endedAt)
        endReason = try container.decodeIfPresent(ConnectionSessionEndReason.self, forKey: .endReason)
        stopReviewDecision = try container.decodeIfPresent(ConnectionSessionStopReviewDecision.self, forKey: .stopReviewDecision)
        vehicle = try container.decodeIfPresent(ConnectionSessionVehicle.self, forKey: .vehicle)
        vehicleUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .vehicleUpdatedAt)
        observedVIN = Self.normalizedObservedVIN(try container.decodeIfPresent(String.self, forKey: .observedVIN))
        acquisitionDevice = try container.decodeIfPresent(ConnectionSessionAcquisitionDevice.self, forKey: .acquisitionDevice)
        startingOdometerKilometers = try container.decodeIfPresent(Double.self, forKey: .startingOdometerKilometers)
        endingOdometerKilometers = try container.decodeIfPresent(Double.self, forKey: .endingOdometerKilometers)
        distanceSourceModelCode = try container.decodeIfPresent(String.self, forKey: .distanceSourceModelCode)
        rawLogSummary = try container.decode(ConnectionSessionRawLogSummary.self, forKey: .rawLogSummary)
        drivingKPI = try container.decodeIfPresent(ConnectionSessionDrivingKPI.self, forKey: .drivingKPI)
        acquisitionLoadSummary = try container.decodeIfPresent(
            ConnectionSessionAcquisitionLoadSummary.self,
            forKey: .acquisitionLoadSummary
        )
        requiresExtendedPIDFormat = try container.decodeIfPresent(Bool.self, forKey: .requiresExtendedPIDFormat) ?? false
    }

    /// セッションを符号化します。`requiresExtendedPIDFormat == false` 時はキーを省略して旧形式との互換性を保ちます。
    ///
    /// 責務: 既定値 `false` の拡張フラグキーを省略し、既存テストおよび旧形式JSONとの構造互換性を維持します。
    /// - Parameter encoder: 符号化先のencoder。
    /// - Throws: 符号化に失敗した場合の `EncodingError`。
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(accountIdentifier, forKey: .accountIdentifier)
        try container.encode(startedAt, forKey: .startedAt)
        try container.encodeIfPresent(endedAt, forKey: .endedAt)
        try container.encodeIfPresent(endReason, forKey: .endReason)
        try container.encodeIfPresent(stopReviewDecision, forKey: .stopReviewDecision)
        try container.encodeIfPresent(vehicle, forKey: .vehicle)
        try container.encodeIfPresent(vehicleUpdatedAt, forKey: .vehicleUpdatedAt)
        try container.encodeIfPresent(observedVIN, forKey: .observedVIN)
        try container.encodeIfPresent(acquisitionDevice, forKey: .acquisitionDevice)
        try container.encodeIfPresent(startingOdometerKilometers, forKey: .startingOdometerKilometers)
        try container.encodeIfPresent(endingOdometerKilometers, forKey: .endingOdometerKilometers)
        try container.encodeIfPresent(distanceSourceModelCode, forKey: .distanceSourceModelCode)
        try container.encode(rawLogSummary, forKey: .rawLogSummary)
        try container.encodeIfPresent(drivingKPI, forKey: .drivingKPI)
        try container.encodeIfPresent(acquisitionLoadSummary, forKey: .acquisitionLoadSummary)
        if requiresExtendedPIDFormat {
            try container.encode(true, forKey: .requiresExtendedPIDFormat)
        }
    }

    /// 観測VINを保存可能な正規形へ変換します。
    ///
    /// 責務: 任意のVIN文字列を前後の空白を除いた非空文字列か `nil` へ変換します。
    ///
    /// 除く文字は `CharacterSet.whitespacesAndNewlines` 全体です。DBのCHECKが拒否するのはそのうち
    /// 半角スペース、タブ、LF、CR、垂直タブ、改ページだけで、NBSP・NEL・U+2028・全角スペース等はこの正規化だけで除きます。
    /// - Parameter vin: 正規化する観測VIN。
    /// - Returns: 前後の空白と改行を除いた非空文字列。入力が `nil` または空白だけの場合は `nil`。
    public static func normalizedObservedVIN(_ vin: String?) -> String? {
        guard let trimmed = vin?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
