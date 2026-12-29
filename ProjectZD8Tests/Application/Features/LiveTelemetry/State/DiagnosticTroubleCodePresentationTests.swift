import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `DiagnosticTroubleCodePresentation` と `DiagnosticTroubleCodeScanState` および DTC ボタン表示判定を検証します。
@MainActor
final class DiagnosticTroubleCodePresentationTests: XCTestCase {
    private struct UnknownScanError: Error {}

    private let scannedAt = Date(timeIntervalSince1970: 1_700_000_000)

    /// 確定・保留・永続のトーンと種別タイトルキーが仕様通り対応することを検証します。
    ///
    /// 責務: 赤（確定）・オレンジ（保留）・グレー（永続）のトーンと文言キーを確かめます。
    func testToneAndKindTitleKeyForAllKinds() {
        XCTAssertEqual(DiagnosticTroubleCodePresentation.tone(for: .confirmed), .confirmedRed)
        XCTAssertEqual(DiagnosticTroubleCodePresentation.tone(for: .pending), .pendingOrange)
        XCTAssertEqual(DiagnosticTroubleCodePresentation.tone(for: .permanent), .permanentGray)

        XCTAssertEqual(DiagnosticTroubleCodePresentation.kindTitleKey(for: .confirmed), "telemetry.dtc.kind.confirmed")
        XCTAssertEqual(DiagnosticTroubleCodePresentation.kindTitleKey(for: .pending), "telemetry.dtc.kind.pending")
        XCTAssertEqual(DiagnosticTroubleCodePresentation.kindTitleKey(for: .permanent), "telemetry.dtc.kind.permanent")
    }

    /// 全サービス確定 0 件・コード検出・一部 ECU 失敗混在・各種異常ステータスを `serviceOutcomeRows` と `overallStatus` で検証します。
    ///
    /// 責務: `NO DATA` や負応答 `7F` を「確定 0 件」に丸め込まず、サービス別トーンと全体ステータスへ反映することを確かめます。
    func testServiceOutcomeRowsAndOverallStatusAcrossAllCases() {
        let confirmedZeroSnapshot = DiagnosticTroubleCodeSnapshot(
            scannedAt: scannedAt,
            serviceOutcomes: [
                .confirmed: .responded(codes: [], partialFailures: []),
                .pending: .responded(codes: [], partialFailures: []),
                .permanent: .responded(codes: [], partialFailures: [])
            ],
            codes: []
        )
        XCTAssertEqual(DiagnosticTroubleCodePresentation.overallStatus(for: confirmedZeroSnapshot), .confirmedZeroAllServices)
        let zeroRows = DiagnosticTroubleCodePresentation.serviceOutcomeRows(from: confirmedZeroSnapshot)
        XCTAssertEqual(zeroRows.map(\.serviceNumberText), ["03", "07", "0A"])
        XCTAssertEqual(zeroRows.map(\.id), [.confirmed, .pending, .permanent])
        for row in zeroRows {
            XCTAssertEqual(row.statusKey, "telemetry.dtc.service.confirmed_zero")
            XCTAssertEqual(row.tone, .confirmedZero)
            XCTAssertEqual(row.codeCount, 0)
            XCTAssertFalse(row.hasPartialFailures)
        }

        let noDataSnapshot = DiagnosticTroubleCodeSnapshot(
            scannedAt: scannedAt,
            serviceOutcomes: [
                .confirmed: .responded(codes: [], partialFailures: []),
                .pending: .noData,
                .permanent: .negativeResponse(.serviceNotSupported)
            ],
            codes: []
        )
        XCTAssertEqual(
            DiagnosticTroubleCodePresentation.overallStatus(for: noDataSnapshot),
            .noCodesWithIncompleteServices
        )
        let anomalyRows = DiagnosticTroubleCodePresentation.serviceOutcomeRows(from: noDataSnapshot)
        XCTAssertEqual(anomalyRows[1].statusKey, "telemetry.dtc.service.no_data")
        XCTAssertEqual(anomalyRows[1].tone, .muted)
        XCTAssertEqual(anomalyRows[2].statusKey, "telemetry.dtc.service.negative_response %@")
        XCTAssertEqual(anomalyRows[2].statusArgumentText, "0x11")
        XCTAssertEqual(anomalyRows[2].tone, .warning)

        let p0301 = DiagnosticTroubleCode(
            code: "P0301", kind: .confirmed, system: .powertrain, isStandardSAEJ2012: true, rawBytes: [0x03, 0x01]
        )
        let partialFailure = DiagnosticECUFailure(canID: 0x7E9, reason: .malformed)
        let mixedSnapshot = DiagnosticTroubleCodeSnapshot(
            scannedAt: scannedAt,
            serviceOutcomes: [
                .confirmed: .responded(codes: [p0301], partialFailures: []),
                .pending: .responded(codes: [p0301], partialFailures: [partialFailure]),
                .permanent: .responded(codes: [], partialFailures: [partialFailure])
            ],
            codes: [p0301]
        )
        XCTAssertEqual(DiagnosticTroubleCodePresentation.overallStatus(for: mixedSnapshot), .hasCodes(count: 1))
        let mixedRows = DiagnosticTroubleCodePresentation.serviceOutcomeRows(from: mixedSnapshot)
        XCTAssertEqual(mixedRows[0].statusKey, "telemetry.dtc.service.detected_count %lld")
        XCTAssertEqual(mixedRows[0].tone, .detected(.confirmedRed))
        XCTAssertFalse(mixedRows[0].hasPartialFailures)
        XCTAssertEqual(mixedRows[1].tone, .warning)
        XCTAssertTrue(mixedRows[1].hasPartialFailures)
        XCTAssertEqual(mixedRows[1].partialFailureCount, 1)
        XCTAssertEqual(mixedRows[2].statusKey, "telemetry.dtc.service.partial_failure_no_codes")
        XCTAssertEqual(mixedRows[2].tone, .warning)
    }

    /// 拒否・タイムアウト・形式不正・通信障害・非対応および辞書未指定時のサービス状態表現を検証します。
    ///
    /// 責務: すべての非正応答ケースが対応するローカライズキーとトーンへ変換されることを確かめます。
    func testServiceOutcomeRowsForTransportAndProtocolFailures() {
        let cases: [(DiagnosticServiceReadOutcome, String, DiagnosticTroubleCodePresentation.ServiceTone)] = [
            (.rejected, "telemetry.dtc.service.rejected", .warning),
            (.timedOut, "telemetry.dtc.service.timed_out", .warning),
            (.malformed, "telemetry.dtc.service.malformed", .warning),
            (.transportFailure, "telemetry.dtc.service.transport_failure", .warning),
            (.unsupported, "telemetry.dtc.service.unsupported", .muted)
        ]
        for (outcome, expectedKey, expectedTone) in cases {
            let snapshot = DiagnosticTroubleCodeSnapshot(
                scannedAt: scannedAt,
                serviceOutcomes: [.confirmed: outcome],
                codes: []
            )
            let rows = DiagnosticTroubleCodePresentation.serviceOutcomeRows(from: snapshot)
            XCTAssertEqual(rows[0].statusKey, expectedKey)
            XCTAssertEqual(rows[0].tone, expectedTone)
            XCTAssertEqual(rows[2].statusKey, "telemetry.dtc.service.unsupported")
            XCTAssertEqual(rows[2].tone, .muted)
            XCTAssertEqual(
                DiagnosticTroubleCodePresentation.overallStatus(for: snapshot),
                .noCodesWithIncompleteServices
            )
        }
    }

    /// 複数 ECU の部分失敗配列が CAN ID と理由・NRC 表記へ正しく整形されることを検証します。
    ///
    /// 責務: 否定応答 NRC の 16 進表記・形式不正・コマンド拒否および CAN ID 有無を確かめます。
    func testECUFailureRowsFormatting() {
        let failures = [
            DiagnosticECUFailure(canID: 0x7E9, reason: .negativeResponse(.conditionsNotCorrect)),
            DiagnosticECUFailure(canID: nil, reason: .negativeResponse(.other(0xAB))),
            DiagnosticECUFailure(canID: 0x7E8, reason: .malformed),
            DiagnosticECUFailure(canID: 0x7EA, reason: .rejected)
        ]

        let rows = DiagnosticTroubleCodePresentation.ecuFailureRows(from: failures)

        XCTAssertEqual(rows.count, 4)
        XCTAssertEqual(rows[0], .init(canIDText: "0x7E9", reasonKey: "telemetry.dtc.ecu_failure.negative_response %@", nrcHexText: "0x22"))
        XCTAssertEqual(rows[1], .init(canIDText: nil, reasonKey: "telemetry.dtc.ecu_failure.negative_response %@", nrcHexText: "0xAB"))
        XCTAssertEqual(rows[2], .init(canIDText: "0x7E8", reasonKey: "telemetry.dtc.ecu_failure.malformed", nrcHexText: nil))
        XCTAssertEqual(rows[3], .init(canIDText: "0x7EA", reasonKey: "telemetry.dtc.ecu_failure.rejected", nrcHexText: nil))
    }

    /// `DiagnosticTroubleCodeScanState` の全状態プロパティと `shouldAutoStartScanOnOpen` の境界を検証します。
    ///
    /// 責務: 未取得時のみ自動開始し、読取中や前回スナップショット保持時は前回結果を維持して自動再開始しないことを確認します。
    func testShouldAutoStartScanOnOpenAndScanStateProperties() {
        let snapshot = DiagnosticTroubleCodeSnapshot(scannedAt: scannedAt, serviceOutcomes: [:], codes: [])

        let idle = DiagnosticTroubleCodeScanState.idle
        XCTAssertFalse(idle.isScanning)
        XCTAssertNil(idle.snapshot)
        XCTAssertNil(idle.failureKey)
        XCTAssertTrue(DiagnosticTroubleCodePresentation.shouldAutoStartScanOnOpen(idle))

        let scanningInitial = DiagnosticTroubleCodeScanState.scanning(previousSnapshot: nil)
        XCTAssertTrue(scanningInitial.isScanning)
        XCTAssertNil(scanningInitial.snapshot)
        XCTAssertNil(scanningInitial.failureKey)
        XCTAssertFalse(DiagnosticTroubleCodePresentation.shouldAutoStartScanOnOpen(scanningInitial))

        let rescanning = DiagnosticTroubleCodeScanState.scanning(previousSnapshot: snapshot)
        XCTAssertTrue(rescanning.isScanning)
        XCTAssertEqual(rescanning.snapshot, snapshot)
        XCTAssertFalse(DiagnosticTroubleCodePresentation.shouldAutoStartScanOnOpen(rescanning))

        let loaded = DiagnosticTroubleCodeScanState.loaded(snapshot)
        XCTAssertFalse(loaded.isScanning)
        XCTAssertEqual(loaded.snapshot, snapshot)
        XCTAssertNil(loaded.failureKey)
        XCTAssertFalse(DiagnosticTroubleCodePresentation.shouldAutoStartScanOnOpen(loaded))

        let failedWithoutPrevious = DiagnosticTroubleCodeScanState.failed(
            failureKey: "telemetry.dtc.error.scan_failed",
            previousSnapshot: nil
        )
        XCTAssertFalse(failedWithoutPrevious.isScanning)
        XCTAssertNil(failedWithoutPrevious.snapshot)
        XCTAssertEqual(failedWithoutPrevious.failureKey, "telemetry.dtc.error.scan_failed")
        XCTAssertTrue(DiagnosticTroubleCodePresentation.shouldAutoStartScanOnOpen(failedWithoutPrevious))

        let failedWithPrevious = DiagnosticTroubleCodeScanState.failed(
            failureKey: "telemetry.dtc.error.connection_lost",
            previousSnapshot: snapshot
        )
        XCTAssertFalse(failedWithPrevious.isScanning)
        XCTAssertEqual(failedWithPrevious.snapshot, snapshot)
        XCTAssertEqual(failedWithPrevious.failureKey, "telemetry.dtc.error.connection_lost")
        XCTAssertFalse(DiagnosticTroubleCodePresentation.shouldAutoStartScanOnOpen(failedWithPrevious))
    }

    /// フリーズフレーム行整形（ロケール適用・HEX 表記）と注意キー一覧の生成規則を検証します。
    ///
    /// 責務: 小数 0〜2 桁・HEX 生成・時間予算超過/通信エラー/未取得件数の注意キー出力を確認します。
    func testFreezeFrameRowsAndNoticeKeysFormatting() {
        let rpmReq = OBDPIDRequest(service: 0x01, pid: 0x0C)
        let loadReq = OBDPIDRequest(service: 0x01, pid: 0x04)
        let freezeFrame = FreezeFrameSnapshot(
            frameNumber: 0x00,
            triggerDTCCode: "P0301",
            readings: [
                FreezeFrameReading(request: rpmReq, nameKey: "obd.pid.01.0C.name", value: 2_450.256, unit: "rpm", rawPayload: [0x26, 0x48]),
                FreezeFrameReading(request: loadReq, nameKey: "obd.pid.01.04.name", value: 50.0, unit: "%", rawPayload: [])
            ],
            statusByPID: [0x0C: .noData],
            unreceivedCount: 1,
            timedOutBudgetExceeded: true,
            hadTransportError: true
        )

        let enRows = DiagnosticTroubleCodePresentation.freezeFrameRows(from: freezeFrame, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(enRows.count, 2)
        XCTAssertEqual(enRows[0].id, rpmReq)
        XCTAssertEqual(enRows[0].nameKey, "obd.pid.01.0C.name")
        XCTAssertEqual(enRows[0].formattedValueText, "2,450.26")
        XCTAssertEqual(enRows[0].unitText, "rpm")
        XCTAssertEqual(enRows[0].rawHexText, "26 48")
        XCTAssertEqual(enRows[1].formattedValueText, "50")
        XCTAssertNil(enRows[1].rawHexText)

        let esRows = DiagnosticTroubleCodePresentation.freezeFrameRows(from: freezeFrame, locale: Locale(identifier: "es_ES"))
        XCTAssertEqual(esRows[0].formattedValueText, "2450,26")

        XCTAssertEqual(DiagnosticTroubleCodePresentation.freezeFrameNoticeKeys(from: freezeFrame), [
            "telemetry.dtc.freeze_frame.notice.budget_exceeded",
            "telemetry.dtc.freeze_frame.notice.transport_error",
            "telemetry.dtc.freeze_frame.notice.partial_unreceived"
        ])

        let cleanFrame = FreezeFrameSnapshot(
            readings: [],
            statusByPID: [:],
            unreceivedCount: 0,
            timedOutBudgetExceeded: false,
            hadTransportError: false
        )
        XCTAssertEqual(DiagnosticTroubleCodePresentation.freezeFrameNoticeKeys(from: cleanFrame), [])
    }

    /// CAN ID 整形・エラーキー変換・辞書解説取得・免責注記等定数キーの妥当性を検証します。
    ///
    /// 責務: すべてのエラー分類・免責注記キー・`LiveTelemetryPanelContent.showsDTCButton` の境界を確かめます。
    func testFailureKeyCanIDTextExplanationAndPanelButtonVisibility() throws {
        XCTAssertNil(DiagnosticTroubleCodePresentation.ecuCanIDText(nil))
        XCTAssertEqual(DiagnosticTroubleCodePresentation.ecuCanIDText(0x7E8), "0x7E8")
        XCTAssertEqual(DiagnosticTroubleCodePresentation.ecuCanIDText(0x18DAF110), "0x18DAF110")

        XCTAssertEqual(
            DiagnosticTroubleCodePresentation.failureKey(for: DiagnosticTroubleCodeReadError.acquisitionPaused),
            "telemetry.dtc.error.acquisition_paused"
        )
        XCTAssertEqual(
            DiagnosticTroubleCodePresentation.failureKey(for: DiagnosticTroubleCodeReadError.unavailable),
            "telemetry.dtc.error.unavailable"
        )
        XCTAssertEqual(
            DiagnosticTroubleCodePresentation.failureKey(for: OBDPIDTelemetryError.unavailable),
            "telemetry.dtc.error.unavailable"
        )
        XCTAssertEqual(
            DiagnosticTroubleCodePresentation.failureKey(for: OBDPIDTelemetryError.connectionLost),
            "telemetry.dtc.error.connection_lost"
        )
        XCTAssertEqual(
            DiagnosticTroubleCodePresentation.failureKey(for: OBDPIDTelemetryError.noVehicleResponse),
            "telemetry.dtc.error.no_vehicle_response"
        )
        XCTAssertEqual(
            DiagnosticTroubleCodePresentation.failureKey(for: OBDPIDTelemetryError.commandRejected),
            "telemetry.dtc.error.command_rejected"
        )
        XCTAssertEqual(
            DiagnosticTroubleCodePresentation.failureKey(for: OBDPIDTelemetryError.malformedResponse),
            "telemetry.dtc.error.malformed_response"
        )
        XCTAssertEqual(
            DiagnosticTroubleCodePresentation.failureKey(for: UnknownScanError()),
            "telemetry.dtc.error.scan_failed"
        )

        let mfg = DiagnosticTroubleCode(
            code: "P1123", kind: .confirmed, system: .powertrain, isStandardSAEJ2012: false, rawBytes: [0x11, 0x23]
        )
        XCTAssertTrue(DiagnosticTroubleCodePresentation.explanation(for: mfg).isManufacturerSpecific)

        let staticKeys = [
            DiagnosticTroubleCodePresentation.buttonTitleKey,
            DiagnosticTroubleCodePresentation.sheetTitleKey,
            DiagnosticTroubleCodePresentation.rescanButtonTitleKey,
            DiagnosticTroubleCodePresentation.cancelButtonTitleKey,
            DiagnosticTroubleCodePresentation.scanningMessageKey,
            DiagnosticTroubleCodePresentation.readOnlyNoticeKey,
            DiagnosticTroubleCodePresentation.disclaimerKey,
            DiagnosticTroubleCodePresentation.manufacturerSpecificNoticeKey,
            DiagnosticTroubleCodePresentation.emptyConfirmedZeroKey,
            DiagnosticTroubleCodePresentation.emptyWithAnomaliesKey
        ]
        let catalog = try LocalizableCatalogChecker()
        catalog.assertAll(staticKeys)
        let validator = SessionAnalysisSafetyValidator()
        for key in staticKeys {
            let ja = try XCTUnwrap(catalog.translation(key, language: "ja"))
            let en = try XCTUnwrap(catalog.translation(key, language: "en"))
            XCTAssertEqual(validator.validateAll([ja, en]), .valid, "\(key)")
        }

        let endpoint = LiveTelemetryPanelTestFixture.endpoint
        XCTAssertTrue(LiveTelemetryPanelContent(state: LiveTelemetryPanelTestFixture.state(phase: .reading, endpoint: endpoint)).showsDTCButton)
        XCTAssertTrue(LiveTelemetryPanelContent(state: LiveTelemetryPanelTestFixture.state(phase: .loaded, endpoint: endpoint)).showsDTCButton)
        XCTAssertTrue(LiveTelemetryPanelContent(state: LiveTelemetryPanelTestFixture.state(phase: .paused, endpoint: endpoint)).showsDTCButton)
        XCTAssertFalse(LiveTelemetryPanelContent(state: LiveTelemetryPanelTestFixture.state(phase: .stopping, endpoint: endpoint)).showsDTCButton)
        XCTAssertFalse(LiveTelemetryPanelContent(state: LiveTelemetryPanelTestFixture.state(phase: .idle, endpoint: endpoint)).showsDTCButton)
        XCTAssertFalse(LiveTelemetryPanelContent(state: LiveTelemetryPanelTestFixture.state(phase: .failed, endpoint: endpoint)).showsDTCButton)
        XCTAssertFalse(LiveTelemetryPanelContent(state: LiveTelemetryPanelTestFixture.state(phase: .loaded, endpoint: nil)).showsDTCButton)
    }
}
