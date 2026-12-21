import ZD8Domain
/// 常駐リンク監視の状態機械へ入力する出来事です。
nonisolated enum AdapterLinkSupervisionEvent: Equatable, Sendable {
    /// 監視の開始・停止、認証状態、既定アダプター設定のいずれかが変わりました。
    ///
    /// 新しい値は同時に渡す `AdapterLinkSupervisionConditions` に入っています。
    case operatingConditionsChanged

    /// 常駐リンクの状態が変わりました。直前の状態は条件の `linkState` に入っています。
    case linkStateChanged(AdapterLinkState)

    /// アダプター初期化が成功し、チップ種別とATMA判定結果が得られました。
    case adapterInitializationSucceeded(AcquisitionAdapterProbeEvidence)

    /// アダプター初期化が失敗しました。
    case adapterInitializationFailed

    /// 初期化失敗の後に予約した再初期化の待機が終わりました。待機・リンク `ready`・手動接続なしのときだけ初期化をやり直します。
    case adapterInitializationRetryElapsed

    /// 車両確認が完了し、ECU応答の有無が得られました。
    case vehicleConfirmationCompleted(VehicleResponseOutcome)

    /// 車両確認が失敗しました。無応答と同じく検知にはしません。
    case vehicleConfirmationFailed

    /// 車両確認で `0100` 応答境界が破綻し、自己修復でも回復できなかったためアダプターの `ATZ` 再初期化が必要です。
    case vehicleConfirmationRequiresReinitialization

    /// 次の確認までの最短間隔の残り時間の待機が終わりました。
    case vehicleConfirmationIntervalElapsed

    /// VIN読取が完了しました。`vin` は読めなかった場合 `nil` です。
    ///
    /// `isAutomaticRecordingEnabled` は検知時点で読み込んだ自動記録設定です。
    case vinReadCompleted(vin: String?, isAutomaticRecordingEnabled: Bool)

    /// VINおよび非VINのOBD由来識別子の読取が完了しました。
    ///
    /// `isAutomaticRecordingEnabled` は検知時点で読み込んだ自動記録設定です。
    case vehicleIdentifierReadCompleted(AdapterLinkVehicleIdentifier, isAutomaticRecordingEnabled: Bool)

    /// VIN読取が失敗しました。検知は成立させ、VINなしで続けます。
    ///
    /// `isAutomaticRecordingEnabled` は検知時点で読み込んだ自動記録設定です。
    case vinReadFailed(isAutomaticRecordingEnabled: Bool)

    /// アプリが前面へ復帰しました。
    case appDidBecomeActive

    /// ユーザーが「車両を検知しました」通知の[記録開始]を選びました。
    case recordingStartSelected

    /// 記録側から記録が終了したと通知されました。
    /// 終了理由は記録中から終わった時のテレメトリ終了理由で、記録が始まらなかった・辞退した・手動記録に置き換えた場合は `nil` です。
    case recordingDidFinish(endReason: ConnectionSessionEndReason?)

    /// 記録終了を受けた終了処理が完了しました。
    case finishingDidComplete

    /// 記録側が開始要求を受け入れ、接続セッションを作成し、取得が始まったと伝えました(記録開始の確定)。
    ///
    /// `announcesStart` は、自動記録で始めた記録なので「記録を開始しました」を出すべきかどうかです(ユースケースが決めます)。
    case recordingStartConfirmed(announcesStart: Bool)

    /// 記録中から終わった記録(終了理由あり)の終了通知を処理し終え、監視がアダプターを使ってよくなりました。
    ///
    /// 待機でリンクが `ready` なら検知をやり直し、ユーザー切断後の抑止なら見張りを始める機会です。
    case recordingEndSettled

    /// 常駐リンク以外の経路(手動接続)がアダプターを使い始めました。使い終えるまで初期化・車両確認を始めません。
    case externalAdapterUseBegan

    /// 常駐リンク以外の経路(手動接続)がアダプターを使い終えました。待機でリンクが `ready` なら、すぐ初期化からやり直します。
    case externalAdapterUseEnded
}
