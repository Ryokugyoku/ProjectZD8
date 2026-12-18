import Foundation

/// AI サマリーが利用できない明確な理由を表します。
nonisolated enum SessionAnalysisNarrativeUnavailableReason: String, Codable, Equatable, Hashable, Sendable {
    /// 端末または OS 環境が Apple Intelligence に非対応です。
    case unsupportedHardware
    /// 端末設定で Apple Intelligence が無効になっています。
    case appleIntelligenceDisabled
    /// オンデバイスモデルの準備・ダウンロードが完了していません。
    case modelNotReady
    /// 生成処理の失敗または安全性検証での拒否により確定できませんでした。
    case generationFailed
    /// セッション切替や画面閉鎖等により生成処理がキャンセルされました。
    case cancelled

    /// 画面表示用のローカライズキーです。
    var localizationKey: String {
        "analysis.ai_summary.unavailable.\(rawValue)"
    }
}
