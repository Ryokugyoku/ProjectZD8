import Foundation
import ZD8Domain

/// 独自PID探索・数式ラボ・コミュニティ共有画面から `PIDExplorerModel` へ送出する型付き操作です。
enum PIDExplorerAction: Sendable {
    /// 認証済みアカウントが切り替わったことを通知します。
    case accountIdentifierChanged(String?)
    /// 対象車両・型式・既知の公開PID定義群が切り替わったことを通知します。
    case vehicleContextChanged(
        vehicleID: VehicleID?,
        modelCode: String?,
        publicDefinitions: [OBDPIDDefinition] = []
    )
    /// 探索に使用するOBDアダプター物理終端を更新します。
    case endpointChanged(OBDConnectionEndpoint?)
    /// 初期データ（保存済み探索スナップショット・独自PID・コミュニティカタログ）を読み込みます。
    case loadInitialData
    /// 画面の探索モード（ライブ探索 / ログHex数式ラボ）を切り替えます。
    case modeChanged(PIDExplorerState.Mode)
    /// 変化ありフィルタ（ユニーク値 > 1 のみ表示）を切り替えます。
    case changedOnlyFilterChanged(Bool)
    /// 画面内のインラインエラー・通知バナーを消去します。
    case clearInlineMessages

    /// 指定ターゲットを個別選択サンプリング一覧へ追加または解除します。
    case toggleSamplingTarget(PIDDiscoverySamplingTarget)
    /// 手入力されたService/PID/ヘッダーのターゲットを個別選択サンプリング一覧へ追加します。
    case addSamplingTarget(service: UInt8, pid: UInt16, header: UInt16?, responseHeader: UInt16?)
    /// 指定要求に一致する選択サンプリング対象を解除します。
    case removeSamplingTarget(OBDPIDRequest)
    /// 選択中のサンプリング対象をすべて解除します。
    case clearSamplingTargets
    /// 排他制御検証の上で個別選択ライブ探索を開始します。
    case startDiscovery
    /// 進行中のライブ探索を停止し、通信ドレイン後にスナップショットを保存します。
    case stopDiscovery
    /// ライブ探索の観測バッファおよび保存済みスナップショットをリセットします。
    case resetDiscoveryObservations

    /// 指定セッションのRawログから実験的・未定義PIDの生Hex一覧を抽出します。
    case extractSessionHex(sessionID: ConnectionSessionID)
    /// 過去セッションの生Hexエントリを数式エディタの編集ドラフトへ読み込みます。
    case applySessionHexEntryToEditor(PIDDiscoverySessionRawHexEntry)
    /// ライブ探索候補を数式エディタの編集ドラフトへ読み込みます。
    case applyCandidateToEditor(PIDDiscoveryCandidate)
    /// 解析画面等から渡された未加工Hexデータを数式エディタへ読み込みます。
    case applyExternalHexToEditor(
        service: UInt8,
        pid: UInt16,
        header: UInt16?,
        responseHeader: UInt16?,
        rawBytes: [UInt8]
    )

    /// 新規独自PID作成用の空ドラフトを開始します。
    case beginNewDraft
    /// 既存の独自PID定義を編集ドラフトへ読み込みます。
    case editCustomDefinition(CustomOBDPIDDefinition)
    /// 数式エディタの編集ドラフトを更新し即時プレビューを再評価します。
    case updateDraft(PIDExplorerState.FormulaDraft)
    /// 編集中の未保存ドラフトを破棄して初期状態へ戻します。
    case discardDraft
    /// 編集中の独自PIDを下書きまたは確定状態でローカル保存します。
    case saveCustomPID(asDraft: Bool)
    /// 指定IDの下書き独自PIDを確定状態へ昇格保存します。
    case finalizeDraft(UUID)
    /// 指定IDの独自PID定義を墓石論理削除します。
    case deleteCustomPID(UUID)

    /// 指定独自PIDに対するコミュニティ投稿確認シートを開きます。
    case presentSubmissionSheet(customPIDID: UUID)
    /// コミュニティ投稿確認シートを閉じます。
    case dismissSubmissionSheet
    /// コミュニティ投稿確認シート内の入力・同意チェックを更新します。
    case updateSubmissionSheet(
        displayName: String,
        notes: String,
        sourceURI: String,
        sampleHexText: String,
        canonicalMetricKey: String?,
        category: OBDPIDCategory?,
        hasAcceptedLicenseAttestation: Bool
    )
    /// 検証・ライセンス同意済み独自PIDをコミュニティ投稿アウトボックスへ登録し同期を試行します。
    case submitCommunityPID

    /// 指定PID定義に対する信頼性報告シートを開きます。
    case presentReliabilityReportSheet(OBDPIDDefinition)
    /// 信頼性報告シートを閉じます。
    case dismissReliabilityReportSheet
    /// 信頼性報告シート内の観測結果・参照器裏取り・サンプル数を更新します。
    case updateReliabilityReportSheet(
        outcome: PIDReliabilityReportOutcome,
        hasReferenceMeterVerification: Bool,
        observedSampleCount: Int
    )
    /// 実車観測に基づく信頼性報告をアウトボックスへ登録し同期・スコア再集計を試行します。
    case submitReliabilityReport
    /// コミュニティ投稿カタログおよびアウトボックス同期を実行します。
    case refreshCommunityCatalog(forceRefresh: Bool = true)
    /// 指定PID定義の閉形式信頼性スコアを取得・更新します。
    case loadReliabilityScore(for: OBDPIDDefinition, forceRefresh: Bool = false)
}
