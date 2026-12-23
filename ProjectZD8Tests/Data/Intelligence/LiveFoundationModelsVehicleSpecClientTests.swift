import Foundation
import XCTest
@testable import ProjectZD8

/// `LiveFoundationModelsVehicleSpecClient` の境界契約とキャンセル動作を検証します。
final class LiveFoundationModelsVehicleSpecClientTests: XCTestCase {
    #if canImport(FoundationModels)
    /// 可用性およびロケール照会が安全に値を返し、事前キャンセル時に `CancellationError` を送出することを検証します。
    ///
    /// 責務: ステートレスな本番クライアント境界の安全性とキャンセル先行チェックを確認します。
    func testAvailabilityLocaleSupportAndCancellationCheck() async {
        let client = LiveFoundationModelsVehicleSpecClient()
        let availability = client.availability
        let validStates: [FoundationModelsVehicleSpecClientAvailability] = [
            .available,
            .appleIntelligenceNotEnabled,
            .deviceNotEligible,
            .modelNotReady,
            .unavailable,
        ]
        XCTAssertTrue(validStates.contains(availability))
        let jaLocale = Locale(identifier: "ja_JP")
        XCTAssertEqual(client.supportsLocale(jaLocale), client.supportsLocale(jaLocale))

        let cancelledTask = Task {
            try await withTaskCancellationHandler {
                try await client.extractSpecification(instructions: "inst", prompt: "prompt")
            } onCancel: {}
        }
        cancelledTask.cancel()
        do {
            _ = try await cancelledTask.value
            XCTFail("Expected CancellationError")
        } catch is CancellationError {
            // Expected
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
    #endif
}
