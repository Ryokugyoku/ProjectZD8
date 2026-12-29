import Foundation

/// 解析結果キャッシュのJSON直列化およびLZFSE圧縮・展開を共通規約で提供します。
///
/// サブ秒を含む `Date` の指紋不一致を防ぐため `.iso8601` を禁止し、
/// すべての `JSONEncoder` / `JSONDecoder` で `.deferredToDate` を統一使用します。
nonisolated enum AnalysisSessionCacheCodec {
    /// 符号化・圧縮・展開時の失敗理由です。
    enum CodecError: Error, Equatable, Sendable {
        /// LZFSE圧縮に失敗しました。
        case compressionFailed
        /// LZFSE展開に失敗しました（破損または空データ）。
        case decompressionFailed
    }

    /// 決定論的出力とサブ秒精度維持を設定した `JSONEncoder` を生成します。
    ///
    /// 責務: `.deferredToDate` による高精度日時表現とキー昇順のJSONエンコーダを返します。
    /// - Returns: キャッシュ規約準拠の `JSONEncoder`。
    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .deferredToDate
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    /// サブ秒精度維持を設定した `JSONDecoder` を生成します。
    ///
    /// 責務: `makeEncoder()` と対称となる `.deferredToDate` 設定のJSONデコーダを返します。
    /// - Returns: キャッシュ規約準拠の `JSONDecoder`。
    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .deferredToDate
        return decoder
    }

    /// 値をキャッシュ規約のJSONバイト列へ符号化します。
    ///
    /// 責務: `.deferredToDate` と非有限浮動小数点拒否により安全なJSONバイト列を生成します。
    /// - Parameter value: 符号化対象の値。
    /// - Returns: JSONバイト列。
    /// - Throws: `Double` の非有限値混入などによるエンコードエラー。
    static func encodeJSON<Value: Encodable>(_ value: Value) throws -> Data {
        try makeEncoder().encode(value)
    }

    /// キャッシュ規約のJSONバイト列を指定の型へ復号します。
    ///
    /// 責務: `.deferredToDate` 規約でJSONから値を復元します。
    /// - Parameters:
    ///   - type: 復号先の型。
    ///   - data: JSONバイト列。
    /// - Returns: 復号された値。
    /// - Throws: 不正JSONまたは型不一致によるデコードエラー。
    static func decodeJSON<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        try makeDecoder().decode(type, from: data)
    }

    /// バイト列をLZFSE形式で圧縮します。
    ///
    /// 責務: ペイロードの永続化サイズを抑えるためLZFSE圧縮を適用します。
    /// - Parameter data: 圧縮前のバイト列。
    /// - Returns: LZFSE圧縮後のバイト列。
    /// - Throws: 圧縮に失敗した場合は `CodecError.compressionFailed`。
    static func compress(_ data: Data) throws -> Data {
        do {
            return try (data as NSData).compressed(using: .lzfse) as Data
        } catch {
            throw CodecError.compressionFailed
        }
    }

    /// LZFSE圧縮されたバイト列を展開します。
    ///
    /// 責務: 空データや破損データを拒否しつつLZFSEバイト列を元のバイト列へ展開します。
    /// - Parameter data: LZFSE圧縮済みバイト列。
    /// - Returns: 展開後のバイト列。
    /// - Throws: 空データまたは展開失敗時は `CodecError.decompressionFailed`。
    static func decompress(_ data: Data) throws -> Data {
        guard !data.isEmpty else {
            throw CodecError.decompressionFailed
        }
        do {
            return try (data as NSData).decompressed(using: .lzfse) as Data
        } catch {
            throw CodecError.decompressionFailed
        }
    }

    /// 値をJSON符号化してからLZFSE圧縮します。
    ///
    /// 責務: 任意の `Encodable` 値をキャッシュ保存用の圧縮バイト列へ一括変換します。
    /// - Parameter value: 符号化および圧縮する値。
    /// - Returns: LZFSE圧縮済みのJSONバイト列。
    /// - Throws: JSON符号化またはLZFSE圧縮の失敗。
    static func encodeCompressed<Value: Encodable>(_ value: Value) throws -> Data {
        let jsonData = try encodeJSON(value)
        return try compress(jsonData)
    }

    /// LZFSE圧縮バイト列を展開してからJSON復号します。
    ///
    /// 責務: 保存済み圧縮BLOBを指定型へ一括復元します。
    /// - Parameters:
    ///   - type: 復号先の型。
    ///   - data: LZFSE圧縮済みJSONバイト列。
    /// - Returns: 復元された値。
    /// - Throws: LZFSE展開またはJSON復号の失敗。
    static func decodeCompressed<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        let jsonData = try decompress(data)
        return try decodeJSON(type, from: jsonData)
    }
}
