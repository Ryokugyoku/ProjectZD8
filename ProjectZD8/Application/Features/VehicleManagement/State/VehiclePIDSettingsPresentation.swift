import Foundation
import ZD8Domain

/// iOS / macOS 共通で PID 設定シートの表示判定・候補ラベル整形・再探索制御を担う純粋ロジックです。
enum VehiclePIDSettingsPresentation {
    /// 重複グループ内候補の短縮表示ラベル種別です。
    enum CandidateLabel: Equatable, Sendable {
        /// 標準 PID 候補の短縮ラベルです。
        case standard(code: String)
        /// 車種専用 PID 候補の短縮ラベルです。
        case vehicleSpecific(modelCode: String, code: String)
    }

    /// シート内インラインバナーとして表示する再探索結果の種別です。
    enum ReprobeBanner: Equatable, Sendable {
        /// 再探索失敗・不可エラーです。
        case error(String)
        /// 再探索完了等の通知です。
        case notice(String)
    }

    /// PID 設定画面カテゴリの SF Symbol 名を返します。
    ///
    /// 責務: `LiveTelemetry` への Feature 間依存を持たずに、5 系統およびその他・未分類に対応するアイコン名を自己完結で返します。
    /// - Parameter category: シンボルを取得する PID 設定カテゴリ。
    /// - Returns: カテゴリに対応する SF Symbol 名。
    static func categorySymbol(for category: VehiclePIDSettingsCategory) -> String {
        category.symbolName
    }

    /// Service/PID/ヘッダー要求をピッカー向けの短い 16 進識別子へ変換します。
    ///
    /// 責務: 標準 1 バイト PID は `01:0C`、拡張 2 バイト DID は `22:1029`、ヘッダー付きは `7B0·22:1029` へ整形します。
    /// - Parameter request: 整形対象の OBD 要求。
    /// - Returns: 等幅表示向けの短縮コード文字列。
    static func shortRequestCode(_ request: OBDPIDRequest) -> String {
        let isExtended = request.service == 0x22 || request.pid > 0xFF
        let pidHex = isExtended
            ? String(format: "%04X", request.pid)
            : String(format: "%02X", request.pid)
        let base = String(format: "%02X:%@", request.service, pidHex)
        guard let header = request.header else { return base }
        return String(format: "%03X·%@", header, base)
    }

    /// 重複グループ内の 1 候補に対する表示ラベル種別を返します。
    ///
    /// 責務: 車種専用 PID か標準 PID かを判定し、型式コードと短縮 16 進コードを組み合わせて返します。
    /// - Parameter candidate: 重複グループ内の候補。
    /// - Returns: View 側で `LocalizedStringKey` に変換できるラベル種別。
    static func candidateLabel(for candidate: VehiclePIDCanonicalMetricGroup.Candidate) -> CandidateLabel {
        let code = shortRequestCode(candidate.id)
        if candidate.item.isVehicleSpecific,
           let modelCode = VehicleConnectionMatchingPolicy().normalizedModelCode(candidate.item.vehicleModelCode) {
            return .vehicleSpecific(modelCode: modelCode, code: code)
        }
        return .standard(code: code)
    }

    /// 手動 PID 再探索ボタンを有効化できるかを判定します。
    ///
    /// 責務: 対象車両が確定しており、非記録中かつ再探索が進行中でない場合のみ操作を許可します。
    /// - Parameters:
    ///   - vehicleID: 対象車両識別子。
    ///   - isConnectionActive: 接続または走行記録が進行中かどうか。
    ///   - isReprobingPIDs: 再探索処理が現在進行中かどうか。
    /// - Returns: 再探索を実行可能な場合は `true`。
    static func canTriggerReprobe(
        vehicleID: VehicleID?,
        isConnectionActive: Bool,
        isReprobingPIDs: Bool
    ) -> Bool {
        vehicleID != nil && !isConnectionActive && !isReprobingPIDs
    }

    /// 再探索のエラー／通知キーからシート内インラインバナー種別を解決します。
    ///
    /// 責務: エラー優先で空文字を除外し、シート内表示専用のバナー種別を返します。
    /// - Parameters:
    ///   - errorKey: エラー用ローカライズキー。
    ///   - noticeKey: 完了通知用ローカライズキー。
    /// - Returns: 表示すべきインラインバナー。不要時は `nil`。
    static func inlineStatusBanner(
        errorKey: String?,
        noticeKey: String?
    ) -> ReprobeBanner? {
        if let errorKey = normalizedKey(errorKey) {
            return .error(errorKey)
        }
        if let noticeKey = normalizedKey(noticeKey) {
            return .notice(noticeKey)
        }
        return nil
    }

    /// 環境 Locale に追従した PID 名称検索用の解決クロージャを返します。
    ///
    /// 責務: View 内で `String(localized:)` を直呼びせず、`GaragePresentationContent.resolvedBundle(for:)` 経由で名称検索を行えるようにします。
    /// - Parameter locale: 現在の SwiftUI 環境ロケール。
    /// - Returns: ローカライズキーを現在ロケールの文字列へ解決するクロージャ。
    static func localizedNameResolver(for locale: Locale) -> (String) -> String {
        let bundle = GaragePresentationContent.resolvedBundle(for: locale)
        return { key in
            bundle.localizedString(forKey: key, value: nil, table: nil)
        }
    }

    /// 空文字や空白のみのローカライズキーを `nil` へ正規化します。
    ///
    /// 責務: 無効な空バナーの描画を防ぎます。
    private static func normalizedKey(_ rawKey: String?) -> String? {
        guard let trimmed = rawKey?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
