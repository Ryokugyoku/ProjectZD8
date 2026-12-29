import Foundation

/// ユースケースがフリーズフレーム数値化後に組み立てる表示用 DTC スナップショットです。
nonisolated public struct DiagnosticTroubleCodeSnapshot: Equatable, Hashable, Codable, Sendable {
    /// スキャンを実行・完了した日時です。
    public let scannedAt: Date
    /// `ATDPN` 等から判別した接続プロトコル表記です（判別不能時は `nil`）。
    public let protocolLabel: String?
    /// 各 DTC サービス（03 / 07 / 0A）ごとの明示的な読取結果です。
    public let serviceOutcomes: [DiagnosticTroubleCodeKind: DiagnosticServiceReadOutcome]
    /// すべての正応答サービスから収集された故障コード一覧です。
    public let codes: [DiagnosticTroubleCode]
    /// 定義式で数値化された Service 02 フリーズフレーム集約です（未取得時は `nil`）。
    public let freezeFrame: FreezeFrameSnapshot?

    /// 表示用の DTC スナップショットを生成します。
    ///
    /// 責務: 各サービスの読取結果・故障コード一覧・数値化済みフリーズフレームを表示向け集約スナップショットとして保持します。
    /// - Parameters:
    ///   - scannedAt: スキャン完了日時。
    ///   - protocolLabel: 接続プロトコル表記（不明時は `nil`）。
    ///   - serviceOutcomes: サービス種別ごとの読取結果マップ。
    ///   - codes: 取得された全故障コード一覧。
    ///   - freezeFrame: 数値化済みフリーズフレーム（未取得時は `nil`）。
    public init(
        scannedAt: Date,
        protocolLabel: String? = nil,
        serviceOutcomes: [DiagnosticTroubleCodeKind: DiagnosticServiceReadOutcome],
        codes: [DiagnosticTroubleCode],
        freezeFrame: FreezeFrameSnapshot? = nil
    ) {
        self.scannedAt = scannedAt
        self.protocolLabel = protocolLabel
        self.serviceOutcomes = serviceOutcomes
        self.codes = codes
        self.freezeFrame = freezeFrame
    }
}
