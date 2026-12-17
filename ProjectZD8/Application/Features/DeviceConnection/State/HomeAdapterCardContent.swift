/// ホームのアダプターカードに出す名称・状態・記号・主操作です。
///
/// iOSとmacOSで共通の判定です。OSごとの接続先の規則は呼び出し側が `connectionEndpoint` に反映します。
nonisolated struct HomeAdapterCardContent: Equatable, Sendable {
    /// アダプター名が未設定の時に出すローカライズキーです。
    static let notConfiguredTitleKey = "home.adapter.not_configured"

    /// 保存済みアダプターの名称です。未設定なら `nil` で、View は `notConfiguredTitleKey` を出します。
    let adapterName: String?
    /// アダプターおよび常駐監視の状態を表すローカライズキーです。
    let statusKey: String
    /// 状態を補助するSF Symbol名です。
    let statusSymbol: String
    /// ステータス表示の意味的色調です。
    let statusTone: HomeConnectionStatus.Tone
    /// 常駐監視を含む接続ステータス種別です。
    let connectionKind: HomeConnectionStatus.Kind
    /// アダプターを表すSF Symbol名です。
    let adapterSymbol: String
    /// 保存済みアダプターを最新の探索で検出できたかどうかです。
    let isDetected: Bool
    /// カードの主操作です。
    let primaryAction: HomeAdapterPrimaryAction

    /// アダプターの接続可否・接続先・常駐リンク監視状態からカードの内容を生成します。
    ///
    /// 責務: 保存済みアダプターの検出状態と常駐リンク監視状態を、カードの文言キー・記号・色調・主操作へ変換します。
    /// - Parameters:
    ///   - availability: 保存済みアダプターの現在の接続可否。
    ///   - connectionEndpoint: OSごとの規則で選んだ接続先。接続できなければ `nil`。
    ///   - supervisionState: iOS 常駐リンク監視の状態。macOS や未連携時は `nil`。
    init(
        availability: DefaultAdapterAvailability,
        connectionEndpoint: OBDConnectionEndpoint?,
        supervisionState: AdapterLinkSupervisionState? = nil
    ) {
        let presentation = HomeConnectionStatus.standbyPresentation(for: supervisionState, availability: availability)
        adapterName = availability.displayName
        isDetected = availability.isDetected
        statusKey = presentation.statusKey
        statusSymbol = presentation.symbolName
        statusTone = presentation.tone
        connectionKind = presentation.kind
        adapterSymbol = isDetected ? "cable.connector.horizontal" : "cable.connector.slash"
        primaryAction = isDetected ? .connect(connectionEndpoint) : .setupAdapter
    }
}
