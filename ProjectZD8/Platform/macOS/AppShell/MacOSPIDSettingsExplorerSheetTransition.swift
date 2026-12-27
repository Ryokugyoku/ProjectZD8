#if os(macOS)
import ZD8Domain

/// macOS AppShell における PID 設定シートと独自 PID 探索シートの逐次往復状態機械です。
///
/// macOS AppKit 環境では連続シート表示で Presentation 競合が起きるため、
/// PID 設定シートの一時閉鎖完了を待ってから独自 PID 探索シートを開き、
/// 探索シートの閉鎖完了時に元の対象車両の PID 設定シートへ復帰します。
struct MacOSPIDSettingsExplorerSheetTransition: Equatable {
    /// PID 設定シートと独自 PID 探索シート間の遷移段階です。
    enum Phase: Equatable {
        /// 遷移を行っていない通常待機状態です。
        case idle
        /// 独自 PID 探索シートを開くため、PID 設定シートの閉鎖完了を待機している状態です。
        case suspendingPIDSettingsForExplorer(returnVehicleID: VehicleID?)
        /// 独自 PID 探索シートを表示中の状態です。閉鎖後に復帰する対象車両 ID を保持します。
        case presentingExplorer(returnVehicleID: VehicleID?)
    }

    /// 独自 PID 探索開始要求に対する指示結果です。
    struct BeginExplorerOutcome: Equatable {
        /// PID 設定シートを閉じるために `.pidSettingsClosed` を送出すべきかどうかです。
        let shouldClosePIDSettings: Bool
        /// PID 設定シートを閉じずに即座に独自 PID 探索シートを表示すべきかどうかです。
        let shouldPresentExplorerImmediately: Bool
    }

    /// 独自 PID 探索シート閉鎖完了時の復帰判定結果です。
    struct ExplorerDismissOutcome: Equatable {
        /// PID 設定シートへ復帰させる対象車両 ID です。復帰不要または抑止時は `nil` です。
        let vehicleIDToRestorePIDSettings: VehicleID?
    }

    /// 独自 PID 探索画面へ引き渡す車両コンテキストの解決結果です。
    struct ExplorerVehicleContext: Equatable {
        /// 探索対象として選択された車両 ID です。
        let vehicleID: VehicleID?
        /// 車両プロフィールまたは車両別特別設定から解決した型式コードです。
        let modelCode: String?
    }

    /// 現在の遷移段階です。
    private(set) var phase: Phase = .idle

    /// 履歴詳細等の外部導線から対象車両の PID 設定シートを開いてよいかを返します。
    ///
    /// 責務: アカウント削除中および存在しない車両 ID に対する PID 設定要求を抑止します。
    /// - Parameters:
    ///   - vehicleID: PID 設定を開く対象の車両 ID。
    ///   - vehicles: 現在の登録済み車両一覧。
    ///   - accountDeletionPhase: 現在のアカウント削除進行段階。
    /// - Returns: PID 設定要求を送出してよい場合は `true`。
    static func canOpenPIDSettings(
        vehicleID: VehicleID,
        vehicles: [VehicleProfile],
        accountDeletionPhase: AccountDeletionPhase
    ) -> Bool {
        guard accountDeletionPhase == .idle else { return false }
        return vehicles.contains(where: { $0.id == vehicleID })
    }

    /// AppShell ルートで PID 設定シートを表示状態にすべきかを返します。
    ///
    /// 責務: アカウント削除中でなく、対象車両が登録済み一覧に実在するときだけ `true` を返します。
    /// - Parameters:
    ///   - pidSettingsVehicleID: 車両管理状態が保持する PID 設定対象車両 ID。
    ///   - vehicles: 現在の登録済み車両一覧。
    ///   - accountDeletionPhase: 現在のアカウント削除進行段階。
    /// - Returns: PID 設定シートを表示すべき場合は `true`。
    static func isPIDSettingsSheetPresented(
        pidSettingsVehicleID: VehicleID?,
        vehicles: [VehicleProfile],
        accountDeletionPhase: AccountDeletionPhase
    ) -> Bool {
        guard let pidSettingsVehicleID else { return false }
        return canOpenPIDSettings(
            vehicleID: pidSettingsVehicleID,
            vehicles: vehicles,
            accountDeletionPhase: accountDeletionPhase
        )
    }

    /// 独自 PID 探索画面へ引き渡す車両 ID と型式コードを解決します。
    ///
    /// 責務: PID 設定対象車両（未設定時はワークスペース選択車両）から `GaragePresentationContent.displayModelCode` 優先で型式解決します。
    /// - Parameters:
    ///   - pidSettingsVehicleID: PID 設定シートの対象車両 ID。
    ///   - fallbackSelectedVehicleID: PID 設定対象未定時に参照するワークスペース選択車両 ID。
    ///   - vehicles: 現在の登録済み車両一覧。
    ///   - specialPIDModelCodeByVehicleID: 車両 ID ごとの特別 PID 型式コード辞書。
    /// - Returns: 探索画面へ通知する車両コンテキスト。
    static func explorerVehicleContext(
        pidSettingsVehicleID: VehicleID?,
        fallbackSelectedVehicleID: VehicleID?,
        vehicles: [VehicleProfile],
        specialPIDModelCodeByVehicleID: [VehicleID: String]
    ) -> ExplorerVehicleContext {
        let targetVehicleID = pidSettingsVehicleID ?? fallbackSelectedVehicleID
        let targetVehicle = targetVehicleID.flatMap { id in
            vehicles.first(where: { $0.id == id })
        }
        let modelCode = targetVehicle.flatMap(GaragePresentationContent.displayModelCode(for:))
            ?? targetVehicleID.flatMap { specialPIDModelCodeByVehicleID[$0] }
        return ExplorerVehicleContext(vehicleID: targetVehicleID, modelCode: modelCode)
    }

    /// PID 設定シートからの独自 PID 探索起動を開始し、次の状態と実行指示を返します。
    ///
    /// 責務: `.idle` 状態からの要求のみ受け付け、PID 設定シート表示中であれば復帰先車両 ID を保存して一時閉鎖を指示し、未表示であれば即座に探索表示を指示します。非 `.idle` 状態での再入時は状態を変更せず no-op 指示を返します。
    /// - Parameter pidSettingsVehicleID: 現在表示中の PID 設定シートの対象車両 ID。
    /// - Returns: 呼び出し側が実行すべき閉鎖／表示指示。
    mutating func beginOpeningPIDExplorer(pidSettingsVehicleID: VehicleID?) -> BeginExplorerOutcome {
        guard phase == .idle else {
            return BeginExplorerOutcome(
                shouldClosePIDSettings: false,
                shouldPresentExplorerImmediately: false
            )
        }
        if let pidSettingsVehicleID {
            phase = .suspendingPIDSettingsForExplorer(returnVehicleID: pidSettingsVehicleID)
            return BeginExplorerOutcome(
                shouldClosePIDSettings: true,
                shouldPresentExplorerImmediately: false
            )
        }
        phase = .presentingExplorer(returnVehicleID: nil)
        return BeginExplorerOutcome(
            shouldClosePIDSettings: false,
            shouldPresentExplorerImmediately: true
        )
    }

    /// PID 設定シートの閉鎖完了（`onDismiss`）を受け取り、独自 PID 探索シートを開くべきかを返します。
    ///
    /// 責務: 探索シート起動のための退避閉鎖中かつアカウント削除中でないときだけ `true` を返し、通常の閉じる操作では発火しません。
    /// - Parameter accountDeletionPhase: 現在のアカウント削除進行段階。
    /// - Returns: 独自 PID 探索シートを表示すべき場合は `true`。
    mutating func handlePIDSettingsDismiss(
        accountDeletionPhase: AccountDeletionPhase = .idle
    ) -> Bool {
        guard case let .suspendingPIDSettingsForExplorer(returnVehicleID) = phase,
              accountDeletionPhase == .idle else {
            phase = .idle
            return false
        }
        phase = .presentingExplorer(returnVehicleID: returnVehicleID)
        return true
    }

    /// PID 設定シートの `Binding.set` でユーザーによる通常の閉じる操作として扱うべきかを返します。
    ///
    /// 責務: 通常状態（`.idle`）での閉鎖操作のみ `true` を返し、探索遷移中の重複 `.pidSettingsClosed` 送出を抑止します。
    /// - Parameter isPresented: Binding へ書き込まれた表示フラグ。
    /// - Returns: `.pidSettingsClosed` を送出すべき場合は `true`。
    func shouldClosePIDSettingsInteractively(isPresented: Bool) -> Bool {
        !isPresented && phase == .idle
    }

    /// 独自 PID 探索シートの閉鎖完了（`onDismiss`）を処理し、元の PID 設定シートへ復帰すべき車両 ID を返します。
    ///
    /// 責務: 状態を `.idle` へ戻した上で、復帰先車両が現在も存在しアカウント削除中でない場合のみ元の車両 ID を返します。
    /// - Parameters:
    ///   - vehicles: 現在の登録済み車両一覧。
    ///   - accountDeletionPhase: 現在のアカウント削除進行段階。
    /// - Returns: PID 設定シートの復帰判定結果。
    mutating func handlePIDExplorerDismiss(
        vehicles: [VehicleProfile],
        accountDeletionPhase: AccountDeletionPhase
    ) -> ExplorerDismissOutcome {
        guard case let .presentingExplorer(returnVehicleID) = phase else {
            phase = .idle
            return ExplorerDismissOutcome(vehicleIDToRestorePIDSettings: nil)
        }
        phase = .idle
        guard let returnVehicleID,
              Self.canOpenPIDSettings(
                  vehicleID: returnVehicleID,
                  vehicles: vehicles,
                  accountDeletionPhase: accountDeletionPhase
              ) else {
            return ExplorerDismissOutcome(vehicleIDToRestorePIDSettings: nil)
        }
        return ExplorerDismissOutcome(vehicleIDToRestorePIDSettings: returnVehicleID)
    }
}
#endif
