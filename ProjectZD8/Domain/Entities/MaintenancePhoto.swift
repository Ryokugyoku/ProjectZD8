import Foundation

/// 整備記録に添付する写真エビデンスです。
///
/// 画像データが空の写真は「画像をまだ取得できていない」ことを表し、JSON には `data` を書きません。
nonisolated public struct MaintenancePhoto: Identifiable, Equatable, Codable, Sendable {
    /// 写真を同期先でも識別する安定IDです。
    public let id: UUID
    /// 写真の画像データです。空なら画像をまだ取得できていません。
    public let data: Data
    /// 写真が示す内容の説明です。
    public var caption: String
    /// 写真を記録へ追加した日時です。
    public let capturedAt: Date

    /// 符号化するキーです。
    private enum CodingKeys: String, CodingKey {
        case id, data, caption, capturedAt
    }

    /// 画像データが手元にあるかを示します。空は「画像をまだ取得できていない」を表します。
    public var hasImageData: Bool { !data.isEmpty }

    /// 画像データを説明付きの整備エビデンスへ変換します。
    ///
    /// 責務: 1枚の画像を追跡可能な整備写真として生成します。
    public init(id: UUID = UUID(), data: Data, caption: String = "", capturedAt: Date = Date()) {
        self.id = id
        self.data = data
        self.caption = caption
        self.capturedAt = capturedAt
    }

    /// JSON から復号します。`data` が無ければ空の `Data` にします。
    ///
    /// 責務: 画像を含む旧形式と画像を含まない新形式の両方を読みます。
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        data = try container.decodeIfPresent(Data.self, forKey: .data) ?? Data()
        caption = try container.decode(String.self, forKey: .caption)
        capturedAt = try container.decode(Date.self, forKey: .capturedAt)
    }

    /// JSON へ符号化します。`data` が空なら書きません。
    ///
    /// 責務: 画像が無い写真は説明と ID だけを残します。
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        if hasImageData {
            try container.encode(data, forKey: .data)
        }
        try container.encode(caption, forKey: .caption)
        try container.encode(capturedAt, forKey: .capturedAt)
    }
}
