#if os(iOS) || os(macOS)
import Foundation
@testable import ProjectZD8

/// `RoutingAdapterLink` の順序検証・遮断検証・委譲検証に用いる `AdapterLinkPort` スパイです。
@MainActor
final class RoutingSpyAdapterLink: AdapterLinkPort {
    /// 呼び出し記録です。
    enum Call: Equatable {
        /// `start(preference:)` の呼び出しです。
        case start(DefaultAdapterPreference)
        /// `stop()` の呼び出しです。
        case stop
        /// `setForeground(_:)` の呼び出しです。
        case setForeground(Bool)
        /// `suspendForExternalUse()` の呼び出しです。
        case suspend
        /// `resumeFromExternalUse()` の呼び出しです。
        case resume
        /// `write(_:)` の呼び出しです。
        case write(Data)
    }

    /// 現在のリンク状態です。
    var state: AdapterLinkState = .idle
    /// 状態変化通知先です。
    var stateDidChange: (@MainActor (AdapterLinkState) -> Void)?
    /// 受信データ通知先です。
    var dataDidReceive: (@MainActor (Data) -> Void)?
    /// 一時休止状態フラグです。
    var isSuspendedForExternalUse = false
    /// 保持中の接続対象システム識別子です。
    var targetSystemIdentifier: String?
    /// 保持中の既定アダプター設定です。
    var activePreference: DefaultAdapterPreference?
    /// 記録された呼び出し一覧です。
    private(set) var calls: [Call] = []
    /// 複数リンク間で順序を記録する共有ログへのフックです。
    var onCall: (@MainActor (String) -> Void)?
    /// スパイ識別ラベルです。
    let label: String
    /// `start(preference:)` 時に設定する遷移先状態です。
    var stateOnStart: AdapterLinkState = .awaitingPeripheral
    /// `stop()` 時に `.idle` 状態通知を同期発火するかどうかです。
    var emitsIdleOnStop = true
    /// `write(_:)` 時に投げるエラーです。`nil` なら成功します。
    var writeError: AdapterLinkWriteError?

    /// スパイを生成します。
    ///
    /// 責務: 共有ログ出力に使うラベルを固定します。
    /// - Parameter label: リンク識別用ラベル（例: `"ble"`, `"classic"`）。
    init(label: String) {
        self.label = label
    }

    /// 開始を記録し、対象識別子・設定・状態を更新します。
    ///
    /// 責務: 共有ログ記録と状態遷移の発火を行います。
    /// - Parameter preference: 接続対象設定。
    func start(preference: DefaultAdapterPreference) {
        calls.append(.start(preference))
        onCall?("\(label).start")
        activePreference = preference
        targetSystemIdentifier = preference.systemIdentifier
        isSuspendedForExternalUse = false
        emitState(stateOnStart)
    }

    /// 停止を記録し、状態を `.idle` へ戻します。
    ///
    /// 責務: 共有ログ記録と必要に応じた同期 `.idle` 通知を行います。
    func stop() {
        calls.append(.stop)
        onCall?("\(label).stop")
        activePreference = nil
        targetSystemIdentifier = nil
        isSuspendedForExternalUse = false
        if emitsIdleOnStop {
            emitState(.idle)
        } else {
            state = .idle
        }
    }

    /// 前面状態を記録します。
    ///
    /// 責務: 呼び出し履歴と共有ログへ記録します。
    /// - Parameter isForeground: 前面フラグ。
    func setForeground(_ isForeground: Bool) {
        calls.append(.setForeground(isForeground))
        onCall?("\(label).setForeground(\(isForeground))")
    }

    /// 外部利用休止を記録します。
    ///
    /// 責務: 休止フラグを立てて履歴へ記録します。
    func suspendForExternalUse() {
        calls.append(.suspend)
        onCall?("\(label).suspend")
        isSuspendedForExternalUse = true
        emitState(.idle)
    }

    /// 休止再開を記録します。
    ///
    /// 責務: 休止フラグを解除して履歴へ記録します。
    func resumeFromExternalUse() {
        calls.append(.resume)
        onCall?("\(label).resume")
        isSuspendedForExternalUse = false
        emitState(.awaitingPeripheral)
    }

    /// 書き込みを記録し、設定エラーがあれば投げます。
    ///
    /// 責務: 書き込み呼び出しの記録と成功/失敗応答を行います。
    /// - Parameter data: 書き込むバイト列。
    func write(_ data: Data) async throws {
        calls.append(.write(data))
        onCall?("\(label).write")
        if let writeError {
            throw writeError
        }
    }

    /// テストから状態変化を発火します。
    ///
    /// 責務: `state` を更新して `stateDidChange` を呼び出します。
    /// - Parameter newState: 新しい状態。
    func emitState(_ newState: AdapterLinkState) {
        state = newState
        stateDidChange?(newState)
    }

    /// テストから受信データを発火します。
    ///
    /// 責務: `dataDidReceive` へバイト列を渡します。
    /// - Parameter data: 受信バイト列。
    func emitData(_ data: Data) {
        dataDidReceive?(data)
    }
}
#endif
