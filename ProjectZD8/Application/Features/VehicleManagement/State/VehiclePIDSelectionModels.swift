import Foundation
import ZD8Domain

/// PID 設定画面の上部へ表示するポーリング負荷の実数インジケータです。
struct VehiclePIDPollingLoadIndicator: Equatable, Sendable {
    /// 高負荷目安とする `.high` 階層有効件数のしきい値です。
    static let highFrequencyWarningThreshold = 8
    /// 高負荷目安とする総有効件数のしきい値です。
    static let totalEnabledWarningThreshold = 25

    /// 収集が有効な実効 PID の総件数です（裏収集中の `.experimental` を含みます）。
    let totalEnabledCount: Int
    /// 有効な実効 PID のうち `.high` 更新頻度階層の件数です。
    let highFrequencyEnabledCount: Int
    /// 有効な実効 PID のうち裏収集中の `.experimental` 件数です。
    let backgroundExperimentalEnabledCount: Int

    /// 高負荷の目安（`.high >= 8` または総有効 `>= 25`）を超えているかを示します。
    ///
    /// 責務: 目安超過時のみ控えめな注意表示を出すための判定を提供し、未計測の推定 Hz は扱いません。
    var isElevatedLoad: Bool {
        highFrequencyEnabledCount >= Self.highFrequencyWarningThreshold
            || totalEnabledCount >= Self.totalEnabledWarningThreshold
    }
}

/// 同一 `canonicalMetricKey` を共有する複数 PID 候補をまとめた重複選択グループです。
struct VehiclePIDCanonicalMetricGroup: Equatable, Identifiable, Sendable {
    /// 重複グループ内の 1 候補です。
    struct Candidate: Equatable, Identifiable, Sendable {
        /// OBD 要求識別子です。
        var id: OBDPIDRequest { item.id }
        /// 対応 PID 選択項目の詳細です。
        let item: VehiclePIDSelectionItem
        /// 標準 PID として推奨バッジを付与するかどうかです。
        let isRecommended: Bool
    }

    /// SwiftUI リスト描画用の安定識別子（`canonicalMetricKey`）です。
    var id: String { canonicalMetricKey }
    /// 重複候補を統合する共通指標キーです。
    let canonicalMetricKey: String
    /// 3 段解決またはカタログに基づく 5 系統カテゴリです（未分類時は `nil`）。
    let category: OBDPIDCategory?
    /// グループ見出しへ表示する名称ローカライズキーです。
    let displayNameKey: String?
    /// 決定的に整列された選択候補一覧です（2 件以上）。
    let candidates: [Candidate]
    /// 手動選択または標準優先フォールバックで解決された現在の採用元要求です。
    let selectedRequest: OBDPIDRequest

    /// 現在採用中の候補を返します。
    ///
    /// 責務: `selectedRequest` に一致する候補（見つからない場合は先頭候補）を安全に参照します。
    var selectedCandidate: Candidate {
        candidates.first(where: { $0.id == selectedRequest }) ?? candidates[0]
    }

    /// 現在採用中の候補について収集が有効かどうかを返します。
    ///
    /// 責務: 重複グループ単位の収集 ON/OFF 表示状態を現在採用元から導出します。
    var isEnabled: Bool {
        selectedCandidate.item.isEnabled
    }

    /// 候補数が 2 件のためセグメントコントロール表示に適するかを返します。
    ///
    /// 責務: 2 候補時のみネイティブセグメントで直感的に切替できるように判定します。
    var usesSegmentedPicker: Bool {
        candidates.count == 2
    }

    /// 候補数が 3 件以上のためメニューピッカー表示へフォールバックするかを返します。
    ///
    /// 責務: 多候補時にセグメント崩れを防ぐためメニューピッカー表示へ切り替えます。
    var usesMenuPicker: Bool {
        candidates.count >= 3
    }
}

/// カテゴリセクション内に並ぶ 1 行分の表示エントリです。
enum VehiclePIDSelectionEntry: Equatable, Identifiable, Sendable {
    /// 同一 `canonicalMetricKey` を共有する複数候補のグループです。
    case canonicalGroup(VehiclePIDCanonicalMetricGroup)
    /// 重複候補を持たない単独の PID 項目です。
    case single(VehiclePIDSelectionItem)

    /// 5 系統一覧描画用の安定識別子です。
    var id: String {
        switch self {
        case let .canonicalGroup(group):
            "group:\(group.canonicalMetricKey)"
        case let .single(item):
            "single:\(item.id.service)-\(item.id.pid)-\(item.id.header.map(String.init) ?? "std")"
        }
    }
}

/// ガレージの PID 設定画面で表示するカテゴリ識別子です（5 系統＋その他・未分類）。
enum VehiclePIDSettingsCategory: Equatable, Hashable, Identifiable, Sendable {
    /// 車両ドメイン 5 系統のいずれかに分類されたカテゴリです。
    case classified(OBDPIDCategory)
    /// 既知カテゴリを持たない未分類・未登録 PID 用のカテゴリです。
    case other

    /// 設定画面での固定表示順序（5 系統 → その他・未分類）です。
    static let allCases: [VehiclePIDSettingsCategory] = OBDPIDCategory.allCases.map(Self.classified) + [.other]

    /// リスト・サイドバー・アクセシビリティ識別子向けの安定識別子です。
    var id: String {
        switch self {
        case let .classified(category): category.rawValue
        case .other: "other"
        }
    }

    /// カテゴリ見出しのローカライズキーです。
    var titleKey: String {
        switch self {
        case let .classified(category): category.titleKey
        case .other: "telemetry.category.other"
        }
    }

    /// カテゴリ意味を補助する自己完結の SF Symbol 名です。
    ///
    /// 責務: `LiveTelemetry` へ依存せずに設定画面専用のカテゴリアイコン名を返します。
    var symbolName: String {
        switch self {
        case .classified(.engine): "engine.combustion"
        case .classified(.thermalManagement): "thermometer.medium"
        case .classified(.drivetrain): "gearshape.2"
        case .classified(.drivingBehavior): "road.lanes"
        case .classified(.electrical): "bolt.car"
        case .other: "ellipsis.circle"
        }
    }
}

/// 5 系統およびその他・未分類カテゴリ単位でまとめた PID 設定一覧のセクションです。
struct VehiclePIDCategorySection: Equatable, Identifiable, Sendable {
    /// カテゴリ識別子です（5 系統または `.other`）。
    let id: VehiclePIDSettingsCategory
    /// カテゴリのローカライズタイトルキーです。
    var titleKey: String { id.titleKey }
    /// セクション内に並ぶ表示エントリ一覧です。
    let entries: [VehiclePIDSelectionEntry]
}
