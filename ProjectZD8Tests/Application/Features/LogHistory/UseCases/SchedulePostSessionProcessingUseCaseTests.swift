import Foundation
import XCTest
@testable import ProjectZD8

/// セッション外の後処理の予約が、自動アップロード設定をネットワーク条件へ写し、成否を返して記録することを検証します。
@MainActor
final class SchedulePostSessionProcessingUseCaseTests: XCTestCase {
    /// 自動アップロードがオンなら、ネットワーク条件付きで1回だけ予約し、成功を返して「予約した」を記録します。
    ///
    /// 責務: オンの予約条件と成功時の結果・記録を確認します。
    func testAutomaticUploadOnSchedulesWithNetworkOnce() {
        let scheduler = PostSessionProcessingSchedulerSpy()
        let diagnostics = PostSessionProcessingDiagnosticsSpy()
        let useCase = SchedulePostSessionProcessingUseCase(scheduler: scheduler, diagnostics: diagnostics)

        let succeeded = useCase.execute(automaticUploadEnabled: true)

        XCTAssertTrue(succeeded)
        XCTAssertEqual(scheduler.requiresNetworkConnectivityRequests, [true])
        XCTAssertEqual(diagnostics.events, [.scheduled])
    }

    /// 自動アップロードがオフなら、ネットワーク条件なしで1回だけ予約します。
    ///
    /// 責務: オフの予約条件を確認します。
    func testAutomaticUploadOffSchedulesWithoutNetworkOnce() {
        let scheduler = PostSessionProcessingSchedulerSpy()
        let diagnostics = PostSessionProcessingDiagnosticsSpy()
        let useCase = SchedulePostSessionProcessingUseCase(scheduler: scheduler, diagnostics: diagnostics)

        let succeeded = useCase.execute(automaticUploadEnabled: false)

        XCTAssertTrue(succeeded)
        XCTAssertEqual(scheduler.requiresNetworkConnectivityRequests, [false])
        XCTAssertEqual(diagnostics.events, [.scheduled])
    }

    /// 予約の境界が throw したら失敗を返し、「予約に失敗した」を domain と code つきで記録し、「予約した」は記録しません。
    ///
    /// 責務: 予約失敗を成功に潰さないことを確認します。
    func testSchedulerFailureReturnsFailureAndRecordsDomainAndCode() {
        let scheduler = PostSessionProcessingSchedulerSpy()
        scheduler.error = NSError(domain: "BGTaskSchedulerErrorDomain", code: 1)
        let diagnostics = PostSessionProcessingDiagnosticsSpy()
        let useCase = SchedulePostSessionProcessingUseCase(scheduler: scheduler, diagnostics: diagnostics)

        let succeeded = useCase.execute(automaticUploadEnabled: true)

        XCTAssertFalse(succeeded)
        XCTAssertEqual(scheduler.requiresNetworkConnectivityRequests, [true])
        XCTAssertEqual(diagnostics.events, [.scheduleFailed(domain: "BGTaskSchedulerErrorDomain", code: 1)])
    }

    /// 停止と予約取消を行うと既存予約を破棄して診断に残し、停止中の新規予約を拒否し、再開後に再び予約できることを検証します。
    ///
    /// 責務: `suspendAndCancelScheduled` のゲート閉鎖・取消記録と `resume` 後の復帰を確認します。
    func testSuspendCancelsScheduledAndBlocksExecuteUntilResume() {
        let scheduler = PostSessionProcessingSchedulerSpy()
        let diagnostics = PostSessionProcessingDiagnosticsSpy()
        let useCase = SchedulePostSessionProcessingUseCase(scheduler: scheduler, diagnostics: diagnostics)

        useCase.suspendAndCancelScheduled()
        let whileSuspended = useCase.execute(automaticUploadEnabled: true)
        useCase.resume()
        let afterResume = useCase.execute(automaticUploadEnabled: false)

        XCTAssertFalse(whileSuspended)
        XCTAssertTrue(afterResume)
        XCTAssertEqual(scheduler.cancelScheduledCount, 1)
        XCTAssertEqual(scheduler.requiresNetworkConnectivityRequests, [false])
        XCTAssertEqual(diagnostics.events, [.cancelledScheduled, .scheduled])
    }

    /// 自動アップロードがオフでも自動気象取得がオンなら、ネットワーク条件付き(`true`)で予約することを検証します。
    ///
    /// 責務: `automaticUploadEnabled || automaticWeatherFetchEnabled` の全組み合わせがネットワーク条件へ反映されることを確認します。
    func testAutomaticWeatherFetchOnSchedulesWithNetworkEvenWhenUploadOff() {
        let scheduler = PostSessionProcessingSchedulerSpy()
        let diagnostics = PostSessionProcessingDiagnosticsSpy()
        let useCase = SchedulePostSessionProcessingUseCase(scheduler: scheduler, diagnostics: diagnostics)

        let weatherOnly = useCase.execute(automaticUploadEnabled: false, automaticWeatherFetchEnabled: true)
        let bothOn = useCase.execute(automaticUploadEnabled: true, automaticWeatherFetchEnabled: true)
        let bothOff = useCase.execute(automaticUploadEnabled: false, automaticWeatherFetchEnabled: false)

        XCTAssertTrue(weatherOnly)
        XCTAssertTrue(bothOn)
        XCTAssertTrue(bothOff)
        XCTAssertEqual(scheduler.requiresNetworkConnectivityRequests, [true, true, false])
        XCTAssertEqual(diagnostics.events, [.scheduled, .scheduled, .scheduled])
    }
}
