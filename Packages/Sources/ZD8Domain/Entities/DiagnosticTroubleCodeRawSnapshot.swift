import Foundation

/// `OBDDiagnosticTroubleCodePort` が返す数値化前の DTC 読取生スナップショットです。
nonisolated public struct DiagnosticTroubleCodeRawSnapshot: Equatable, Hashable, Codable, Sendable {
    /// スキャンを実行・完了した日時です。
    public let scannedAt: Date
    /// `ATDPN` 等から判別した接続プロトコル表記です（判別不能時は `nil`）。
    public let protocolLabel: String?
    /// 各 DTC サービス（03 / 07 / 0A）ごとの明示的な読取結果です。
    public let serviceOutcomes: [DiagnosticTroubleCodeKind: DiagnosticServiceReadOutcome]
    /// すべての正応答サービスから収集された故障コード一覧です。
    public let codes: [DiagnosticTroubleCode]
    /// DTC 検出時に取得した Service 02 の生バイトスナップショットです（未取得時は `nil`）。
    public let rawFreezeFrame: FreezeFrameRawSnapshot?

    /// 生の DTC スナップショットを生成します。
    ///
    /// 責務: アダプター層が取得した各サービスの生応答・故障コード群・生フリーズフレームを同一スキャン時点へ固定します。
    /// - Parameters:
    ///   - scannedAt: スキャン完了日時。
    ///   - protocolLabel: 接続プロトコル表記（不明時は `nil`）。
    ///   - serviceOutcomes: サービス種別ごとの読取結果マップ。
    ///   - codes: 取得された全故障コード一覧。
    ///   - rawFreezeFrame: Service 02 生スナップショット（未取得時は `nil`）。
    public init(
        scannedAt: Date,
        protocolLabel: String? = nil,
        serviceOutcomes: [DiagnosticTroubleCodeKind: DiagnosticServiceReadOutcome],
        codes: [DiagnosticTroubleCode],
        rawFreezeFrame: FreezeFrameRawSnapshot? = nil
    ) {
        self.scannedAt = scannedAt
        self.protocolLabel = protocolLabel
        self.serviceOutcomes = serviceOutcomes
        self.codes = codes
        self.rawFreezeFrame = rawFreezeFrame
    }
}
