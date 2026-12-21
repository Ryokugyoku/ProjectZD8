import Foundation
@testable import ProjectZD8
import ZD8Domain

/// `DrivingEnvironmentLocationTrackPort` のテストダブルです。
nonisolated final class DrivingEnvironmentLocationTrackFake: DrivingEnvironmentLocationTrackPort, @unchecked Sendable {
    private let lock = NSLock()
    private var tracksBySessionID: [ConnectionSessionID: [LocationFix]] = [:]
    private var _loadError: (any Error)?
    private var _requestedSessionIDs: [ConnectionSessionID] = []

    /// 読込に失敗させるエラーです。
    var loadError: (any Error)? {
        get { lock.withLock { _loadError } }
        set { lock.withLock { _loadError = newValue } }
    }

    /// 読込が要求されたセッション ID 履歴です。
    var requestedSessionIDs: [ConnectionSessionID] {
        lock.withLock { _requestedSessionIDs }
    }

    /// 初期化します。
    ///
    /// 責務: 空の軌跡辞書で初期化します。
    init() {}

    /// 指定セッションの位置観測列を設定します。
    ///
    /// 責務: テスト対象のセッションが返す位置軌跡を登録します。
    func setTrack(_ fixes: [LocationFix], for sessionID: ConnectionSessionID) {
        lock.withLock {
            tracksBySessionID[sessionID] = fixes
        }
    }

    /// 指定セッションの位置観測列を読み込みます。
    ///
    /// 責務: 要求履歴を記録し、エラーまたは登録済み位置観測列を返します。
    func loadTrack(sessionID: ConnectionSessionID, accountIdentifier: String) async throws -> [LocationFix] {
        let error: (any Error)? = lock.withLock {
            _requestedSessionIDs.append(sessionID)
            return _loadError
        }
        if let error {
            throw error
        }
        return lock.withLock { tracksBySessionID[sessionID] ?? [] }
    }
}
