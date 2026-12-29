#if os(iOS)
import SwiftUI

/// 故障コード（DTC）表示プレゼンテーションへ iOS デザインシステムの色とアイコンを付加します。
extension DiagnosticTroubleCodePresentation {
    /// 故障コード種別トーンに対応する iOS 表示色を返します。
    ///
    /// 責務: 確定（赤 `#FF3B30`）・保留（オレンジ `#FF9500`）・永続（グレー）の色分けを統一します。
    /// - Parameter tone: 故障コード種別に対応するプレゼンテーショントーン。
    /// - Returns: デザインシステム準拠の表示色。
    static func color(for tone: KindTone) -> Color {
        switch tone {
        case .confirmedRed:
            DesignColorTokens.destructiveRed
        case .pendingOrange:
            DesignColorTokens.warningPeakOrange
        case .permanentGray:
            Color(uiColor: .systemGray)
        }
    }

    /// サービス読取結果トーンに対応する iOS 表示色を返します。
    ///
    /// 責務: 検出あり・確定 0 件・非応答・警告・エラーの配色を統一します。
    /// - Parameter tone: サービス読取結果のプレゼンテーショントーン。
    /// - Returns: デザインシステム準拠の表示色。
    static func color(for tone: ServiceTone) -> Color {
        switch tone {
        case let .detected(kindTone):
            color(for: kindTone)
        case .confirmedZero:
            DesignColorTokens.connectedGreen
        case .muted:
            Color(uiColor: .systemGray)
        case .warning:
            DesignColorTokens.warningPeakOrange
        }
    }

    /// サービス読取結果トーンに対応する SF Symbols 名を返します。
    ///
    /// 責務: サービス状態行の視認性を補うアイコン名を決定します。
    /// - Parameter tone: サービス読取結果のプレゼンテーショントーン。
    /// - Returns: SF Symbols のシンボル名。
    static func symbol(for tone: ServiceTone) -> String {
        switch tone {
        case .detected:
            "exclamationmark.circle.fill"
        case .confirmedZero:
            "checkmark.circle.fill"
        case .muted:
            "minus.circle"
        case .warning:
            "exclamationmark.triangle.fill"
        }
    }
}
#endif
