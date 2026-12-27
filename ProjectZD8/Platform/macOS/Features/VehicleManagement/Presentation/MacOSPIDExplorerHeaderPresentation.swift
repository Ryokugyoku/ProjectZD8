#if os(macOS)
import Foundation
import ZD8Domain

/// macOS 版独自 PID 探索シート（Screen #28）のインラインヘッダー表示仕様および操作送出計画を組み立てる純粋ロジックです。
enum MacOSPIDExplorerHeaderPresentation {
    /// ヘッダーバー描画に必要なタイトル・閉じるボタン・ツールバー操作状態を集約した表示モデルです。
    struct HeaderContent: Equatable, Sendable {
        /// 画面タイトルのローカライズキーです。
        let titleKey: String
        /// 閉じるボタンのローカライズキーです。
        let closeTitleKey: String
        /// 閉じるボタンに付与するアクセシビリティ識別子です。
        let closeAccessibilityIdentifier: String
        /// 閉じるボタンを描画するかどうかです。
        let showsCloseButton: Bool
        /// ヘッダー下段に配置する主要操作群の状態です。
        let toolbarState: MacOSPIDExplorerPresentation.ToolbarState
    }

    /// ツールバー項目操作を Application 層へのアクション送出と左ペイン選択同期へ変換した実行計画です。
    struct ActionDispatchPlan: Equatable, Sendable {
        /// `PIDExplorerModel` へ送出する型付き操作です。
        let explorerAction: PIDExplorerAction
        /// 左ペインの選択を `.newDraft` へ切り替える必要がある場合は `true` です。
        let selectsNewDraft: Bool

        /// 2 つの実行計画が同一の選択同期方針および同一の送出操作を表すかを比較します。
        ///
        /// 責務: `PIDExplorerAction` 本体が `Equatable` 非準拠であってもヘッダー操作の等価性を単体テストで検証可能にします。
        static func == (lhs: Self, rhs: Self) -> Bool {
            guard lhs.selectsNewDraft == rhs.selectsNewDraft,
                  let lhsKey = comparableActionKey(for: lhs.explorerAction),
                  let rhsKey = comparableActionKey(for: rhs.explorerAction)
            else {
                return false
            }
            return lhsKey == rhsKey
        }

        /// ヘッダーから送出し得る `PIDExplorerAction` を等価比較可能な識別子へ射影します。
        private static func comparableActionKey(for action: PIDExplorerAction) -> ComparableActionKey? {
            switch action {
            case .startDiscovery:
                return .startDiscovery
            case .stopDiscovery:
                return .stopDiscovery
            case .resetDiscoveryObservations:
                return .resetDiscoveryObservations
            case let .refreshCommunityCatalog(forceRefresh):
                return .refreshCommunityCatalog(forceRefresh: forceRefresh)
            case .beginNewDraft:
                return .beginNewDraft
            case let .presentSubmissionSheet(customPIDID):
                return .presentSubmissionSheet(customPIDID: customPIDID)
            default:
                return nil
            }
        }

        /// 等価判定専用の正規化キーです。
        private enum ComparableActionKey: Equatable {
            case startDiscovery
            case stopDiscovery
            case resetDiscoveryObservations
            case refreshCommunityCatalog(forceRefresh: Bool)
            case beginNewDraft
            case presentSubmissionSheet(customPIDID: UUID)
        }
    }

    /// 現在の左ペイン選択から対応するカタログ項目を解決します。
    ///
    /// 責務: `.catalogEntry` 選択時のみ `state.catalogEntries` から該当項目を検索し、他種別または未一致時は `nil` を返します。
    /// - Parameters:
    ///   - selection: 左ペインの現在選択。
    ///   - state: 現在の独自 PID 探索状態。
    /// - Returns: 一致したカタログ項目。該当なしの場合は `nil`。
    static func selectedCatalogEntry(
        for selection: MacOSPIDExplorerPresentation.SidebarSelection?,
        in state: PIDExplorerState
    ) -> PIDExplorerState.CatalogEntryItem? {
        guard case let .catalogEntry(id) = selection else { return nil }
        return state.catalogEntries.first { $0.id == id }
    }

    /// 探索状態・左ペイン選択・閉じるハンドラ有無からヘッダー描画仕様を構築します。
    ///
    /// 責務: シート起動時の閉じるボタン表示可否と選択状態に応じた投稿ボタン有無を含む `HeaderContent` を生成します。
    /// - Parameters:
    ///   - state: 現在の独自 PID 探索状態。
    ///   - selection: 左ペインの現在選択。
    ///   - hasCloseHandler: 呼び出し元から閉じるクロージャが注入されている場合は `true`。
    /// - Returns: ヘッダー描画に必要な `HeaderContent`。
    static func makeHeaderContent(
        state: PIDExplorerState,
        selection: MacOSPIDExplorerPresentation.SidebarSelection?,
        hasCloseHandler: Bool
    ) -> HeaderContent {
        let selectedEntry = selectedCatalogEntry(for: selection, in: state)
        let toolbarState = MacOSPIDExplorerPresentation.ToolbarState(
            state: state,
            selectedCatalogEntry: selectedEntry
        )
        return HeaderContent(
            titleKey: "pid_explorer.title",
            closeTitleKey: "common.close",
            closeAccessibilityIdentifier: "macos-pid-explorer-sheet-close",
            showsCloseButton: hasCloseHandler,
            toolbarState: toolbarState
        )
    }

    /// ヘッダーバー上の操作項目から `PIDExplorerAction` と左ペイン選択更新方針を導出します。
    ///
    /// 責務: ライブ探索開始／停止・観測リセット・コミュニティ同期・新規ドラフト・コミュニティ投稿の送出計画を純粋に返します。
    /// - Parameter action: 押下されたヘッダー操作の種別。
    /// - Returns: 送出すべきアクションと `.newDraft` 選択要否をまとめた `ActionDispatchPlan`。
    static func dispatchPlan(
        for action: MacOSPIDExplorerPresentation.ToolbarItemContent.Action
    ) -> ActionDispatchPlan {
        switch action {
        case let .toggleDiscovery(isActive):
            return ActionDispatchPlan(
                explorerAction: isActive ? .stopDiscovery : .startDiscovery,
                selectsNewDraft: false
            )
        case .resetObservations:
            return ActionDispatchPlan(
                explorerAction: .resetDiscoveryObservations,
                selectsNewDraft: false
            )
        case .refreshCommunity:
            return ActionDispatchPlan(
                explorerAction: .refreshCommunityCatalog(forceRefresh: true),
                selectsNewDraft: false
            )
        case .beginNewDraft:
            return ActionDispatchPlan(
                explorerAction: .beginNewDraft,
                selectsNewDraft: true
            )
        case let .submitSelectedCustomPID(customID):
            return ActionDispatchPlan(
                explorerAction: .presentSubmissionSheet(customPIDID: customID),
                selectsNewDraft: false
            )
        }
    }
}
#endif
