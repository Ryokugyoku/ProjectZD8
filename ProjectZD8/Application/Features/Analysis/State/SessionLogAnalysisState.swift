import Foundation
import ZD8Domain

/// 保存済みセッションのPID時系列解析を画面へ公開する状態です。
struct SessionLogAnalysisState: Equatable {
    /// 解析読込の現在段階です。
    enum Phase: Equatable {
        /// セッション選択前または表示を閉じた状態です。
        case idle
        /// iCloudからRawログを取得するユーザー確認を待っています。
        case awaitingDownloadConfirmation
        /// iCloudからRawログを取得しています。
        case downloading
        /// RawログとPID定義を読込中です。
        case loading
        /// 時系列サンプルの生成が完了した状態です。
        case loaded
        /// 保存先または定義を読めなかった状態です。
        case failed
    }

    /// iCloud Rawログ取得前に表示する確認情報です。
    struct DownloadPrompt: Equatable {
        /// 取得対象のセッションIDです。
        let sessionID: ConnectionSessionID
        /// iCloudから取得するRaw Payloadの予定バイト数です。
        let byteCount: Int64

        /// 取得対象と予定容量を固定して確認情報を生成します。
        ///
        /// 責務: 1件のセッションIDと予定バイト数をRaw取得確認情報へ固定します。
        /// - Parameters:
        ///   - sessionID: 取得対象のセッションID。
        ///   - byteCount: iCloudから取得するRaw Payloadの予定バイト数。
        init(sessionID: ConnectionSessionID, byteCount: Int64) {
            self.sessionID = sessionID
            self.byteCount = byteCount
        }
    }

    /// 1件の時系列PID表示値です。
    nonisolated struct TimelineSample: Identifiable, Codable, Equatable, Sendable {
        /// セッション内のRawログ順序です。
        let sequence: Int64
        /// 応答を観測した実時間です。
        let observedAt: Date
        /// OBD Service番号です。
        let service: UInt8
        /// Service内PID（標準1バイトまたはUDS 2バイトDID）番号です。
        let pid: UInt16
        /// 送信先ECUを識別する11bit CANヘッダーです。標準PIDでは `nil` です。
        let header: UInt16?
        /// 受信フィルタに用いる11bit CANヘッダーです。未定義または未指定時は `nil` です。
        let responseHeader: UInt16?
        /// PID定義が提供する表示名キーです。
        let nameKey: String?
        /// 数式変換後の数値です。変換できない場合は `nil` です。
        let value: Double?
        /// 数値の単位です。
        let unit: String?
        /// 車種専用PIDの場合に表示する型式です。
        let vehicleModelCode: String?
        /// 数式を適用する前の応答データです。
        let payload: [UInt8]
        /// 数値化できなかった理由です。
        let decodingFailure: DecodingFailure?
        /// Rawログの単調時刻(ナノ秒)です。旧い行では `nil` です。
        let monotonicNanoseconds: UInt64?
        /// このサンプルの変換に適用した PID 定義の改訂番号です。
        let appliedDefinitionRevision: Int?
        /// このサンプルに適用した PID 定義の校正・検証状態です。
        let verificationStatus: OBDPIDVerificationStatus?
        /// このサンプルに適用した PID 定義の共通指標キーです。
        let canonicalMetricKey: String?
        /// このサンプルに適用した PID 定義の配信元区分です。
        let masterSource: OBDPIDMasterSource?
        /// このサンプルに適用した PID 定義のデータ元区分です。
        let originKind: OBDPIDOriginKind?
        /// 実験的 PID 検証表示用の生バイト列です（`.experimental` 時のみ保持してメモリ負荷を抑制します）。
        let rawPayload: [UInt8]?

        /// SwiftUIの行識別子です。
        var id: Int64 { sequence }
        /// 送信ヘッダーを含むOBD要求識別子です。
        var request: OBDPIDRequest { OBDPIDRequest(service: service, pid: pid, header: header) }

        /// 数値化不能なPIDの理由です。
        nonisolated enum DecodingFailure: String, Codable, Equatable, Sendable {
            /// 保存済み定義がありません。
            case missingDefinition
            /// 定義はありますが式が確認されていません。
            case unavailableFormula
            /// Payload長または数式評価が定義を満たしません。
            case invalidPayload
        }

        /// 解析済みPID値を生成します。
        ///
        /// 責務: 1件のRaw PID応答を表示に必要な変換結果と来歴へ固定します。
        /// - Parameters:
        ///   - sequence: セッション内の記録順序。
        ///   - observedAt: 応答観測時刻。
        ///   - service: OBD Service番号。
        ///   - pid: Service内PID番号（`0...65535`）。
        ///   - header: 送信先ECUヘッダー（標準PID時は `nil`）。
        ///   - nameKey: PID表示名キー。
        ///   - value: 数式変換後の値。
        ///   - unit: 数値単位。
        ///   - vehicleModelCode: 車種専用PIDの適用型式。
        ///   - payload: 元の応答データ。
        ///   - decodingFailure: 数値化不能理由。
        ///   - monotonicNanoseconds: Rawログの単調時刻。旧い行では `nil`。
        ///   - appliedDefinitionRevision: 適用したPID定義の改訂番号。
        ///   - verificationStatus: 適用したPID定義の検証状態。
        ///   - canonicalMetricKey: 適用したPID定義の共通指標キー。
        ///   - masterSource: 適用したPID定義の配信元区分。
        ///   - rawPayload: 実験的PID検証表示用の生バイト列。
        ///   - responseHeader: 適用したPID定義の受信11bit CANヘッダー。
        ///   - originKind: 適用したPID定義のデータ元区分。
        init(
            sequence: Int64,
            observedAt: Date,
            service: UInt8,
            pid: UInt16,
            header: UInt16? = nil,
            nameKey: String?,
            value: Double?,
            unit: String?,
            vehicleModelCode: String? = nil,
            payload: [UInt8],
            decodingFailure: DecodingFailure?,
            monotonicNanoseconds: UInt64? = nil,
            appliedDefinitionRevision: Int? = nil,
            verificationStatus: OBDPIDVerificationStatus? = nil,
            canonicalMetricKey: String? = nil,
            masterSource: OBDPIDMasterSource? = nil,
            rawPayload: [UInt8]? = nil,
            responseHeader: UInt16? = nil,
            originKind: OBDPIDOriginKind? = nil
        ) {
            self.sequence = sequence
            self.observedAt = observedAt
            self.service = service
            self.pid = pid
            self.header = header
            self.responseHeader = responseHeader
            self.nameKey = nameKey
            self.value = value
            self.unit = unit
            self.vehicleModelCode = vehicleModelCode
            self.payload = payload
            self.decodingFailure = decodingFailure
            self.monotonicNanoseconds = monotonicNanoseconds
            self.appliedDefinitionRevision = appliedDefinitionRevision
            self.verificationStatus = verificationStatus
            self.canonicalMetricKey = canonicalMetricKey
            self.masterSource = masterSource
            self.originKind = originKind
            self.rawPayload = rawPayload
        }
    }

    /// 現在の解析段階です。
    var phase: Phase = .idle
    /// 現在表示しているセッションIDです。
    var sessionID: ConnectionSessionID?
    /// ユーザー確認待ちのiCloud取得情報です。
    var downloadPrompt: DownloadPrompt?
    /// iCloud Asset取得率です。取得前は `nil` です。
    var downloadProgress: Double?
    /// セッション内の取得順序で昇順にしたPID時系列です。
    var timeline: [TimelineSample] = []
    /// 数式変換を完了した時系列サンプル件数です。
    var decodedSampleCount = 0
    /// 読込済みRawログの総件数です。Rawログ読込前は `nil` です。
    var totalSampleCount: Int?
    /// 数式変換できずRawのまま保持するサンプル件数です。
    var rawOnlySampleCount: Int { timeline.count - decodedSampleCount }
    /// 数値化済みサンプルをService/PID単位へまとめた折れ線系列です。
    var pidSeries: [SessionPIDSeries] = []
    /// 速度・回転数の滞在傾向と車速積算距離をまとめた走行サマリーです。
    var performanceSummary: SessionPerformanceSummary = .empty
    /// 取得できたPIDを車両部品・系統の観察目的へ結び付けた表示状態です。
    var componentInsights: [SessionComponentInsight] = []
    /// 近接時刻で対応付けられる代表PID組の散布図状態です。
    var relationships: [SessionPIDRelationship] = []
    /// 単一セッションに対する決定論的な5系統観察結果です。
    var observation: SessionTelemetryObservation?
    /// 単一セッションのデコードに適用した PID 定義リビジョン・採用ソースのインスペクター表示です。
    var appliedInspectorPresentation: AnalysisCalculationInspectorPresentation?
    /// オンデバイス AI サマリーの生成段階です。
    var narrativePhase: SessionAnalysisNarrativePhase = .idle
    /// 保存元または変換定義の読込失敗を示すキーです。
    var failureKey: String?

    /// iCloud Rawログ取得確認待ちの初期状態を構築します。
    ///
    /// 責務: 指定セッションの予定バイト数を保持した確認待ち状態を返します。
    /// - Parameter session: 確認対象の接続セッション概要。
    /// - Returns: `.awaitingDownloadConfirmation` の解析状態。
    static func awaitingDownloadConfirmation(for session: ConnectionSession) -> SessionLogAnalysisState {
        SessionLogAnalysisState(
            phase: .awaitingDownloadConfirmation,
            sessionID: session.id,
            downloadPrompt: DownloadPrompt(
                sessionID: session.id,
                byteCount: session.rawLogSummary.byteCount
            )
        )
    }

    /// 新しい解析読込開始のために状態を初期化します。
    ///
    /// 責務: 対象セッションIDと取得進捗有無だけを保持し、それ以外の解析結果を空へリセットします。
    /// - Parameters:
    ///   - sessionID: 読込対象のセッションID。
    ///   - downloadsRaw: CloudKit からのRaw取得進捗を伴う場合は `true`。
    mutating func resetForLoading(sessionID: ConnectionSessionID, downloadsRaw: Bool) {
        self = SessionLogAnalysisState(
            phase: downloadsRaw ? .downloading : .loading,
            sessionID: sessionID,
            downloadProgress: downloadsRaw ? 0 : nil
        )
    }

    /// Raw取得完了後に時系列デコード待機状態へ進めます。
    ///
    /// 責務: 取得確認情報と進捗を破棄し、段階を `.loading` へ移行します。
    mutating func markReadyForDecoding() {
        phase = .loading
        downloadPrompt = nil
        downloadProgress = nil
    }

    /// 構築済みの可視化スナップショットと決定論的観察結果を反映し、読込完了状態へ確定します。
    ///
    /// 責務: PID系列・走行サマリー・部品観察・相関一覧・5系統観察を一括反映して `.loaded` にします。
    /// - Parameters:
    ///   - visualization: バックグラウンドで集計された可視化スナップショット。
    ///   - observation: バックグラウンドで構築された決定論的5系統観察結果。
    mutating func apply(
        visualization: SessionLogVisualizationSnapshot,
        observation: SessionTelemetryObservation? = nil,
        appliedInspectorPresentation: AnalysisCalculationInspectorPresentation? = nil
    ) {
        pidSeries = visualization.series
        performanceSummary = visualization.performanceSummary
        componentInsights = visualization.componentInsights
        relationships = visualization.relationships
        self.observation = observation
        self.appliedInspectorPresentation = appliedInspectorPresentation
        phase = .loaded
    }

    /// 永続キャッシュから復元した単一セッション解析スナップショットを一括反映し、読込完了状態へ確定します。
    ///
    /// 責務: タイムライン・サンプル件数・可視化・5系統観察・適用定義インスペクターを欠損なく復元して `.loaded` にします。
    /// - Parameter snapshot: 永続キャッシュから復号された単一セッションスナップショット。
    mutating func applyCachedSnapshot(_ snapshot: SessionLogAnalysisCacheSnapshot) {
        downloadPrompt = nil
        downloadProgress = nil
        failureKey = nil
        timeline = snapshot.timeline
        decodedSampleCount = snapshot.decodedSampleCount
        totalSampleCount = snapshot.totalSampleCount
        apply(
            visualization: snapshot.visualization,
            observation: snapshot.observation,
            appliedInspectorPresentation: snapshot.appliedInspectorPresentation
        )
    }

    /// 時系列読込または復元失敗時の状態とエラーキーを設定します。
    ///
    /// 責務: 既存タイムラインの有無に応じて全失敗キーまたは途中失敗キーを選択し、`.failed` へ遷移させます。
    /// - Parameters:
    ///   - emptyKey: 1件も読み込めていない場合に使用するエラーキー。
    ///   - partialKey: 1件以上読み込んだ後に失敗した場合に使用するエラーキー。
    mutating func markFailed(emptyKey: String, partialKey: String) {
        phase = .failed
        failureKey = timeline.isEmpty ? emptyKey : partialKey
    }
}
