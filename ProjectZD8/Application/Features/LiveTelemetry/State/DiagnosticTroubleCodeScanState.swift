import Foundation
import ZD8Domain

/// 故障コード（DTC）単発読取の表示状態です。
///
/// ライブ取得の `phase` や `failureKey` とは独立して保持し、再読取中の前回結果維持や部分異常表示を支えます。
enum DiagnosticTroubleCodeScanState: Equatable, Sendable {
    /// まだ単発読取を実行していない初期状態です。
    case idle
    /// 故障コードとフリーズフレームを読み取っている状態です。再読取時は直前スナップショットを保持します。
    case scanning(previousSnapshot: DiagnosticTroubleCodeSnapshot?)
    /// 読取が完了し、各サービスの結果とコード一覧を保持している状態です。
    case loaded(DiagnosticTroubleCodeSnapshot)
    /// 読取自体が通信失敗・回復中拒否等で完了できなかった状態です。再試行前に前回結果があれば保持します。
    case failed(failureKey: String, previousSnapshot: DiagnosticTroubleCodeSnapshot?)

    /// 読取を実行中かどうかです。
    var isScanning: Bool {
        if case .scanning = self { return true }
        return false
    }

    /// 画面上に表示できる最新または直前のスナップショットです。未取得時は `nil` です。
    var snapshot: DiagnosticTroubleCodeSnapshot? {
        switch self {
        case .idle:
            nil
        case let .scanning(previousSnapshot):
            previousSnapshot
        case let .loaded(snapshot):
            snapshot
        case let .failed(_, previousSnapshot):
            previousSnapshot
        }
    }

    /// 読取失敗時のローカライズキーです。失敗状態以外では `nil` です。
    var failureKey: String? {
        if case let .failed(failureKey, _) = self {
            return failureKey
        }
        return nil
    }
}
