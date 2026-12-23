import Foundation

/// NHTSA vPIC 照会等で使用する 17 桁 VIN の入力正規化と形式検証を担う純粋ロジックです。
enum VehicleSpecificationVINValidation {
    /// VIN 入力の検証状態です。
    enum Status: Equatable, Sendable {
        /// 未入力または空白のみの状態です。
        case empty
        /// 英数字以外、または VIN 禁則文字（`I` / `O` / `Q`）を含む状態です。
        case invalidCharacters
        /// 使用可能文字のみで構成されているが 17 桁ではない状態です（現在の文字数を保持）。
        case invalidLength(Int)
        /// 正規化済みの有効な 17 桁 VIN です。
        case valid(String)
    }

    /// 米国・ISO 規格の VIN で許容される文字集合（`I` / `O` / `Q` を除く英大文字・数字）です。
    private static let allowedScalars = CharacterSet(charactersIn: "ABCDEFGHJKLMNPRSTUVWXYZ0123456789")
    /// 正規化後の規定桁数です。
    static let requiredLength = 17

    /// ユーザー入力の前後空白除去・全角半角変換・大文字化を行います。
    ///
    /// 責務: 入力欄やフォーム値から比較・検証用の統一 VIN 文字列を生成します。
    /// - Parameter rawVIN: 入力された生の VIN 文字列。
    /// - Returns: トリム・半角大文字化済みの文字列。
    static func normalizeInput(_ rawVIN: String) -> String {
        let trimmed = rawVIN.trimmingCharacters(in: .whitespacesAndNewlines)
        let halfwidth = trimmed.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? trimmed
        return halfwidth.uppercased()
    }

    /// 入力された VIN 文字列の形式（禁則文字・桁数・有効性）を判定します。
    ///
    /// 責務: 未入力・不正文字・桁数不一致・有効 VIN を明確に区別し、UI のリアルタイム案内へ引き渡します。
    /// - Parameter rawVIN: 検証対象の VIN 文字列。
    /// - Returns: 判定結果を表す `Status`。
    static func validate(_ rawVIN: String) -> Status {
        let normalized = normalizeInput(rawVIN)
        guard !normalized.isEmpty else {
            return .empty
        }
        guard normalized.unicodeScalars.allSatisfy({ allowedScalars.contains($0) }) else {
            return .invalidCharacters
        }
        guard normalized.count == requiredLength else {
            return .invalidLength(normalized.count)
        }
        return .valid(normalized)
    }

    /// 有効な 17 桁 VIN の場合のみ正規化済み文字列を返し、不正時は `nil` を返します。
    ///
    /// 責務: 外部 NHTSA vPIC 照会前に不適格な VIN 送信を確実に抑止します。
    /// - Parameter rawVIN: 検証対象の VIN 文字列。
    /// - Returns: 検証を通過した 17 桁 VIN。非該当時は `nil`。
    static func normalizedValidVIN(_ rawVIN: String) -> String? {
        guard case let .valid(normalized) = validate(rawVIN) else {
            return nil
        }
        return normalized
    }

    /// 検証状態に対応するフィードバック文言のローカライズキーを返します。
    ///
    /// 責務: UI 上で入力直下に表示する検証ガイド文言キーを一貫して解決します。
    /// - Parameter status: VIN 検証状態。
    /// - Returns: ローカライズキー。未入力時は `nil`。
    static func feedbackKey(for status: Status) -> String? {
        switch status {
        case .empty:
            return nil
        case .invalidCharacters:
            return "garage.spec_lookup.nhtsa.vin_invalid_characters"
        case .invalidLength:
            return "garage.spec_lookup.nhtsa.vin_invalid_length"
        case .valid:
            return "garage.spec_lookup.nhtsa.vin_valid"
        }
    }

    /// 現在の VIN 入力で NHTSA vPIC 照会を実行できるかを返します。
    ///
    /// 責務: 有効な 17 桁 VIN が入力されている場合のみ明示照会ボタンを活性化します。
    /// - Parameter rawVIN: 検証対象の VIN 文字列。
    /// - Returns: 照会可能なら `true`。
    static func isReadyForLookup(_ rawVIN: String) -> Bool {
        normalizedValidVIN(rawVIN) != nil
    }
}
