import ZD8Domain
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
    /// 接続方式を表すバッジのローカライズキーです。未設定または未指定時は `nil` です。
    let transportBadgeKey: String?
    /// 接続方式に応じた補足注記ローカライズキーです。常駐自動接続の統一に伴い現在は常に `nil` です。
    let transportNoticeKey: String?
    /// 主ステータスとは別に表示する常駐Bluetoothリンクの詳細状態ローカライズキーです。重複または不要時は `nil` です。
    let linkDetailKey: String?
    /// `linkDetailKey` の意味的色調です。
    let linkDetailTone: HomeConnectionStatus.Tone

    /// アダプターの接続可否・接続先・常駐リンク監視状態・接続方式・常駐リンク状態からカードの内容を生成します。
    ///
    /// 責務: 保存済みアダプターの検出状態・接続方式・常駐リンク状態を、カードの文言キー・記号・色調・主操作へ変換します。
    /// - Parameters:
    ///   - availability: 保存済みアダプターの現在の接続可否。
    ///   - connectionEndpoint: OSごとの規則で選んだ接続先。接続できなければ `nil`。
    ///   - supervisionState: iOS 常駐リンク監視の状態。macOS や未連携時は `nil`。
    ///   - connectionTransport: 既定アダプターの物理接続方式。未指定時は `nil`。
    ///   - linkState: iOS 常駐リンクの現在状態。未指定または macOS では `nil`。
    init(
        availability: DefaultAdapterAvailability,
        connectionEndpoint: OBDConnectionEndpoint?,
        supervisionState: AdapterLinkSupervisionState? = nil,
        connectionTransport: OBDConnectionEndpoint.Transport? = nil,
        linkState: AdapterLinkState? = nil
    ) {
        let presentation = HomeConnectionStatus.standbyPresentation(
            for: supervisionState,
            availability: availability,
            linkState: linkState,
            connectionTransport: connectionTransport
        )
        adapterName = availability.displayName
        isDetected = availability.isDetected
        statusKey = presentation.statusKey
        statusSymbol = presentation.symbolName
        statusTone = presentation.tone
        connectionKind = presentation.kind
        adapterSymbol = isDetected ? "cable.connector.horizontal" : "cable.connector.slash"
        primaryAction = isDetected ? .connect(connectionEndpoint) : .setupAdapter
        let configuredTransport = availability == .notConfigured ? nil : connectionTransport
        transportBadgeKey = configuredTransport.map(HomeConnectionStatus.transportBadgeKey(for:))
        transportNoticeKey = nil
        let isResidentBluetooth = configuredTransport == .bluetoothLowEnergy
            || configuredTransport == .bluetoothClassic
        let resolvedDetail = isResidentBluetooth
            ? linkState.flatMap(HomeConnectionStatus.linkPresentation(for:))
            : nil
        if let resolvedDetail, resolvedDetail.statusKey != presentation.statusKey {
            linkDetailKey = resolvedDetail.statusKey
            linkDetailTone = resolvedDetail.tone
        } else {
            linkDetailKey = nil
            linkDetailTone = .neutral
        }
    }
}
