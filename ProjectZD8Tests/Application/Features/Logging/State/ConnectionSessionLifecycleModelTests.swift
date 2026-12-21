import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 接続セッションの開始、車両関連付け、終了を検証します。
@MainActor
final class ConnectionSessionLifecycleModelTests: XCTestCase {
    /// HOME開始から車両確定と無応答終了までを同じセッションIDへ保存します。
    ///
    /// 責務: 1回の接続ライフサイクルが安定IDを維持して終端されることを確認します。
    func testLifecycleKeepsSessionIDWhileBindingVehicleAndEnding() throws {
        let repository = RecordingConnectionSessionRepository()
        let sessionID = ConnectionSessionID(rawValue: UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!)
        let startedAt = Date(timeIntervalSince1970: 100)
        let endedAt = Date(timeIntervalSince1970: 200)
        var dates = [startedAt, endedAt].makeIterator()
        var historyChangeCount = 0
        let acquisitionDevice = ConnectionSessionAcquisitionDevice(platform: .iPad, name: "iPad Pro")
        let model = ConnectionSessionLifecycleModel(
            repository: repository,
            now: { dates.next()! },
            makeID: { sessionID },
            acquisitionDevice: acquisitionDevice,
            historyDidChange: { historyChangeCount += 1 }
        )
        let vehicle = VehicleProfile(
            id: VehicleID(rawValue: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!),
            vin: "TESTVIN",
            name: "BRZ"
        )

        model.send(.accountIdentifierChanged("account"))
        model.send(.startRequested)
        model.send(.vehicleResolved(vehicle))
        model.send(.distanceObserved(.init(source: .odometer, kilometers: 12_345.6)))
        model.send(.distanceObserved(.init(source: .odometer, kilometers: 12_346.8)))
        model.send(.endRequested(.vehicleNoResponse))

        let saved = try XCTUnwrap(repository.storage[sessionID.rawValue])
        XCTAssertEqual(saved.id, sessionID)
        XCTAssertEqual(saved.vehicle?.id, vehicle.id)
        XCTAssertEqual(saved.startedAt, startedAt)
        XCTAssertEqual(saved.endedAt, endedAt)
        XCTAssertEqual(saved.endReason, .vehicleNoResponse)
        XCTAssertEqual(saved.acquisitionDevice, acquisitionDevice)
        XCTAssertEqual(saved.startingOdometerKilometers, 12_345.6)
        XCTAssertEqual(saved.endingOdometerKilometers, 12_346.8)
        XCTAssertEqual(try XCTUnwrap(saved.recordedDistanceKilometers), 1.2, accuracy: 0.000_1)
        XCTAssertEqual(saved.status, .interrupted)
        XCTAssertNil(model.activeSession)
        XCTAssertEqual(historyChangeCount, 5)
    }

    /// 無効な累積走行距離をセッションへ保存しません。
    ///
    /// 責務: 非有限値と負値が走行距離差分へ混入しないことを確認します。
    func testInvalidOdometerObservationsRemainUnsupported() throws {
        let repository = RecordingConnectionSessionRepository()
        let model = ConnectionSessionLifecycleModel(repository: repository)

        model.send(.accountIdentifierChanged("account"))
        model.send(.startRequested)
        model.send(.distanceObserved(.init(source: .odometer, kilometers: -.infinity)))
        model.send(.distanceObserved(.init(source: .distanceSinceCodesCleared, kilometers: -1)))

        let session = try XCTUnwrap(model.activeSession)
        XCTAssertNil(session.startingOdometerKilometers)
        XCTAssertNil(session.endingOdometerKilometers)
        XCTAssertNil(session.recordedDistanceKilometers)
    }

    /// コード消去後走行距離を代替記録し、総走行距離取得後は優先元を固定します。
    ///
    /// 責務: PID 31からPID A6へ昇格したセッションが低優先PIDへ戻らないことを確認します。
    func testOdometerSupersedesDistanceSinceCodesCleared() throws {
        let repository = RecordingConnectionSessionRepository()
        let model = ConnectionSessionLifecycleModel(repository: repository)

        model.send(.accountIdentifierChanged("account"))
        model.send(.startRequested)
        model.send(.distanceObserved(.init(source: .distanceSinceCodesCleared, kilometers: 1_000)))
        model.send(.distanceObserved(.init(source: .distanceSinceCodesCleared, kilometers: 1_001.5)))
        model.send(.distanceObserved(.init(source: .odometer, kilometers: 30_000)))
        model.send(.distanceObserved(.init(source: .distanceSinceCodesCleared, kilometers: 1_002)))
        model.send(.distanceObserved(.init(source: .odometer, kilometers: 30_000.8)))

        let session = try XCTUnwrap(model.activeSession)
        XCTAssertEqual(session.startingOdometerKilometers, 30_000)
        XCTAssertEqual(session.endingOdometerKilometers, 30_000.8)
        XCTAssertEqual(try XCTUnwrap(session.recordedDistanceKilometers), 0.8, accuracy: 0.000_1)
    }

    /// ZD8専用走行距離の取得元と型式をセッションへ保持します。
    ///
    /// 責務: 専用PIDの累積距離が標準PIDより優先され表示用型式とともに保存されることを確認します。
    func testVehicleSpecificOdometerPersistsModelCodeAndSupersedesStandardOdometer() throws {
        let repository = RecordingConnectionSessionRepository()
        let model = ConnectionSessionLifecycleModel(repository: repository)

        model.send(.accountIdentifierChanged("account"))
        model.send(.startRequested)
        model.send(.distanceObserved(.init(source: .odometer, kilometers: 30_000)))
        model.send(.distanceObserved(.init(source: .vehicleSpecificOdometer, kilometers: 30_100, vehicleModelCode: "ZD8")))
        model.send(.distanceObserved(.init(source: .odometer, kilometers: 30_001)))
        model.send(.distanceObserved(.init(source: .vehicleSpecificOdometer, kilometers: 30_101.2, vehicleModelCode: "ZD8")))

        let session = try XCTUnwrap(model.activeSession)
        XCTAssertEqual(session.startingOdometerKilometers, 30_100)
        XCTAssertEqual(session.endingOdometerKilometers, 30_101.2)
        XCTAssertEqual(try XCTUnwrap(session.recordedDistanceKilometers), 1.2, accuracy: 0.000_1)
        XCTAssertEqual(session.distanceSourceModelCode, "ZD8")
    }

    /// 総走行距離を取得できないセッションではコード消去後走行距離の差分を保持します。
    ///
    /// 責務: PID 31だけの有効な観測列を接続履歴の走行距離差分へ変換できることを確認します。
    func testDistanceSinceCodesClearedProvidesFallbackDistance() throws {
        let repository = RecordingConnectionSessionRepository()
        let model = ConnectionSessionLifecycleModel(repository: repository)

        model.send(.accountIdentifierChanged("account"))
        model.send(.startRequested)
        model.send(.distanceObserved(.init(source: .distanceSinceCodesCleared, kilometers: 500)))
        model.send(.distanceObserved(.init(source: .distanceSinceCodesCleared, kilometers: 502.4)))

        let session = try XCTUnwrap(model.activeSession)
        XCTAssertEqual(try XCTUnwrap(session.recordedDistanceKilometers), 2.4, accuracy: 0.000_1)
    }

    /// アプリ再開時に残った未終了セッションを接続中のまま復元しません。
    ///
    /// 責務: 以前の未終了セッションが異常終了へ回復されることを確認します。
    func testAccountActivationClosesPersistedUnfinishedSession() throws {
        let repository = RecordingConnectionSessionRepository()
        let session = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 50))
        repository.storage[session.id.rawValue] = session
        let recoveryDate = Date(timeIntervalSince1970: 75)
        let model = ConnectionSessionLifecycleModel(repository: repository, now: { recoveryDate })

        model.send(.accountIdentifierChanged("account"))

        let recovered = try XCTUnwrap(repository.storage[session.id.rawValue])
        XCTAssertEqual(recovered.endedAt, recoveryDate)
        XCTAssertEqual(recovered.endReason, .unexpectedTermination)
        XCTAssertEqual(recovered.status, .interrupted)
    }

    /// 自動アップロード設定がONの終了だけをアップロード要求として通知します。
    ///
    /// 責務: OFFとONで終了した2件のセッションからON時の1件だけを自動アップロード対象へ変換することを確認します。
    func testSessionEndRequestsUploadOnlyWhileAutomaticSettingIsEnabled() {
        let repository = RecordingConnectionSessionRepository()
        var uploadRequests: [ConnectionSessionID] = []
        let model = ConnectionSessionLifecycleModel(
            repository: repository,
            endedSessionUploadRequested: { uploadRequests.append($0.id) }
        )
        model.send(.accountIdentifierChanged("account"))

        model.send(.startRequested)
        model.send(.endRequested(.userDisconnected))
        XCTAssertTrue(uploadRequests.isEmpty)

        model.send(.automaticUploadChanged(true))
        model.send(.startRequested)
        let automaticallyUploadedID = model.activeSession?.id
        model.send(.endRequested(.userDisconnected))

        XCTAssertEqual(uploadRequests, [automaticallyUploadedID].compactMap { $0 })
    }

    /// 終了時に `lastEndedSession` を保持し、次セッション開始とアカウント切替で確実に消去します。
    ///
    /// 責務: Live Activity 用に終了済みセッションを保持しつつ、アカウント境界を跨いで前アカウント状態を残さないことを確認します。
    func testLastEndedSessionIsRetainedOnEndAndClearedOnNextStartAndAccountSwitch() throws {
        let repository = RecordingConnectionSessionRepository()
        let startedAt = Date(timeIntervalSince1970: 100)
        let endedAt = Date(timeIntervalSince1970: 250)
        var dates = [startedAt, endedAt, Date(timeIntervalSince1970: 300), Date(timeIntervalSince1970: 400)].makeIterator()
        let model = ConnectionSessionLifecycleModel(repository: repository, now: { dates.next() ?? Date(timeIntervalSince1970: 999) })

        model.send(.accountIdentifierChanged("account-1"))
        model.send(.startRequested)
        let firstID = try XCTUnwrap(model.activeSession?.id)
        model.send(.endRequested(.userDisconnected))

        XCTAssertNil(model.activeSession)
        XCTAssertEqual(model.lastEndedSession?.id, firstID)
        XCTAssertEqual(model.lastEndedSession?.startedAt, startedAt)
        XCTAssertEqual(model.lastEndedSession?.endedAt, endedAt)

        // 次のセッション開始で lastEndedSession がクリアされる
        model.send(.startRequested)
        XCTAssertNil(model.lastEndedSession)
        let secondID = try XCTUnwrap(model.activeSession?.id)
        model.send(.endRequested(.connectionLost))
        XCTAssertEqual(model.lastEndedSession?.id, secondID)

        // 別アカウント切替とサインアウトの両方で lastEndedSession がクリアされる
        model.send(.accountIdentifierChanged("account-2"))
        XCTAssertNil(model.lastEndedSession)

        model.send(.startRequested)
        model.send(.endRequested(.userDisconnected))
        XCTAssertNotNil(model.lastEndedSession)
        model.send(.accountIdentifierChanged(nil))
        XCTAssertNil(model.lastEndedSession)
    }
}

/// テスト用に接続セッションをメモリへ記録します。
private final class RecordingConnectionSessionRepository: ConnectionSessionRepository {
    /// セッションID単位の保存内容です。
    var storage: [UUID: ConnectionSession] = [:]

    /// 指定セッションをメモリへ保存します。
    ///
    /// 責務: 1件の接続セッションをテスト用辞書へ記録します。
    /// - Parameter session: 記録する接続セッション。
    func save(_ session: ConnectionSession) throws {
        storage[session.id.rawValue] = session
    }

    /// 指定アカウントのセッションを新しい順で返します。
    ///
    /// 責務: テスト用辞書から1件のアカウントに属する履歴を抽出します。
    /// - Parameter accountIdentifier: 取得対象のアカウント識別子。
    /// - Returns: 開始日時が新しい順の接続セッション。
    func sessions(for accountIdentifier: String) throws -> [ConnectionSession] {
        storage.values
            .filter { $0.accountIdentifier == accountIdentifier }
            .sorted { $0.startedAt > $1.startedAt }
    }
}
