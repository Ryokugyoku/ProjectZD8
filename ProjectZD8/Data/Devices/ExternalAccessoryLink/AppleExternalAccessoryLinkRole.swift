#if os(iOS)
@preconcurrency import ExternalAccessory
import Foundation

/// `EAAccessoryManager` を `ExternalAccessoryLinkRole` として包む薄いiOSアダプターです。
///
/// 接続判断や状態遷移ロジックは持たず、ローカル通知の二重登録防止、`IOSExternalAccessorySnapshotMapper` による
/// 識別子生成・照合、および `EASession` 生成だけを行います。
@MainActor
final class AppleExternalAccessoryLinkRole: ExternalAccessoryLinkRole {
    /// 接続監視と一覧取得に使うシステムマネージャーです。
    private let accessoryManager: EAAccessoryManager
    /// 接続・切断通知を購読する通知中心です。
    private let notificationCenter: NotificationCenter
    /// シリアル番号等を非可逆の安定システム識別子へ写像するマッパーです。
    private let mapper = IOSExternalAccessorySnapshotMapper()
    /// `registerForLocalNotifications()` を現在登録中かどうかの重複防止ガードです。
    private var isMonitoring = false
    /// 登録済みの `NotificationCenter` 監視トークン一覧です。
    private var observerTokens: [any NSObjectProtocol] = []

    /// 接続・切断イベントの通知先です。
    var eventHandler: (@MainActor (ExternalAccessoryLinkEvent) -> Void)?

    /// マネージャーと通知中心を固定して生成します。
    ///
    /// 責務: iOSのExternalAccessory監視に必要なマネージャーと通知中心を保持します。
    /// - Parameters:
    ///   - accessoryManager: ExternalAccessoryマネージャー。既定は `.shared()`。
    ///   - notificationCenter: 通知中心。既定は `.default`。
    init(
        accessoryManager: EAAccessoryManager = .shared(),
        notificationCenter: NotificationCenter = .default
    ) {
        self.accessoryManager = accessoryManager
        self.notificationCenter = notificationCenter
    }

    /// 破棄時に監視中であれば通知登録とオブザーバーを解除します。
    isolated deinit {
        stopMonitoring()
    }

    /// アクセサリー接続・切断通知の監視を開始します。
    ///
    /// 責務: 二重登録を防ぎつつ `EAAccessoryDidConnect` / `EAAccessoryDidDisconnect` 購読とローカル通知登録を行います。
    func startMonitoring() {
        guard !isMonitoring else { return }
        isMonitoring = true
        let connectObserver = notificationCenter.addObserver(
            forName: .EAAccessoryDidConnect,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let accessory = notification.userInfo?[EAAccessoryKey] as? EAAccessory else { return }
            let snapshot = Self.makeSnapshot(from: accessory)
            MainActor.assumeIsolated {
                self?.handleDidConnect(snapshot: snapshot)
            }
        }
        let disconnectObserver = notificationCenter.addObserver(
            forName: .EAAccessoryDidDisconnect,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let accessory = notification.userInfo?[EAAccessoryKey] as? EAAccessory else { return }
            let snapshot = Self.makeSnapshot(from: accessory)
            MainActor.assumeIsolated {
                self?.handleDidDisconnect(snapshot: snapshot)
            }
        }
        observerTokens = [connectObserver, disconnectObserver]
        accessoryManager.registerForLocalNotifications()
    }

    /// アクセサリー接続・切断通知の監視を停止します。
    ///
    /// 責務: 監視中のみオブザーバー解除と `unregisterForLocalNotifications()` を対称に実行し、不要解除を防ぎます。
    func stopMonitoring() {
        guard isMonitoring else { return }
        isMonitoring = false
        observerTokens.forEach { notificationCenter.removeObserver($0) }
        observerTokens.removeAll()
        accessoryManager.unregisterForLocalNotifications()
    }

    /// 現在OSが接続中として報告しているExternalAccessory一覧を返します。
    ///
    /// 責務: `connectedAccessories` の各実体を `IOSExternalAccessorySnapshotMapper` 経由で候補値へ変換します。
    /// - Returns: 接続済みアクセサリー候補一覧。
    func connectedAccessories() -> [ExternalAccessoryCandidate] {
        accessoryManager.connectedAccessories.map { accessory in
            makeCandidate(from: Self.makeSnapshot(from: accessory))
        }
    }

    /// 指定識別子とプロトコル文字列に対応するセッションを生成します。
    ///
    /// 責務: 現在接続中一覧から `systemIdentifier` とプロトコルが一致する `EAAccessory` を再特定し `EASession` を生成します。
    /// - Parameters:
    ///   - systemIdentifier: 接続対象のシステム識別子。
    ///   - protocolString: 使用するExternalAccessoryプロトコル文字列。
    /// - Returns: 生成できた `AppleExternalAccessorySession`。対象不在または生成失敗時は `nil`。
    func openSession(systemIdentifier: String, protocolString: String) -> (any ExternalAccessorySessionPort)? {
        for accessory in accessoryManager.connectedAccessories where accessory.isConnected {
            let snapshot = Self.makeSnapshot(from: accessory)
            guard mapper.systemIdentifier(for: snapshot) == systemIdentifier,
                  accessory.protocolStrings.contains(protocolString),
                  let session = EASession(accessory: accessory, forProtocol: protocolString) else {
                continue
            }
            return AppleExternalAccessorySession(session: session)
        }
        return nil
    }

    /// 接続通知スナップショットをイベントへ変換して通知します。
    ///
    /// 責務: 監視中のみスナップショットから候補値を生成し `.didConnect` として配信します。
    /// - Parameter snapshot: 通知から抽出したスナップショット。
    private func handleDidConnect(snapshot: IOSExternalAccessorySnapshot) {
        guard isMonitoring else { return }
        eventHandler?(.didConnect(makeCandidate(from: snapshot)))
    }

    /// 切断通知スナップショットをイベントへ変換して通知します。
    ///
    /// 責務: 監視中のみスナップショットからシステム識別子を生成し `.didDisconnect` として配信します。
    /// - Parameter snapshot: 通知から抽出したスナップショット。
    private func handleDidDisconnect(snapshot: IOSExternalAccessorySnapshot) {
        guard isMonitoring else { return }
        eventHandler?(.didDisconnect(systemIdentifier: mapper.systemIdentifier(for: snapshot)))
    }

    /// スナップショットからリンク層向け候補値を組み立てます。
    ///
    /// 責務: `IOSExternalAccessorySnapshotMapper` による安定識別子と表示名を候補型へまとめます。
    /// - Parameter snapshot: ExternalAccessoryスナップショット。
    /// - Returns: 変換後の候補値。
    private func makeCandidate(from snapshot: IOSExternalAccessorySnapshot) -> ExternalAccessoryCandidate {
        let displayName = Self.normalized(snapshot.name)
            ?? Self.normalized(snapshot.modelNumber)
            ?? "External Accessory"
        return ExternalAccessoryCandidate(
            systemIdentifier: mapper.systemIdentifier(for: snapshot),
            displayName: displayName,
            protocolStrings: snapshot.protocolStrings,
            isConnected: snapshot.isConnected
        )
    }

    /// `EAAccessory` から `Sendable` な検出スナップショットを抽出します。
    ///
    /// 責務: 非Sendableなフレームワーク実体から識別・表示に必要な不変値だけを取り出します。
    /// - Parameter accessory: 対象の `EAAccessory`。
    /// - Returns: 不変スナップショット。
    nonisolated private static func makeSnapshot(from accessory: EAAccessory) -> IOSExternalAccessorySnapshot {
        IOSExternalAccessorySnapshot(
            connectionID: accessory.connectionID,
            name: accessory.name,
            manufacturer: accessory.manufacturer,
            modelNumber: accessory.modelNumber,
            serialNumber: accessory.serialNumber,
            protocolStrings: accessory.protocolStrings,
            isConnected: accessory.isConnected
        )
    }

    /// 空白だけの文字列を `nil` へ正規化します。
    ///
    /// 責務: 前後空白を除去して空文字を欠損値として扱います。
    /// - Parameter value: 正規化対象の文字列。
    /// - Returns: 非空なら前後空白除去後の文字列、空なら `nil`。
    private static func normalized(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
#endif
