import Foundation
import ZD8Domain

/// 全体解析ハブの永続キャッシュ1セッション分の生データ表現です。
nonisolated struct AnalysisWorkspaceCachePayload: Equatable, Sendable {
    /// 対象の接続セッション識別子です。
    let sessionID: ConnectionSessionID
    /// セッション指紋をJSON文字列へ符号化した表現です。
    let fingerprintJSON: String
    /// 解析済み中間データをシリアライズした非圧縮JSONバイト列です。
    let payloadData: Data

    /// セッション識別子・指紋JSON・非圧縮ペイロードから永続キャッシュ表現を生成します。
    ///
    /// 責務: アプリケーション層と永続化境界の間で、型非依存の指紋JSONと中間解析ペイロードを受け渡します。
    /// - Parameters:
    ///   - sessionID: 対象の接続セッション識別子。
    ///   - fingerprintJSON: 指紋データを表す非空のJSON文字列。
    ///   - payloadData: LZFSE圧縮前のシリアライズ済み解析ペイロード。
    init(sessionID: ConnectionSessionID, fingerprintJSON: String, payloadData: Data) {
        self.sessionID = sessionID
        self.fingerprintJSON = fingerprintJSON
        self.payloadData = payloadData
    }
}
