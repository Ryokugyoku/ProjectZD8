import Foundation

/// 常駐リンク以外の経路(手動接続)によるアダプター使用の開始・終了を、監視の状態と作用へ変換する純粋な遷移です。
///
/// ユーザー切断後の抑止中は、見張りの取り消し・再開を `AdapterLinkHeldWatchTransition` が扱います(この型は抑止中を変えません)。
///
/// 使用中に初期化・車両確認を始めない抑止は `AdapterLinkSupervisionConditions.isExternalAdapterUseActive` を参照する
/// リンク状態・前面復帰の遷移が担い、この型は開始・終了の瞬間の遷移だけを決めます。リンクは止めません。
nonisolated struct AdapterLinkExternalAdapterUseTransition: Sendable {
    /// 接続の置き換えで記録を終わらせる遷移(取り消し・通知取り下げ・理由付きの記録停止要求)です。
    private let recordingStop = AdapterLinkRecordingStopTransition()

    /// 見張り上限などの監視時間定数です。
    let timing: AdapterLinkSupervisionTiming

    /// 時間定数を固定して生成します。
    ///
    /// 責務: 手動切断後の見張り上限を遷移へ結び付けます。
    /// - Parameter timing: 監視時間定数。既定は本番用の定数。
    init(timing: AdapterLinkSupervisionTiming = .standard) {
        self.timing = timing
    }

    /// 手動接続がアダプターを使い始めたときの遷移を返します。
    ///
    /// 責務: 進行中の初期化・車両確認・検知を取り消して待機へ戻し、記録中なら手動接続による置き換え(`.superseded`)として記録停止を要求します。
    /// 常駐リンクが休止対象の非 `ready` 状態であれば、競合回避のため一時休止の作用も添えます。
    /// - Parameters:
    ///   - state: 現在の監視状態。
    ///   - conditions: リンク状態を含む条件。未指定時は休止判定を行いません。
    /// - Returns: 待機と抑止中は不変(必要時のみリンク休止)。初期化・車両確認・検知済みは待機へ(取り消し・通知取り下げ)。
    ///   記録中は終了中へ(取り消し・通知取り下げ・記録停止要求)。終了中は終了中のまま(取り消し・通知取り下げ)。
    func began(
        from state: AdapterLinkSupervisionState,
        conditions: AdapterLinkSupervisionConditions? = nil
    ) -> AdapterLinkSupervisionTransitionResult {
        let extraEffects: [AdapterLinkSupervisionEffect] =
            conditions?.shouldSuspendLinkForExternalUse == true ? [.suspendLinkForExternalUse] : []
        guard state != .standby, !state.isHeldAfterUserStop else {
            return AdapterLinkSupervisionTransitionResult(state: state, effects: extraEffects)
        }
        let stopped = recordingStop.stopped(from: state, reason: .superseded)
        return AdapterLinkSupervisionTransitionResult(state: stopped.state, effects: stopped.effects + extraEffects)
    }

    /// 手動接続がアダプターを使い終えたときの遷移を返します。
    ///
    /// 責務: 待機中に同一アダプターのユーザー切断で終わった場合は直接見張り（リンク未readyならリンク待ち保持）へ移し、
    /// それ以外はリンクが `ready` なら初期化を、一時休止中なら休止再開を、再試行上限超過の `.terminal` ならリンク再起動を行います。
    /// - Parameters:
    ///   - state: 現在の監視状態。
    ///   - conditions: リンク状態・手動接続の使用状況・終了理由・現在時刻を含む条件。
    /// - Returns: 状態と作用の遷移結果。
    func ended(
        from state: AdapterLinkSupervisionState,
        conditions: AdapterLinkSupervisionConditions
    ) -> AdapterLinkSupervisionTransitionResult {
        if state == .finishing, conditions.shouldResumeLinkAfterExternalUse {
            return AdapterLinkSupervisionTransitionResult(
                state: state,
                effects: [.resumeLinkAfterExternalUse]
            )
        }
        guard state == .standby else {
            return AdapterLinkSupervisionTransitionResult(state: state)
        }
        if conditions.shouldHoldAfterExternalUserStop {
            return heldAfterExternalUserStop(conditions: conditions)
        }
        if conditions.canStartAdapterWork {
            return AdapterLinkSupervisionTransitionResult(
                state: .initializing(linkReadyAt: conditions.now),
                effects: [.initializeAdapter]
            )
        }
        if conditions.shouldResumeLinkAfterExternalUse {
            return AdapterLinkSupervisionTransitionResult(
                state: .standby,
                effects: [.resumeLinkAfterExternalUse]
            )
        }
        if let targetPreference = conditions.recoverableTerminalTargetPreference {
            return AdapterLinkSupervisionTransitionResult(
                state: .standby,
                effects: [.stopLink, .startLink(targetPreference)]
            )
        }
        return AdapterLinkSupervisionTransitionResult(state: state)
    }

    /// 常駐リンクと同一アダプターでの手動切断終了をユーザー切断抑止へ変換します。
    ///
    /// 責務: リンクが `ready` なら直接見張り中へ移して見張り確認を開始し、未readyならリンク待ちの保持（必要時は休止再開またはリンク再起動）へ移します。
    /// - Parameter conditions: リンク状態・再起動対象・現在時刻を含む条件。
    /// - Returns: ユーザー切断抑止状態と必要な作用。
    private func heldAfterExternalUserStop(
        conditions: AdapterLinkSupervisionConditions
    ) -> AdapterLinkSupervisionTransitionResult {
        if conditions.canStartAdapterWork {
            let watching = AdapterLinkHeldWatch(
                consecutiveNoResponses: 0,
                phase: .watching(endsAt: conditions.now.addingTimeInterval(timing.heldWatchLimit))
            )
            return AdapterLinkSupervisionTransitionResult(
                state: .heldAfterUserStop(watching),
                effects: [.confirmVehicle(.heldWatch)]
            )
        }
        guard conditions.linkPreference != nil, !conditions.isExternalAdapterUseActive else {
            return AdapterLinkSupervisionTransitionResult(state: .standby)
        }
        let awaitingLink = AdapterLinkHeldWatch.awaitingLink(userStoppedAt: conditions.now)
        if conditions.shouldResumeLinkAfterExternalUse {
            return AdapterLinkSupervisionTransitionResult(
                state: .heldAfterUserStop(awaitingLink),
                effects: [.resumeLinkAfterExternalUse]
            )
        }
        if let targetPreference = conditions.recoverableTerminalTargetPreference {
            return AdapterLinkSupervisionTransitionResult(
                state: .heldAfterUserStop(awaitingLink),
                effects: [.stopLink, .startLink(targetPreference)]
            )
        }
        return AdapterLinkSupervisionTransitionResult(state: .heldAfterUserStop(awaitingLink))
    }
}
