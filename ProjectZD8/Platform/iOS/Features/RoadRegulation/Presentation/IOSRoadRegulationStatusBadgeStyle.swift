#if os(iOS)
import SwiftUI

/// iOS の交通規制データ管理画面で、都道府県行の状態バッジの色とアイコンを決めるスタイルです。
struct IOSRoadRegulationStatusBadgeStyle: Equatable {
    /// バッジの前景色です。
    let color: Color
    /// バッジに添える SF Symbol 名です。
    let systemImage: String

    /// 都道府県行の内容から意味に応じたバッジスタイルを導出します。
    ///
    /// 責務: 取り込み中(シアン)・取得済み(グリーン)・更新あり(オレンジ)・失敗(レッド)・未取得(補助テキスト色)へ割り当てます。
    /// - Parameter content: 都道府県行の純粋表示内容。
    /// - Returns: Design System トークンに準拠したバッジスタイル。
    static func style(for content: RoadRegulationPrefectureRowContent) -> Self {
        switch content.statusKey {
        case "road_regulation.status.importing":
            Self(color: DesignColorTokens.accentCyan, systemImage: "arrow.down.circle.fill")
        case "road_regulation.status.failed_keeps_previous":
            Self(color: DesignColorTokens.destructiveRed, systemImage: "exclamationmark.triangle.fill")
        case "road_regulation.status.update_available":
            Self(color: DesignColorTokens.warningPeakOrange, systemImage: "arrow.triangle.2.circlepath.circle.fill")
        case "road_regulation.status.downloaded":
            Self(color: DesignColorTokens.connectedGreen, systemImage: "checkmark.circle.fill")
        default:
            if content.failureKey != nil {
                Self(color: DesignColorTokens.destructiveRed, systemImage: "exclamationmark.circle.fill")
            } else {
                Self(color: DesignColorTokens.textSecondary, systemImage: "circle.dashed")
            }
        }
    }
}
#endif
