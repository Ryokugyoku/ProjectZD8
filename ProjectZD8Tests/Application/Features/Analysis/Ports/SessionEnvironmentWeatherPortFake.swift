import Foundation
@testable import ProjectZD8
import ZD8Domain

/// `Analysis` Feature テスト用の走行環境ポート Fake です。
@MainActor
final class SessionEnvironmentWeatherPortFake: SessionEnvironmentWeatherPort {
    /// ポート呼び出しの種別です。
    enum Method: Equatable {
        case loadSaved
        case fetchAndSaveIfMissing
    }

    /// 呼び出し履歴の 1 件です。
    struct Call: Equatable {
        /// 呼び出されたメソッド種別です。
        let method: Method
        /// セッション ID です。
        let sessionID: ConnectionSessionID
        /// アカウント識別子です。
        let accountIdentifier: String
    }

    /// 待機ゲート（遅延や競合テスト用）です。
    let gate = DrivingRouteLoadGate()
    /// `loadSaved` の応答結果です。
    var savedResults: [ConnectionSessionID: SessionEnvironmentWeatherResult] = [:]
    /// `fetchAndSaveIfMissing` の応答結果です。
    var fetchResults: [ConnectionSessionID: SessionEnvironmentWeatherResult] = [:]
    /// 呼ばれた順の記録です。
    private(set) var calls: [Call] = []

    /// Fake を生成します。
    ///
    /// 責務: 空の応答と履歴で初期化します。
    init() {}

    /// 保存済みデータを読み込みます。
    ///
    /// 責務: 呼び出しを記録し、ゲート待機後に設定済みの結果を返します。
    nonisolated func loadSaved(sessionID: ConnectionSessionID, accountIdentifier: String) async -> SessionEnvironmentWeatherResult {
        await MainActor.run {
            calls.append(Call(method: .loadSaved, sessionID: sessionID, accountIdentifier: accountIdentifier))
        }
        await gate.waitIfHeld(sessionID)
        return await MainActor.run {
            savedResults[sessionID] ?? .unavailable(.notFetchedYet)
        }
    }

    /// 未取得の場合のみ 1 回取得して保存します。
    ///
    /// 責務: 呼び出しを記録し、ゲート待機後に設定済みの結果を返します。
    nonisolated func fetchAndSaveIfMissing(sessionID: ConnectionSessionID, accountIdentifier: String) async -> SessionEnvironmentWeatherResult {
        await MainActor.run {
            calls.append(Call(method: .fetchAndSaveIfMissing, sessionID: sessionID, accountIdentifier: accountIdentifier))
        }
        await gate.waitIfHeld(sessionID)
        return await MainActor.run {
            fetchResults[sessionID] ?? .unavailable(.offlineOrFailed)
        }
    }

    /// 指定アカウントの進行中作業をキャンセルします。
    ///
    /// 責務: プロトコル準拠用の空実装です。
    nonisolated func cancelWork(for accountIdentifier: String) async {}

    /// 全アカウントの進行中作業をキャンセルします。
    ///
    /// 責務: プロトコル準拠用の空実装です。
    nonisolated func cancelAllWork() async {}
}
