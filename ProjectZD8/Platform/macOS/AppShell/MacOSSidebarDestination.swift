#if os(macOS)
import SwiftUI

/// macOSサイドバーに表示するプレゼンテーション専用の遷移先を識別します。
enum MacOSSidebarDestination: String, CaseIterable, Identifiable {
    /// 接続準備とリアルタイム表示をまとめたホーム画面を選択します。
    case home

    /// 車両全体の解析ハブ画面を選択します。
    case analysis

    /// 接続セッション履歴画面を選択します。
    case history

    /// 整備画面を選択します。
    case maintenance

    /// 複数車両のGarage画面を選択します。
    case garage

    /// 設定画面を選択します。
    case settings

    /// 選択状態とアクセシビリティ参照に使う安定識別子です。
    var id: String { rawValue }

    /// 遷移先のローカライズ済みタイトルです。
    var title: LocalizedStringKey {
        switch self {
        case .home:
            "sidebar.home"
        case .analysis:
            "sidebar.analysis"
        case .history:
            "sidebar.connection_history"
        case .maintenance:
            "sidebar.maintenance"
        case .garage:
            "sidebar.garage"
        case .settings:
            "sidebar.settings"
        }
    }

    /// 遷移先を表すSF Symbol名です。
    var systemImage: String {
        switch self {
        case .home:
            "house.fill"
        case .analysis:
            "chart.xyaxis.line"
        case .history:
            "clock.arrow.circlepath"
        case .maintenance:
            "wrench.adjustable.fill"
        case .garage:
            "car.2.fill"
        case .settings:
            "slider.horizontal.3"
        }
    }

    /// 遷移先を直接選択するCommandキーとの組み合わせ番号です。
    var shortcut: KeyEquivalent {
        switch self {
        case .home:
            "1"
        case .analysis:
            "2"
        case .history:
            "3"
        case .maintenance:
            "4"
        case .garage:
            "5"
        case .settings:
            "6"
        }
    }
}
#endif
