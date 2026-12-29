#if os(iOS)
import SwiftUI
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// iOS AppShell の `IOSDestinationView` が公開する接続履歴アラート導出と本文整形を検証します。
@MainActor
final class IOSDestinationViewTests: XCTestCase {
    /// どのアラート条件も満たさない状態では、全種類分の `nil` 配列を返します。
    ///
    /// 責務: 初期 `ConnectionHistoryState` に対して `connectionHistoryAlerts()` が固定長 7 の全 `nil` を返すことを確認します。
    func testConnectionHistoryAlertsReturnsAllNilsWhenNoAlertStateIsActive() {
        let view = makeDestinationView(connectionHistoryState: ConnectionHistoryState())

        let alerts = view.connectionHistoryAlerts()

        XCTAssertEqual(alerts.count, ConnectionHistoryAlertKind.allCases.count)
        XCTAssertTrue(alerts.allSatisfy { $0 == nil })
    }

    /// 7種類のアラート各条件を有効にした時、`ConnectionHistoryAlertKind.allCases` 順の該当位置だけ非 `nil` になります。
    ///
    /// 責務: 7種それぞれのトリガ状態が対応位置に正しい `ConnectionHistoryAlert` を生成し、他位置を `nil` に保つことを確認します。
    func testConnectionHistoryAlertsPresentsEachAlertInAllCasesOrder() {
        let sessionID = ConnectionSessionID()
        let factory = ConnectionHistoryAlertFactory()

        for (expectedIndex, kind) in ConnectionHistoryAlertKind.allCases.enumerated() {
            let state = makeState(presenting: kind, sessionID: sessionID)
            let view = makeDestinationView(connectionHistoryState: state)

            let alerts = view.connectionHistoryAlerts()

            XCTAssertEqual(alerts.count, ConnectionHistoryAlertKind.allCases.count, "\(kind)")
            XCTAssertEqual(alerts, ConnectionHistoryAlertKind.allCases.map { factory.alert($0, in: state) }, "\(kind)")
            for (index, alert) in alerts.enumerated() {
                if index == expectedIndex {
                    XCTAssertEqual(alert?.kind, kind, "\(kind)")
                } else {
                    XCTAssertNil(alert, "\(kind) が位置 \(index) を表示しないこと")
                }
            }
        }
    }

    /// 複数のアラート条件が同時に有効な場合でも、`allCases` 順の該当位置すべてを非 `nil` で返します。
    ///
    /// 責務: `rawRemovalPrompt` と `uploadFailureSessionID` が同時有効時に両位置へアラートが並ぶことを確認します。
    func testConnectionHistoryAlertsPreservesMultipleSimultaneouslyActiveAlerts() {
        let sessionID = ConnectionSessionID()
        var state = ConnectionHistoryState()
        state.rawRemovalPrompt = ConnectionSessionRawRemovalPrompt(
            sessionID: sessionID,
            decision: .safe,
            recordCount: 2,
            byteCount: 256
        )
        state.uploadFailureSessionID = sessionID
        var batchSession = ConnectionSession(
            accountIdentifier: "account-a",
            startedAt: Date(timeIntervalSince1970: 1_000)
        )
        batchSession.endedAt = Date(timeIntervalSince1970: 1_300)
        batchSession.endReason = .userDisconnected
        state.batchOperation.confirmationPrompt = .delete(
            sessions: [batchSession],
            totalRecordCount: 4,
            totalByteCount: 512
        )
        let view = makeDestinationView(connectionHistoryState: state)

        let alerts = view.connectionHistoryAlerts()

        XCTAssertEqual(
            alerts.map { $0?.kind },
            [.rawRemovalConfirmation, nil, nil, nil, nil, .uploadFailure, .batchOperationConfirmation]
        )
    }

    /// `.localized(key:)` 本文は対応する `LocalizedStringKey` を包んだ `Text` を返します。
    ///
    /// 責務: 固定文言キーがそのまま `Text(LocalizedStringKey(_:))` へ変換されることを確認します。
    func testConnectionHistoryAlertMessageLocalizedReturnsLocalizedText() {
        let view = makeDestinationView()

        let deleteErrorText = view.connectionHistoryAlertMessage(.localized(key: "history.delete.error"))
        let stopReviewErrorText = view.connectionHistoryAlertMessage(.localized(key: "history.stop_review.error"))

        XCTAssertEqual(deleteErrorText, Text(LocalizedStringKey("history.delete.error")))
        XCTAssertEqual(stopReviewErrorText, Text(LocalizedStringKey("history.stop_review.error")))
        XCTAssertNotEqual(deleteErrorText, stopReviewErrorText)
    }

    /// `.rawSummary` 本文は正値バイト数を整形し、負値バイト数は 0 バイトとして整形します。
    ///
    /// 責務: `connectionHistoryAlertMessage(_:)` の `.rawSummary` 分岐でロケール準拠整形と負値クランプが行われることを確認します。
    func testConnectionHistoryAlertMessageRawSummaryFormatsPositiveAndNegativeBytes() {
        let view = makeDestinationView()
        let formatter = ConnectionHistoryRawSummaryMessageFormatter.localized(EnvironmentValues().locale)

        let positiveText = view.connectionHistoryAlertMessage(
            .rawSummary(formatKey: "history.raw.remove.safe.message", recordCount: 12, byteCount: 4_096)
        )
        let expectedPositive = formatter.text(
            formatKey: "history.raw.remove.safe.message",
            recordCount: 12,
            byteCount: 4_096
        )
        XCTAssertEqual(positiveText, Text(expectedPositive))

        let negativeText = view.connectionHistoryAlertMessage(
            .rawSummary(formatKey: "history.raw.remove.safe.message", recordCount: 7, byteCount: -50)
        )
        let zeroText = view.connectionHistoryAlertMessage(
            .rawSummary(formatKey: "history.raw.remove.safe.message", recordCount: 7, byteCount: 0)
        )
        let expectedZero = formatter.text(
            formatKey: "history.raw.remove.safe.message",
            recordCount: 7,
            byteCount: 0
        )
        XCTAssertEqual(negativeText, Text(expectedZero))
        XCTAssertEqual(negativeText, zeroText)

        let deletionWarningText = view.connectionHistoryAlertMessage(
            .rawSummary(formatKey: "history.delete.warning.message", recordCount: 5, byteCount: 1_024)
        )
        let expectedDeletionWarning = formatter.text(
            formatKey: "history.delete.warning.message",
            recordCount: 5,
            byteCount: 1_024
        )
        XCTAssertEqual(deletionWarningText, Text(expectedDeletionWarning))
    }

    /// 一括確認用の本文3種が共通フォーマッタと同一のローカライズ整形 `Text` を返します。
    ///
    /// 責務: `connectionHistoryAlertMessage(_:)` の `.batchDeletion`・`.batchRawRemoval`・`.batchStopReview` 分岐を確認します。
    func testConnectionHistoryAlertMessageBatchCasesFormatUsingSharedFormatter() {
        let view = makeDestinationView()
        let formatter = ConnectionHistoryRawSummaryMessageFormatter.localized(EnvironmentValues().locale)
        let messages: [ConnectionHistoryAlertMessage] = [
            .batchDeletion(sessionCount: 3, recordCount: 15, byteCount: 4_096),
            .batchRawRemoval(safeCount: 2, warningCount: 0, recordCount: 10, byteCount: 2_048),
            .batchRawRemoval(safeCount: 1, warningCount: 2, recordCount: 20, byteCount: 8_192),
            .batchStopReview(sessionCount: 4)
        ]

        for message in messages {
            XCTAssertEqual(view.connectionHistoryAlertMessage(message), Text(formatter.text(for: message)))
        }
    }

    /// テスト対象の `IOSDestinationView` を最小限の既定状態で生成します。
    ///
    /// 責務: 指定した `ConnectionHistoryState` を注入した `.history` 向け `IOSDestinationView` を構築します。
    /// - Parameter connectionHistoryState: テストで検証する接続履歴状態。
    /// - Returns: 初期化済みの `IOSDestinationView`。
    private func makeDestinationView(
        connectionHistoryState: ConnectionHistoryState = ConnectionHistoryState()
    ) -> IOSDestinationView {
        var navigationState = IOSConnectionHistoryNavigationState()
        var selectedVehicleID: VehicleID?
        return IOSDestinationView(
            destination: .history,
            settingsState: IOSSettingsState(),
            accountSettings: AccountSettings(),
            vehicleManagementState: VehicleManagementState(),
            maintenanceState: MaintenanceState(),
            liveTelemetryState: LiveTelemetryState(),
            supervisionState: .standby,
            activeConnectionSession: nil,
            connectionHistoryState: connectionHistoryState,
            sessionLogAnalysisState: SessionLogAnalysisState(),
            drivingRouteDetailState: DrivingRouteDetailState(sessionID: nil, phase: .idle),
            routeAnalysisState: RouteAnalysisState(),
            sessionRoadRegulationReviewState: SessionRoadRegulationReviewState(),
            analysisWorkspaceState: AnalysisWorkspaceState(),
            sendHomeAction: { _ in },
            sendAccountSettingsAction: { _ in },
            sendVehicleManagementAction: { _ in },
            sendMaintenanceAction: { _ in },
            sendLiveTelemetryAction: { _ in },
            sendConnectionHistoryAction: { _ in },
            sendSessionLogAnalysisAction: { _ in },
            sendDrivingRouteDetailAction: { _ in },
            sendRouteAnalysisAction: { _ in },
            sendSessionRoadRegulationReviewAction: { _ in },
            sendAnalysisWorkspaceAction: { _ in },
            unassignedVINWarning: .hidden,
            sendUnassignedVINWarningAction: { _ in },
            vehicleUnknownSessionWarning: .hidden,
            sendVehicleUnknownSessionWarningAction: { _ in },
            historyNavigationState: Binding(
                get: { navigationState },
                set: { navigationState = $0 }
            ),
            selectedVehicleID: Binding(
                get: { selectedVehicleID },
                set: { selectedVehicleID = $0 }
            ),
            openSettings: {},
            openAnalysisHub: { _ in }
        )
    }

    /// 指定した種類のアラートだけを有効化した `ConnectionHistoryState` を生成します。
    ///
    /// 責務: 7種類のアラートトリガを個別に有効化した検証用状態を返します。
    /// - Parameters:
    ///   - kind: 有効化するアラートの種類。
    ///   - sessionID: 確認および失敗状態へ設定するセッション ID。
    /// - Returns: 指定種類のアラート条件のみを設定した履歴状態。
    private func makeState(
        presenting kind: ConnectionHistoryAlertKind,
        sessionID: ConnectionSessionID
    ) -> ConnectionHistoryState {
        var state = ConnectionHistoryState()
        switch kind {
        case .rawRemovalConfirmation:
            state.rawRemovalPrompt = ConnectionSessionRawRemovalPrompt(
                sessionID: sessionID,
                decision: .safe,
                recordCount: 1,
                byteCount: 128
            )
        case .sessionDeletionConfirmation:
            state.sessionDeletionPrompt = ConnectionSessionDeletionPrompt(
                sessionID: sessionID,
                recordCount: 2,
                byteCount: 256
            )
        case .sessionDeletionFailure:
            state.sessionDeletionFailureKey = "history.delete.error"
        case .stopReviewConfirmation:
            state.stopReviewPrompt = ConnectionSessionStopReviewPrompt(
                sessionID: sessionID,
                observedReason: .connectionLost
            )
        case .stopReviewFailure:
            state.stopReviewFailureKey = "history.stop_review.error"
        case .uploadFailure:
            state.uploadFailureSessionID = sessionID
        case .batchOperationConfirmation:
            var session = ConnectionSession(
                accountIdentifier: "account-a",
                startedAt: Date(timeIntervalSince1970: 1_000)
            )
            session.endedAt = Date(timeIntervalSince1970: 1_200)
            session.endReason = .connectionLost
            state.batchOperation.confirmationPrompt = .reviewStop(sessions: [session])
        }
        return state
    }
}
#endif
