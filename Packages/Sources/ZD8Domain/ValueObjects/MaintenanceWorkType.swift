import Foundation

/// 整備明細1行が表す作業の型です。
nonisolated public enum MaintenanceWorkType: String, Equatable, Codable, CaseIterable, Sendable {
    /// 消耗品を交換する定期交換です。
    case periodicReplacement
    /// 見て測って判定する点検・調整です。
    case inspection
    /// 不具合や予防で部品を替える部品交換・修理です。
    case partReplacement
    /// エンジン・ミッション等を丸ごと替えるユニット載せ替えです。
    case unitSwap
    /// 分解から始動確認までを行うオーバーホールです。
    case overhaul
    /// 社外品の取り付け・設定変更・加工です。
    case installation
    /// 症状から原因、処置へつなぐ不具合対応です。
    case troubleshooting

    /// 記録を重整備として扱う作業の型かを示します。
    public var isHeavy: Bool {
        self == .unitSwap || self == .overhaul
    }
}
