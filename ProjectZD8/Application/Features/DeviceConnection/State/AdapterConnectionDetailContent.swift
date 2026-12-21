import Foundation
import ZD8Domain

/// iOSのアダプター接続詳細モーダルに表示する項目・ローカライズキー・案内文言を解決する純粋型です。
///
/// SwiftUI に依存せず、`IOSAdapterConnectionDetailView` 側で `LocalizedStringKey` と `.environment(\.locale)` に追従して描画します。
nonisolated struct AdapterConnectionDetailContent: Equatable, Sendable {
    /// 詳細行に表示する値の種類です。
    nonisolated enum DetailValue: Equatable, Sendable {
        /// デバイス名・識別子・UUID など翻訳不要の生文字列です。
        case literal(String)
        /// `.environment(\.locale)` に追従して解決するローカライズキーです。
        case localizedKey(String)
    }

    /// 接続詳細一覧の1行を表す不変モデルです。
    nonisolated struct DetailRow: Equatable, Identifiable, Sendable {
        /// 行を一意に識別する安定識別子です。
        let id: String
        /// 項目ラベルのローカライズキーです。
        let titleKey: String
        /// 行に表示する値です。
        let value: DetailValue
        /// 値を等幅フォントで表示するかどうかです。
        let isMonospaced: Bool

        /// 詳細行を生成します。
        ///
        /// 責務: ラベルキー・値・等幅指定をまとめた1行分の表示モデルを保持します。
        /// - Parameters:
        ///   - id: 行の一意識別子。
        ///   - titleKey: 項目ラベルのローカライズキー。
        ///   - value: 表示値。
        ///   - isMonospaced: 等幅フォントを使うかどうか。既定は `false`。
        init(
            id: String,
            titleKey: String,
            value: DetailValue,
            isMonospaced: Bool = false
        ) {
            self.id = id
            self.titleKey = titleKey
            self.value = value
            self.isMonospaced = isMonospaced
        }
    }

    /// ナビゲーションタイトルのローカライズキーです。
    let titleKey: String
    /// 接続詳細テーブルに表示する行一覧です。
    let rows: [DetailRow]
    /// スロットに応じた確認補足文言のローカライズキーです。
    let noticeKey: String
    /// 確定ボタンのアクセシビリティヒント用ローカライズキーです。
    let confirmHintKey: String

    /// 検出済みアダプター候補と対象スロットから接続詳細画面の表示内容を構築します。
    ///
    /// 責務: 物理接続方式に応じた識別子ラベル・付帯メタデータ行・スロット文言キーを純粋計算で組み立てます。
    /// - Parameters:
    ///   - adapter: 詳細表示対象のアダプター候補。
    ///   - slot: 設定対象のスロット役割。
    init(adapter: DiscoveredAdapter, slot: AdapterConnectionRole) {
        titleKey = "settings.adapter.details.title"
        rows = Self.buildRows(for: adapter)
        noticeKey = Self.detailNoticeKey(for: slot)
        confirmHintKey = Self.confirmHintKey(for: slot)
    }

    /// 物理接続方式に対応する識別子行のラベルローカライズキーを返します。
    ///
    /// 責務: BLE の Peripheral UUID、Bluetooth Classic のアクセサリー識別子、シリアルのシステム識別子を区別します。
    /// - Parameter transport: 物理接続方式。
    /// - Returns: 識別子行ラベルのローカライズキー。
    static func identifierTitleKey(for transport: OBDConnectionEndpoint.Transport) -> String {
        switch transport {
        case .bluetoothLowEnergy:
            "ios.settings.adapter.details.peripheral_uuid"
        case .bluetoothClassic:
            "ios.settings.adapter.details.accessory_identifier"
        case .serial:
            "settings.adapter.details.identifier"
        }
    }

    /// 検出時点の接続状態に対応するローカライズキーを返します。
    ///
    /// 責務: `DiscoveredAdapterConnectionState` 全ケースをローカル追従可能な表示文言キーへ変換します。
    /// - Parameter state: 検出時点のシステム接続状態。
    /// - Returns: 状態表示用のローカライズキー。
    static func connectionStateKey(for state: DiscoveredAdapterConnectionState) -> String {
        switch state {
        case .disconnected:
            "ios.settings.adapter.connection_state.disconnected"
        case .connecting:
            "ios.settings.adapter.connection_state.connecting"
        case .connected:
            "ios.settings.adapter.connection_state.connected"
        case .disconnecting:
            "ios.settings.adapter.connection_state.disconnecting"
        case .unknown:
            "settings.adapter.details.unknown"
        }
    }

    /// スロット役割に対応する詳細確認の注意文言ローカライズキーを返します。
    ///
    /// 責務: プライマリーとセカンダリーの非接続設定境界を案内する文言キーを解決します。
    /// - Parameter slot: 対象のアダプタースロット。
    /// - Returns: 注意文言のローカライズキー。
    static func detailNoticeKey(for slot: AdapterConnectionRole) -> String {
        switch slot {
        case .primary:
            "settings.adapter.details.notice"
        case .secondary:
            "ios.settings.adapter.details.secondary_notice"
        }
    }

    /// スロット役割に対応する確定ボタンのアクセシビリティヒント用ローカライズキーを返します。
    ///
    /// 責務: プライマリーとセカンダリーの設定操作を VoiceOver で区別するヒントキーを解決します。
    /// - Parameter slot: 対象のアダプタースロット。
    /// - Returns: アクセシビリティヒントのローカライズキー。
    static func confirmHintKey(for slot: AdapterConnectionRole) -> String {
        switch slot {
        case .primary:
            "ios.settings.adapter.details.confirm_hint"
        case .secondary:
            "ios.settings.adapter.details.secondary_confirm_hint"
        }
    }

    /// アダプターの全詳細行を順序通りに組み立てます。
    ///
    /// 責務: 共通の4行（方式・表示名称・識別子・接続状態）に、接続方式ごとの固有行を連結します。
    private static func buildRows(for adapter: DiscoveredAdapter) -> [DetailRow] {
        let commonRows: [DetailRow] = [
            DetailRow(
                id: "transport",
                titleKey: "settings.adapter.details.transport",
                value: .localizedKey(HomeConnectionStatus.transportBadgeKey(for: adapter.connectionTransport))
            ),
            DetailRow(
                id: "display_name",
                titleKey: "ios.settings.adapter.details.display_name",
                value: .literal(adapter.displayName)
            ),
            DetailRow(
                id: "identifier",
                titleKey: identifierTitleKey(for: adapter.connectionTransport),
                value: .literal(adapter.systemIdentifier),
                isMonospaced: true
            ),
            DetailRow(
                id: "connection_state",
                titleKey: "ios.settings.adapter.details.connection_state",
                value: .localizedKey(connectionStateKey(for: adapter.connectionState))
            )
        ]
        return commonRows + transportSpecificRows(for: adapter)
    }

    /// 接続方式ごとの固有メタデータ行を返します。
    ///
    /// 責務: BLE では広告情報、Bluetooth Classic ではメーカー・製品名、シリアルでは空配列へ振り分けます。
    private static func transportSpecificRows(for adapter: DiscoveredAdapter) -> [DetailRow] {
        switch adapter.connectionTransport {
        case .bluetoothLowEnergy:
            bleDetailRows(for: adapter)
        case .bluetoothClassic:
            classicDetailRows(for: adapter)
        case .serial:
            []
        }
    }

    /// BLE 候補向けのアドバタイズメント詳細行を返します。
    ///
    /// 責務: ローカル名称・Manufacturer Data 有無・Service UUID 一覧を行モデルへ変換します。
    private static func bleDetailRows(for adapter: DiscoveredAdapter) -> [DetailRow] {
        [
            DetailRow(
                id: "advertisement_local_name",
                titleKey: "ios.settings.adapter.details.advertisement_local_name",
                value: nonEmptyLiteralOrUnknown(adapter.advertisementLocalName)
            ),
            DetailRow(
                id: "manufacturer_data",
                titleKey: "ios.settings.adapter.details.manufacturer_data",
                value: .localizedKey(manufacturerDataKey(for: adapter.hasManufacturerData))
            ),
            DetailRow(
                id: "service_uuids",
                titleKey: "ios.settings.adapter.details.service_uuids",
                value: serviceIdentifiersValue(for: adapter.bluetoothServiceIdentifiers),
                isMonospaced: true
            )
        ]
    }

    /// Bluetooth Classic 候補向けのアクセサリーメタデータ行を返します。
    ///
    /// 責務: メーカー名と製品名を、未取得時のフォールバックキー付きで行モデルへ変換します。
    private static func classicDetailRows(for adapter: DiscoveredAdapter) -> [DetailRow] {
        [
            DetailRow(
                id: "manufacturer",
                titleKey: "settings.adapter.details.manufacturer",
                value: nonEmptyLiteralOrUnknown(adapter.manufacturerName)
            ),
            DetailRow(
                id: "product",
                titleKey: "settings.adapter.details.product",
                value: nonEmptyLiteralOrUnknown(adapter.productName)
            )
        ]
    }

    /// 任意文字列が空白以外の内容を持てばリテラル値、それ以外は取得不能キーを返します。
    ///
    /// 責務: 欠損・空文字をシステム未取得の共通文言キーへ正規化します。
    private static func nonEmptyLiteralOrUnknown(_ rawValue: String?) -> DetailValue {
        guard let rawValue else {
            return .localizedKey("settings.adapter.details.unknown")
        }
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .localizedKey("settings.adapter.details.unknown")
        }
        return .literal(trimmed)
    }

    /// Manufacturer Data の有無を表すローカライズキーを返します。
    ///
    /// 責務: `Bool?` の3状態を「あり」「なし」「取得不能」の文言キーへ変換します。
    private static func manufacturerDataKey(for hasManufacturerData: Bool?) -> String {
        guard let hasManufacturerData else {
            return "settings.adapter.details.unknown"
        }
        return hasManufacturerData
            ? "ios.settings.adapter.details.available"
            : "ios.settings.adapter.details.not_available"
    }

    /// Service UUID 一覧の表示値を組み立てます。
    ///
    /// 責務: 空配列なら取得不能キー、非空なら改行区切りのリテラル文字列を返します。
    private static func serviceIdentifiersValue(for identifiers: [String]) -> DetailValue {
        guard !identifiers.isEmpty else {
            return .localizedKey("settings.adapter.details.unknown")
        }
        return .literal(identifiers.joined(separator: "\n"))
    }
}
