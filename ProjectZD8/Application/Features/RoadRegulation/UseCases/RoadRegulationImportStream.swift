import Foundation

/// 交通規制データの取り込み事象の流れと、作り手の完了待機をまとめた値です。
///
/// 消費側が流れを取り消した直後でも、`waitUntilFinished` を待つことで裏の取り込み手順(`pipeline.run`)の
/// 後始末(`discard`・一時ファイル削除)が完了するまで待機できます。
nonisolated struct RoadRegulationImportStream: Sendable {
    /// 進捗と完了の事象の流れ。
    let events: AsyncThrowingStream<RoadRegulationImportEvent, any Error>
    /// 裏で動く作り手の Task が完全に終わるまで待つ処理。
    let waitUntilFinished: @Sendable () async -> Void
}
