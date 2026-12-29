import Foundation

/// `ATDPN` 応答から分類される ELM/STN OBD プロトコル系統です。
nonisolated enum ELM327ProtocolFamily: Equatable, Sendable {
    /// ISO 15765-4 CAN（プロトコル番号 `6`, `7`, `8`, `9`, `B`, `C`）です。
    case can
    /// CAN 以外の従来プロトコル（プロトコル番号 `1`〜`5`）です。
    case nonCAN
    /// 未確定・`0`（Auto 未検出）・コマンド拒否または不明な応答です。
    case unknown

    /// 既知の `ATDPN` プロトコル番号と系統の対応表です。
    private static let protocolByCode: [Character: ELM327ProtocolFamily] = [
        "0": .unknown,
        "1": .nonCAN, "2": .nonCAN, "3": .nonCAN, "4": .nonCAN, "5": .nonCAN,
        "6": .can, "7": .can, "8": .can, "9": .can, "B": .can, "C": .can
    ]

    /// 応答行の拒否・エラーキーワードです。
    private static let errorKeywords = ["ERROR", "NO DATA", "UNABLE"]

    /// `ATDPN` 応答文字列からプロトコル系統を初期化します。
    ///
    /// 責務: `ATDPN` の加工前応答からプロトコル系統を生成します。
    /// - Parameter atdpnResponse: プロンプトを除いた `ATDPN` 応答文字列。
    init(atdpnResponse: String) {
        self = Self.classify(atdpnResponse: atdpnResponse)
    }

    /// `ATDPN` コマンドの加工前応答からプロトコル系統を判定します。
    ///
    /// 責務: `ATDPN` 応答文字列から先頭 `A` を除いたプロトコル番号を取り出し、CAN / 非 CAN / 不明へ分類します。
    /// - Parameter response: プロンプトを除いた `ATDPN` 応答文字列。
    /// - Returns: 判定されたプロトコル系統。
    static func classify(atdpnResponse response: String) -> ELM327ProtocolFamily {
        let lines = ELM327ResponseLines.normalizedLines(of: response)
        for line in lines where line != ELM327Command.protocolDescriptionNumber.rawValue {
            if let family = classifyNormalizedToken(line) {
                return family
            }
        }
        return .unknown
    }

    /// 正規化済み 1 行をプロトコル系統へ分類します。
    ///
    /// 責務: 1 行の `ATDPN` 応答トークンから既知プロトコル番号を抽出し、該当しなければ `nil` を返します。
    /// - Parameter token: 大文字化・前後空白除去済みの応答行。
    /// - Returns: 分類結果。`ATDPN` の有効な番号表現でない場合は `nil`。
    private static func classifyNormalizedToken(_ token: String) -> ELM327ProtocolFamily? {
        if token == "?" || errorKeywords.contains(where: token.contains) {
            return .unknown
        }
        let stripped = stripAutoPrefix(token)
        guard stripped.count == 1, let code = stripped.first else { return nil }
        return protocolByCode[code]
    }

    /// 自動プロトコル選択を示す先頭 `A` を取り除きます。
    ///
    /// 責務: 2 文字の自動プロトコル表記（例: `A6`）から末尾 1 文字のプロトコル番号を取り出します。
    /// - Parameter token: 正規化済み応答行。
    /// - Returns: 先頭 `A` 除去後の文字列。
    private static func stripAutoPrefix(_ token: String) -> String {
        guard token.count == 2, token.hasPrefix("A") else { return token }
        return String(token.dropFirst())
    }
}
