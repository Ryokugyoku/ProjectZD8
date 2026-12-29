#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 診断シートにおける故障コード種別・サービス状態の配色とアイコン定義です。
///
/// `DESIGN.md` #35 の規約に基づき、確定（赤）・保留（オレンジ）・永続（グレー）の色分けを統一します。
enum MacOSDiagnosticTroubleCodeTonePalette {
    /// 永続 DTC（Service 0A）および非応答ステータスに使用するニュートラルグレー（`#8E8E93`）です。
    static let neutralGray = Color(
        .sRGB,
        red: 142.0 / 255.0,
        green: 142.0 / 255.0,
        blue: 147.0 / 255.0,
        opacity: 1.0
    )

    /// 故障コード種別トーンに対応する表示色を返します。
    ///
    /// 責務: 確定（赤）・保留（オレンジ）・永続（グレー）の表示色を `KindTone` から解決します。
    /// - Parameter tone: 故障コード種別の表示トーン。
    /// - Returns: デザイン規約に準拠した `Color`。
    static func color(for tone: DiagnosticTroubleCodePresentation.KindTone) -> Color {
        switch tone {
        case .confirmedRed:
            DesignColorTokens.destructiveRed
        case .pendingOrange:
            DesignColorTokens.warningPeakOrange
        case .permanentGray:
            neutralGray
        }
    }

    /// サービス読取結果トーンに対応する表示色を返します。
    ///
    /// 責務: 検出・確定 0 件・無応答・警告（部分失敗/NRC/通信エラー）の各色を解決します。
    /// - Parameter tone: サービス状態トーン。
    /// - Returns: 状態強調用の `Color`。
    static func color(for tone: DiagnosticTroubleCodePresentation.ServiceTone) -> Color {
        switch tone {
        case let .detected(kindTone):
            color(for: kindTone)
        case .confirmedZero:
            DesignColorTokens.connectedGreen
        case .muted:
            neutralGray
        case .warning:
            DesignColorTokens.warningPeakOrange
        }
    }

    /// サービス読取結果トーンに対応する SF Symbols アイコン名を返します。
    ///
    /// 責務: 状態トーンを視覚的に識別できる標準シンボル名へ変換します。
    /// - Parameter tone: サービス状態トーン。
    /// - Returns: SF Symbols 名。
    static func symbolName(for tone: DiagnosticTroubleCodePresentation.ServiceTone) -> String {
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
