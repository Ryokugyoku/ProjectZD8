#if os(iOS)
import SwiftUI
import UIKit
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `IOSRecordingSessionActivityDriver` の前面判定フォールバック・`lastEndedSession` 参照・`consumedEndedSessionID` クリア・BG 車両再解決を検証します。
@MainActor
final class IOSRecordingSessionActivityDriverTests: XCTestCase {
    private var telemetryFixture: LiveTelemetryModelFixture?

    override func tearDown() async throws {
        await telemetryFixture?.tearDown()
        telemetryFixture = nil
        try await super.tearDown()
    }

    /// テスト用の観測元モデルとドライバー一式を構築します。
    ///
    /// 責務: 実物の `ConnectionSessionLifecycleModel`・`VehicleManagementModel`・`LiveTelemetryModel` と `SessionActivityPortSpy` を接続します。
    private func makeSubject(
        vehicleRepository: AccountScopedVehicleRepositoryFake? = nil,
        sessionStartDate: Date = Date(timeIntervalSince1970: 500),
        sessionEndDate: Date = Date(timeIntervalSince1970: 680)
    ) -> (
        driver: IOSRecordingSessionActivityDriver,
        activity: SessionActivityPortSpy,
        photos: SessionActivityVehiclePhotoPortSpy,
        lifecycle: ConnectionSessionLifecycleModel,
        telemetry: LiveTelemetryModelFixture,
        vehicleManagement: VehicleManagementModel
    ) {
        let resolvedVehicleRepository = vehicleRepository ?? AccountScopedVehicleRepositoryFake()
        let activity = SessionActivityPortSpy()
        let photos = SessionActivityVehiclePhotoPortSpy()
        let diagnostics = RecordingSessionActivityDiagnosticsSpy()
        let telemetry = LiveTelemetryModelFixture(catalog: LiveTelemetryTestDefinitions.standard([0x0C, 0x0D]))
        telemetryFixture = telemetry
        var dates = [sessionStartDate, sessionEndDate, Date(timeIntervalSince1970: 900), Date(timeIntervalSince1970: 1_200)].makeIterator()
        let lifecycle = ConnectionSessionLifecycleModel(
            repository: SavingConnectionSessionRepositorySpy(),
            now: { dates.next() ?? Date(timeIntervalSince1970: 2_000) }
        )
        lifecycle.send(.accountIdentifierChanged("driver-test-account"))
        let vehicleManagement = VehicleManagementModel(
            state: VehicleManagementState(),
            repository: resolvedVehicleRepository,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(identification: DemoVehicleIdentificationAdapter()),
            photoImporter: ObservedVINRegistrationPhotoImportStub()
        )
        let useCase = RecordingSessionActivityUseCase(
            activity: activity,
            photos: photos,
            diagnostics: diagnostics,
            now: { Date(timeIntervalSince1970: 9_999) },
            isForeground: { true },
            vehicleProfile: { id in vehicleManagement.state.vehicles.first { $0.id == id } }
        )
        let driver = IOSRecordingSessionActivityDriver(
            useCase: useCase,
            liveTelemetry: telemetry.model,
            connectionSessionLifecycle: lifecycle,
            vehicleManagement: vehicleManagement
        )
        return (driver, activity, photos, lifecycle, telemetry, vehicleManagement)
    }

    /// `latestScenePhase == nil` の起動直後は `UIApplication.applicationState` へフォールバックし、以後は `scenePhaseDidChange` に従います。
    ///
    /// 責務: `ForegroundTracker` の初期値フォールバックと `.inactive` / `.background` / `.active` の切替を確認します。
    func testScenePhaseNilFallsBackToApplicationStateAndUpdatesOnScenePhaseChanges() {
        let subject = makeSubject()
        XCTAssertEqual(subject.driver.isForeground, UIApplication.shared.applicationState == .active)

        subject.driver.scenePhaseDidChange(.inactive)
        XCTAssertFalse(subject.driver.isForeground)

        subject.driver.scenePhaseDidChange(.background)
        XCTAssertFalse(subject.driver.isForeground)

        subject.driver.scenePhaseDidChange(.active)
        XCTAssertTrue(subject.driver.isForeground)
    }

    /// 終了時は `lastEndedSession` の正本開始/終了時刻を参照し、再接続時には `consumedEndedSessionID` がクリアされて新セッションを参照します。
    ///
    /// 責務: `lastEndedSession` 参照・消費後非再利用・新セッション開始時の `consumedEndedSessionID` クリアを確認します。
    func testDriverUsesLastEndedSessionAndClearsConsumedEndedSessionIDOnNextSession() async throws {
        let vehicleRepo = AccountScopedVehicleRepositoryFake()
        let vehicle = VehicleProfile(vin: "JF1ZD8TEST", name: "BRZ")
        vehicleRepo.vehiclesByAccount["driver-test-account"] = [vehicle]
        let firstStartedAt = Date(timeIntervalSince1970: 500)
        let firstEndedAt = Date(timeIntervalSince1970: 680)
        let subject = makeSubject(vehicleRepository: vehicleRepo, sessionStartDate: firstStartedAt, sessionEndDate: firstEndedAt)
        subject.driver.launch()
        await LiveTelemetryBoundedWaiter.waitUntil("起動時片付け") { subject.activity.endOrphanedPresentationsCount == 1 }

        // 1回目のセッション開始 → 終了
        subject.lifecycle.send(.startRequested)
        subject.lifecycle.send(.vehicleResolved(vehicle))
        subject.telemetry.start(vehicle: .registered(vehicle.id, vehicleModelCode: nil))
        await LiveTelemetryBoundedWaiter.waitUntil("1回目 Live Activity 開始") { subject.activity.startedContents.count == 1 }
        XCTAssertEqual(subject.activity.startedContents.first?.startedAt, firstStartedAt)

        subject.lifecycle.send(.endRequested(.userDisconnected))
        subject.telemetry.model.send(.stopRequested)
        await LiveTelemetryBoundedWaiter.waitUntil("1回目 Live Activity 終了") { subject.activity.endedContents.count == 1 }

        XCTAssertEqual(subject.activity.endedContents.first?.startedAt, firstStartedAt)
        XCTAssertEqual(subject.activity.endedContents.first?.endedSummary?.drivingDuration, 180)
        XCTAssertEqual(subject.activity.endedContents.first?.vehicle, .named("BRZ"))

        // 2回目のセッション開始(900) → 終了(1200) で consumedEndedSessionID がクリアされ新時刻が使われる
        subject.lifecycle.send(.startRequested)
        subject.lifecycle.send(.vehicleResolved(vehicle))
        subject.telemetry.start(vehicle: .registered(vehicle.id, vehicleModelCode: nil))
        await LiveTelemetryBoundedWaiter.waitUntil("2回目 Live Activity 開始") { subject.activity.startedContents.count == 2 }
        XCTAssertEqual(subject.activity.startedContents[1].startedAt, Date(timeIntervalSince1970: 900))

        subject.lifecycle.send(.endRequested(.userDisconnected))
        subject.telemetry.model.send(.stopRequested)
        await LiveTelemetryBoundedWaiter.waitUntil("2回目 Live Activity 終了") { subject.activity.endedContents.count == 2 }

        XCTAssertEqual(subject.activity.endedContents[1].startedAt, Date(timeIntervalSince1970: 900))
        XCTAssertEqual(subject.activity.endedContents[1].endedSummary?.drivingDuration, 300)
    }

    /// 車両一覧読込前にセッションが始まった後、`vehicleManagement.state.vehicles` 読込完了で車両名と写真が再解決されます。
    ///
    /// 責務: ドライバーが `vehicleManagement.state.vehicles` を観測して車両名・写真を後から更新することを確認します。
    func testDriverReResolvesVehicleNameAndPhotoWhenVehiclesLoadAfterStart() async throws {
        let vehicleRepo = AccountScopedVehicleRepositoryFake()
        let vehicle = VehicleProfile(vin: "JF1ZD8TEST", name: "GR86", photoData: Data([0x01, 0x02, 0x03]))
        vehicleRepo.vehiclesByAccount["driver-test-account"] = [vehicle]
        let subject = makeSubject(vehicleRepository: vehicleRepo)
        subject.driver.launch()
        await LiveTelemetryBoundedWaiter.waitUntil("起動時片付け") { subject.activity.endOrphanedPresentationsCount == 1 }

        // 車両一覧が未読込のまま記録開始（IDのみ一致、名称はセッション由来）
        subject.lifecycle.send(.startRequested)
        subject.lifecycle.send(.vehicleResolved(VehicleProfile(id: vehicle.id, vin: vehicle.vin, name: "Fallback")))
        subject.telemetry.start(vehicle: .registered(vehicle.id, vehicleModelCode: nil))
        await LiveTelemetryBoundedWaiter.waitUntil("Live Activity 開始") { subject.activity.startedContents.count == 1 }
        XCTAssertNil(subject.activity.startedContents.first?.vehiclePhotoFileName)

        // 後から車両一覧を読み込むと写真と最新車両名が反映される
        subject.vehicleManagement.send(.accountIdentifierChanged("driver-test-account"))
        await LiveTelemetryBoundedWaiter.waitUntil("車両写真の反映") {
            subject.activity.updatedContents.contains {
                $0.vehicle == .named("GR86") && $0.vehiclePhotoFileName == "vehicle-photo.jpg"
            }
        }
        XCTAssertEqual(subject.photos.storedVehicleIDs, [vehicle.id])
    }
}
#endif
