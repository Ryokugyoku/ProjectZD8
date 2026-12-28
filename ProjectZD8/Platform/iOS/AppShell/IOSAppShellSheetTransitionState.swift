#if os(iOS)
import Foundation

/// iOS AppShell の単一 `.sheet(item:)` が表示・閉鎖・待機中のルートシートを管理する純粋な状態機械です。
///
/// マウント済みシートからの離脱時に必ず `nil` を経由して `onDismiss` 完了を待つことで他ルートへの強制置換や
/// 2 段階遷移（`.settings → nil → 次ルート`）での競合を防ぎ、未マウント合体時の永久デッドロックも回避します。
struct IOSAppShellSheetTransitionState: Equatable, Sendable {
    /// SwiftUI `.sheet(item:)` へ現在バインドしている表示ルートです。
    private(set) var presentedRoute: IOSAppShellSheetRoute?

    /// 閉鎖直前まで表示していたルートシートです（退避中・閉鎖完了後の `onDismiss` 判定に使用します）。
    private(set) var lastPresentedSheetRoute: IOSAppShellSheetRoute?

    /// 画面上に実際にマウント（`.onAppear` 済み）されているルートシートです。
    private(set) var mountedRoute: IOSAppShellSheetRoute?

    /// マウント済み状態から閉鎖アニメーションへ入り、`onDismiss` 完了を待っているルートシートです。
    private(set) var dismissingRoute: IOSAppShellSheetRoute?

    /// `onDismiss` 発火後、次ターンの解体完了リリース（`completeDismiss`）を待機中かどうかです。
    private(set) var isAwaitingDismissRelease: Bool = false

    /// 遷移状態機械を初期化します。
    ///
    /// 責務: 初期状態またはテスト用の任意状態でルート遷移状態を生成します。
    /// - Parameters:
    ///   - presentedRoute: 現在 `.sheet(item:)` に渡しているルート。既定値は `nil`。
    ///   - lastPresentedSheetRoute: 直前まで表示していたルート。既定値は `nil`。
    ///   - mountedRoute: 現在マウント済みのルート。既定値は `nil`。
    ///   - dismissingRoute: 閉鎖完了待ちのルート。既定値は `nil`。
    ///   - isAwaitingDismissRelease: 次ターンの解放待機中かどうか。既定値は `false`。
    init(
        presentedRoute: IOSAppShellSheetRoute? = nil,
        lastPresentedSheetRoute: IOSAppShellSheetRoute? = nil,
        mountedRoute: IOSAppShellSheetRoute? = nil,
        dismissingRoute: IOSAppShellSheetRoute? = nil,
        isAwaitingDismissRelease: Bool = false
    ) {
        self.presentedRoute = presentedRoute
        self.lastPresentedSheetRoute = lastPresentedSheetRoute
        self.mountedRoute = mountedRoute
        self.dismissingRoute = dismissingRoute
        self.isAwaitingDismissRelease = isAwaitingDismissRelease
    }

    /// シートのマウント完了（`.onAppear`）を記録します。
    ///
    /// 責務: 現在提示中ルートと一致する場合のみ `mountedRoute` を記録し、未マウント合体時の誤待機を防ぎます。
    /// - Parameter route: `.onAppear` が発火したルートシート。
    mutating func markSheetMounted(_ route: IOSAppShellSheetRoute) {
        guard presentedRoute == route else { return }
        mountedRoute = route
    }

    /// 解決済みルートシートの変化に応じて表示ルートを同期します。
    ///
    /// 責務: マウント済みシートからの離脱時は全ルート共通で `presentedRoute = nil` を経由して `onDismiss` を待ち、
    /// 待機中は同一ルート再突入を含め新規提示を抑止して Presentation 競合を防ぎます。
    /// - Parameter resolvedRoute: `IOSAppShellSheetRoute.resolve` が算出した最新の解決済みルート。
    mutating func sync(with resolvedRoute: IOSAppShellSheetRoute?) {
        if isAwaitingDismissRelease {
            return
        }
        if let dismissingRoute, mountedRoute == dismissingRoute, presentedRoute == nil {
            return
        }
        if let current = presentedRoute, resolvedRoute != current, mountedRoute == current {
            dismissingRoute = current
            lastPresentedSheetRoute = current
            presentedRoute = nil
            return
        }
        dismissingRoute = nil
        presentedRoute = resolvedRoute
        if let resolvedRoute {
            lastPresentedSheetRoute = resolvedRoute
        }
    }

    /// シートの `onDismiss` 発火時に閉鎖直前ルートを確定し、次ターンの解放待機へ移行します。
    ///
    /// 責務: 閉鎖開始ルート・マウント済みルート・直前ルートの優先順で閉鎖対象を返し、解放待ち中の上書きを遮断します。
    /// - Returns: 閉鎖されたと判定されるルートシート。
    mutating func beginDismiss() -> IOSAppShellSheetRoute? {
        let dismissed = dismissingRoute ?? mountedRoute ?? lastPresentedSheetRoute
        mountedRoute = nil
        dismissingRoute = nil
        isAwaitingDismissRelease = true
        return dismissed
    }

    /// 次ターンの解体完了リリース時に待機状態を解除し、次のルートへ遷移させます。
    ///
    /// 責務: 解放待ちを解除した上で、アカウント削除進行中の `.settings` 保持規則を守りながら
    /// `lastPresentedSheetRoute` と `presentedRoute` を最新解決済みルートへ更新します。
    /// - Parameters:
    ///   - nextResolvedRoute: 解体完了後に表示すべき最新の解決済みルート。
    ///   - accountDeletionPhase: 現在のアカウント削除進行段階。
    mutating func completeDismiss(
        nextResolvedRoute: IOSAppShellSheetRoute?,
        accountDeletionPhase: AccountDeletionPhase
    ) {
        isAwaitingDismissRelease = false
        let preserveSettingsForDeletion =
            !AccountDeletionNavigationPolicy.allowsSettingsDismiss(for: accountDeletionPhase)
            && lastPresentedSheetRoute == .settings
        if preserveSettingsForDeletion {
            lastPresentedSheetRoute = .settings
            presentedRoute = .settings
        } else {
            lastPresentedSheetRoute = nextResolvedRoute
            presentedRoute = nextResolvedRoute
        }
    }
}
#endif
