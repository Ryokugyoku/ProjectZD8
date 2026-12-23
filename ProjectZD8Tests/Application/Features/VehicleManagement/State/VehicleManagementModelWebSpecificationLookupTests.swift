import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleManagementModel+WebSpecificationLookup` の NHTSA 明示照会・URL 抽出・貼付抽出・世代保護を検証します。
@MainActor
final class VehicleManagementModelWebSpecificationLookupTests: XCTestCase {
    private enum DummyError: Error { case failed }

    /// NHTSA VIN 照会で不正 VIN を事前拒否し、正当 VIN 時のみ `allowVINTransmission: true` で実行することを検証します。
    ///
    /// 責務: 無効 VIN 時の無通信拒否、成功時のプレビュー生成、失敗時の静的エラーキー設定（生 VIN 非露出）を確認します。
    func testNHTSAVINLookupValidationSuccessAndFailure() async throws {
        let lookupPort = ControllableVehicleSpecificationLookupPort()
        let model = VehicleSpecificationLookupTestSupport.makeModel(lookupPort: lookupPort) { Locale(identifier: "en_US") }
        let baseline = VehicleProfile(vin: "", name: "")
        model.send(.manualRegistrationRequested)
        model.send(.specificationLookupSheetPresented(currentProfile: baseline))

        // 17 桁未満・I/O/Q 含む不正 VIN は通信せず即エラー
        model.send(.nhtsaVINLookupRequested(vin: "JF1ZD8A10O9000123", currentProfile: baseline))
        XCTAssertEqual(model.state.specificationLookup.phase, .idle)
        XCTAssertEqual(model.state.specificationLookup.failureKey, "garage.spec_lookup.error.invalid_vin")
        XCTAssertTrue(lookupPort.recordedQueries.isEmpty)

        let nhtsaURL = try XCTUnwrap(URL(string: "https://vpic.nhtsa.dot.gov/api/"))
        let suggestion = VehicleSpecificationSuggestion(
            manufacturer: "Subaru", name: "BRZ", modelYear: 2022,
            sourceKind: .nhtsaVPIC, sourceURL: nhtsaURL, confidence: .high
        )
        lookupPort.nextResult = .success([suggestion])
        model.send(.nhtsaVINLookupRequested(vin: "  jf1zd8a10n9000123  ", currentProfile: baseline))

        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { model.state.specificationLookup.hasSearchedNHTSA }
        XCTAssertEqual(lookupPort.recordedQueries.count, 1)
        XCTAssertEqual(lookupPort.recordedQueries[0].vin, "JF1ZD8A10N9000123")
        XCTAssertTrue(lookupPort.recordedQueries[0].allowVINTransmission)
        XCTAssertEqual(model.state.specificationLookup.diffPreview?.suggestion, suggestion)

        // 失敗時は生 VIN を含まない静的キーを設定
        lookupPort.nextResult = .failure(VehicleSpecificationLookupError.noResultFound)
        model.send(.nhtsaVINLookupRequested(vin: "JF1ZD8A10N9000123", currentProfile: baseline))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil {
            model.state.specificationLookup.failureKey == "garage.spec_lookup.error.nhtsa_not_found"
        }
        XCTAssertEqual(model.state.specificationLookup.phase, .idle)
    }

    /// URL 貼付抽出で HTTPS/ポート/認証情報検証・取得→抽出連結・`resolvedURL` 強制復元が行われることを検証します。
    ///
    /// 責務: 不正 URL の無通信拒否、各 `VehicleWebPageTextFetchError` の個別エラーキー化、`sourceURL` 強制復元を確認します。
    func testWebPageURLSpecificationExtractionEnforcesURLAndMapsErrors() async throws {
        let fetchPort = ControllableVehicleWebPageTextFetchPort()
        let extractionPort = ControllableVehicleSpecificationExtractionPort()
        let model = VehicleSpecificationLookupTestSupport.makeModel(
            extractionPort: extractionPort, webPageTextFetchPort: fetchPort, localeProvider: { Locale(identifier: "ja_JP") }
        )
        let baseline = VehicleProfile(vin: "", name: "")
        model.send(.manualRegistrationRequested)
        model.send(.specificationLookupSheetPresented(currentProfile: baseline))

        for invalid in ["", "http://example.com/spec", "https://user:pass@example.com/spec", "https://example.com:8443/spec"] {
            model.send(.webPageURLSpecificationExtractionRequested(urlText: invalid, currentProfile: baseline))
            XCTAssertEqual(model.state.specificationLookup.failureKey, "garage.spec_lookup.error.invalid_web_url")
        }
        XCTAssertTrue(fetchPort.recordedURLs.isEmpty)

        let resolvedURL = try XCTUnwrap(URL(string: "https://example.com/models/brz"))
        let spoofedURL = try XCTUnwrap(URL(string: "https://phishing.example/evil"))
        fetchPort.nextResult = .success(VehicleWebPageTextFetchResult(text: "Subaru BRZ FA24", resolvedURL: resolvedURL))
        extractionPort.nextResult = .success(
            VehicleSpecificationSuggestion(
                manufacturer: "Subaru", name: "BRZ", engineModel: "FA24",
                sourceKind: .webTextLLM, sourceURL: spoofedURL, confidence: .medium,
                requiresConfirmation: false, isAIGenerated: true
            )
        )
        model.send(.webPageURLSpecificationExtractionRequested(urlText: " https://example.com/start ", currentProfile: baseline))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { model.state.specificationLookup.diffPreview != nil }
        XCTAssertEqual(fetchPort.recordedURLs.first?.absoluteString, "https://example.com/start")
        XCTAssertEqual(extractionPort.recordedCalls.first?.sourceKind, .webText)
        XCTAssertEqual(extractionPort.recordedCalls.first?.sourceURL, resolvedURL)
        XCTAssertEqual(model.state.specificationLookup.diffPreview?.sourceURL, resolvedURL)
        XCTAssertEqual(model.state.specificationLookup.suggestions.first?.sourceURL, resolvedURL)
        XCTAssertTrue(model.state.specificationLookup.diffPreview?.requiresConfirmation == true)

        let errorCases: [(VehicleWebPageTextFetchError, String)] = [
            (.ssrfBlocked, "garage.spec_lookup.error.web_ssrf_blocked"),
            (.disallowedByRobotsTxt, "garage.spec_lookup.error.web_robots_disallowed"),
            (.robotsTxtUnavailable, "garage.spec_lookup.error.web_robots_unavailable"),
            (.unsupportedContentType, "garage.spec_lookup.error.web_unsupported_content"),
            (.responseTooLarge, "garage.spec_lookup.error.web_too_large"),
            (.timedOut, "garage.spec_lookup.error.web_timeout"),
            (.networkFailed, "garage.spec_lookup.error.web_fetch_failed"),
        ]
        for (fetchError, expectedKey) in errorCases {
            fetchPort.nextResult = .failure(fetchError)
            model.send(.webPageURLSpecificationExtractionRequested(urlText: "https://example.com/spec", currentProfile: baseline))
            _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil {
                model.state.specificationLookup.failureKey == expectedKey
            }
        }
    }

    /// 選択テキスト貼付抽出で空文字拒否・任意 HTTPS `sourceURL` 復元・非 HTTPS 破棄が行われることを検証します。
    ///
    /// 責務: `sourceURLText` が有効 HTTPS のみ保持され、HTTP 等は `nil` に強制されることを確認します。
    func testPastedTextExtractionValidatesTextAndRestoresOnlyHTTPSURL() async throws {
        let extractionPort = ControllableVehicleSpecificationExtractionPort()
        let model = VehicleSpecificationLookupTestSupport.makeModel(extractionPort: extractionPort)
        let baseline = VehicleProfile(vin: "", name: "")
        model.send(.manualRegistrationRequested)
        model.send(.specificationLookupSheetPresented(currentProfile: baseline))

        model.send(.pastedTextSpecificationExtractionRequested(text: "  \n ", sourceURLText: nil, currentProfile: baseline))
        XCTAssertEqual(model.state.specificationLookup.failureKey, "garage.spec_lookup.error.pasted_text_empty")
        XCTAssertTrue(extractionPort.recordedCalls.isEmpty)

        extractionPort.nextResult = .success(
            VehicleSpecificationSuggestion(
                manufacturer: "Toyota", name: "GR86", sourceKind: .webTextRules,
                sourceURL: URL(string: "http://spoof.example"), confidence: .low
            )
        )
        model.send(
            .pastedTextSpecificationExtractionRequested(
                text: "Toyota GR86", sourceURLText: "http://insecure.example/gr86", currentProfile: baseline
            )
        )
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { model.state.specificationLookup.diffPreview != nil }
        XCTAssertNil(extractionPort.recordedCalls[0].sourceURL)
        XCTAssertNil(model.state.specificationLookup.diffPreview?.sourceURL)

        let httpsURL = try XCTUnwrap(URL(string: "https://toyota.jp/gr86/"))
        model.send(.pastedTextSpecificationExtractionRequested(text: "Toyota GR86", sourceURLText: " https://toyota.jp/gr86/ ", currentProfile: baseline))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil {
            extractionPort.recordedCalls.count == 2 && model.state.specificationLookup.diffPreview?.sourceURL == httpsURL
        }

        // Web URL / 選択テキスト抽出で有効項目 0 件時は Web 専用キーを返すこと
        extractionPort.nextResult = .success(nil)
        model.send(.pastedTextSpecificationExtractionRequested(text: "No vehicle specs here", sourceURLText: nil, currentProfile: baseline))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil {
            model.state.specificationLookup.failureKey == "garage.spec_lookup.error.web_no_fields"
        }
        XCTAssertEqual(model.state.specificationLookup.phase, .idle)

        // 抽出失敗時は媒体非依存エラーキーを返すこと
        extractionPort.nextResult = .failure(DummyError.failed)
        model.send(.pastedTextSpecificationExtractionRequested(text: "Corrupt spec text", sourceURLText: nil, currentProfile: baseline))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil {
            model.state.specificationLookup.failureKey == "garage.spec_lookup.error.extraction_failed"
        }
        XCTAssertEqual(model.state.specificationLookup.phase, .idle)
    }

    /// URL 貼付抽出で有効項目が 0 件だった場合に `web_no_fields` を返すことを検証します。
    ///
    /// 責務: 書類 OCR 向けの `no_fields` が Web 抽出経路へ誤設定されないことを確認します。
    func testWebPageURLSpecificationExtractionNoFieldsUsesWebSpecificKey() async throws {
        let fetchPort = ControllableVehicleWebPageTextFetchPort()
        let extractionPort = ControllableVehicleSpecificationExtractionPort()
        let model = VehicleSpecificationLookupTestSupport.makeModel(extractionPort: extractionPort, webPageTextFetchPort: fetchPort)
        let baseline = VehicleProfile(vin: "", name: "")
        model.send(.manualRegistrationRequested)
        model.send(.specificationLookupSheetPresented(currentProfile: baseline))

        let resolvedURL = try XCTUnwrap(URL(string: "https://example.com/empty"))
        fetchPort.nextResult = .success(VehicleWebPageTextFetchResult(text: "Menu Footer", resolvedURL: resolvedURL))
        extractionPort.nextResult = .success(nil)
        model.send(.webPageURLSpecificationExtractionRequested(urlText: "https://example.com/empty", currentProfile: baseline))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil {
            model.state.specificationLookup.failureKey == "garage.spec_lookup.error.web_no_fields"
        }
        XCTAssertTrue(model.state.specificationLookup.suggestions.isEmpty)
        XCTAssertEqual(model.state.specificationLookup.phase, .idle)
    }

    /// 編集中 `editingSessionID` 変化・保存開始・`deinit` で Web 抽出タスクが停止し、2 段階目未到達および `phase == .idle` を保つことを検証します。
    ///
    /// 責務: 遅着結果破棄、2 段階目（`extractionPort`）直前中断、`.vehicleSaved` 開始時の `phase = .idle` 復元を検証します。
    func testWebLookupLifecycleCancellationAndSaveResetsPhaseToIdle() async throws {
        let repo = ControllableVehicleRepository()
        let carA = VehicleProfile(vin: "VIN-A", name: "Car A")
        let carB = VehicleProfile(vin: "VIN-B", name: "Car B")
        repo.vehiclesByAccount["acc-1"] = [carA, carB]

        let fetchPort = ControllableVehicleWebPageTextFetchPort()
        fetchPort.holds = true
        let extractionPort = ControllableVehicleSpecificationExtractionPort()
        var model: VehicleManagementModel? = VehicleSpecificationLookupTestSupport.makeModel(
            repository: repo, extractionPort: extractionPort, webPageTextFetchPort: fetchPort
        )
        model?.send(.accountIdentifierChanged("acc-1"))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { model?.state.hasLoadedVehicles == true }

        // 保存開始でタスク停止 + phase == .idle に戻り、保存失敗しても isBusy が残らないこと
        model?.send(.editRequested(carA.id))
        model?.send(.specificationLookupSheetPresented(currentProfile: carA))
        model?.send(.webPageURLSpecificationExtractionRequested(urlText: "https://example.com/a", currentProfile: carA))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { fetchPort.pendingCount == 1 }

        repo.holdsSave = true
        model?.send(.vehicleSaved(carA))
        XCTAssertEqual(model?.state.specificationLookup.phase, .idle)
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { fetchPort.cancellationCount == 1 }
        fetchPort.resumeOldest(with: .failure(CancellationError()))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { repo.saveContinuationsCount == 1 }
        repo.resumeNextSave(with: .failure(DummyError.failed))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { model?.state.editorFailureKey == "garage.error.save" }
        XCTAssertFalse(model?.state.specificationLookup.phase.isBusy == true)

        // editingSessionID 変化後は 2 段階目（extractionPort）を実行せず遅着結果を破棄すること
        model?.send(.webPageURLSpecificationExtractionRequested(urlText: "https://example.com/a", currentProfile: carA))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { fetchPort.pendingCount == 1 }
        model?.send(.editCancelled)
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { fetchPort.cancellationCount == 2 }
        model?.send(.editRequested(carB.id))
        let staleFetchResult = VehicleWebPageTextFetchResult(text: "Subaru BRZ", resolvedURL: try XCTUnwrap(URL(string: "https://example.com/a")))
        fetchPort.resumeOldest(with: .success(staleFetchResult))
        await VehicleSpecificationLookupTestSupport.settle()
        XCTAssertEqual(model?.state.editingVehicle?.id, carB.id)
        XCTAssertNil(model?.state.specificationLookup.diffPreview)
        XCTAssertTrue(extractionPort.recordedCalls.isEmpty)

        // deinit で進行中タスクを確実にキャンセルし、2 段階目へ進まないこと
        model?.send(.specificationLookupSheetPresented(currentProfile: carB))
        model?.send(.webPageURLSpecificationExtractionRequested(urlText: "https://example.com/b", currentProfile: carB))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { fetchPort.pendingCount == 1 }
        model = nil
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { fetchPort.cancellationCount == 3 }
        fetchPort.resumeOldest(with: .success(staleFetchResult))
        await VehicleSpecificationLookupTestSupport.settle()
        XCTAssertTrue(extractionPort.recordedCalls.isEmpty)
    }

    /// NHTSA 照会のキャンセル・エラー分岐・セッション不一致時の遅着破棄を検証します。
    ///
    /// 責務: `CancellationError` 時の状態非汚染、各エラー種別のキー変換、世代交代後の結果破棄を確認します。
    func testNHTSALookupCancellationErrorVariantsAndStaleDiscard() async throws {
        let lookupPort = ControllableVehicleSpecificationLookupPort()
        let model = VehicleSpecificationLookupTestSupport.makeModel(lookupPort: lookupPort)
        let baseline = VehicleProfile(vin: "", name: "Original")

        // シート未表示時は無操作
        model.send(.nhtsaVINLookupRequested(vin: "JF1ZD8A10N9000123", currentProfile: baseline))
        XCTAssertTrue(lookupPort.recordedQueries.isEmpty)

        model.send(.manualRegistrationRequested)
        model.send(.specificationLookupSheetPresented(currentProfile: baseline))

        // 進行中キャンセルで failureKey を設定せず終了
        lookupPort.holds = true
        model.send(.nhtsaVINLookupRequested(vin: "JF1ZD8A10N9000123", currentProfile: baseline))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { lookupPort.pendingCount == 1 }
        model.send(.specificationLookupSheetDismissed)
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { lookupPort.cancellationCount == 1 }
        lookupPort.resumeOldest(with: .failure(CancellationError()))
        await VehicleSpecificationLookupTestSupport.settle()
        XCTAssertNil(model.state.specificationLookup.failureKey)

        // 遅着結果（セッション終了後）破棄と、エラー種別ごとの静的キー設定
        model.send(.specificationLookupSheetPresented(currentProfile: baseline))
        model.send(.nhtsaVINLookupRequested(vin: "JF1ZD8A10N9000123", currentProfile: baseline))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { lookupPort.pendingCount == 1 }
        model.send(.editCancelled)
        model.send(.manualRegistrationRequested)
        let delayedNHTSASuggestion = VehicleSpecificationSuggestion(
            manufacturer: "Subaru", name: "BRZ", sourceKind: .nhtsaVPIC, confidence: .high
        )
        lookupPort.resumeOldest(with: .success([delayedNHTSASuggestion]))
        await VehicleSpecificationLookupTestSupport.settle()
        XCTAssertFalse(model.state.specificationLookup.hasSearchedNHTSA)

        lookupPort.holds = false
        let beforeEditingVehicle = model.state.editingVehicle
        model.send(.specificationLookupSheetPresented(currentProfile: baseline))
        let errorCases: [(Error, String)] = [
            (VehicleSpecificationLookupError.invalidVINFormat, "garage.spec_lookup.error.invalid_vin"),
            (VehicleSpecificationLookupError.externalLookupFailed, "garage.spec_lookup.error.nhtsa_failed"),
            (DummyError.failed, "garage.spec_lookup.error.nhtsa_failed"),
        ]
        for (err, expectedKey) in errorCases {
            lookupPort.nextResult = .failure(err)
            model.send(.nhtsaVINLookupRequested(vin: "JF1ZD8A10N9000123", currentProfile: baseline))
            _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil {
                model.state.specificationLookup.failureKey == expectedKey
            }
        }
        XCTAssertEqual(model.state.editingVehicle, beforeEditingVehicle)
    }

    /// Web URL 取得後の安全再検証・抽出失敗・抽出中キャンセル・遅着失敗破棄を検証します。
    ///
    /// 責務: `resolvedURL` 非 HTTPS 時の SSRF ブロック、抽出失敗キー設定、貼付抽出キャンセルを確認します。
    func testWebFetchUnsafeResolvedURLExtractionFailureAndPastedCancellation() async throws {
        let fetchPort = ControllableVehicleWebPageTextFetchPort()
        let extractionPort = ControllableVehicleSpecificationExtractionPort()
        let model = VehicleSpecificationLookupTestSupport.makeModel(
            extractionPort: extractionPort, webPageTextFetchPort: fetchPort
        )
        let baseline = VehicleProfile(vin: "", name: "")
        model.send(.manualRegistrationRequested)
        model.send(.specificationLookupSheetPresented(currentProfile: baseline))

        // .invalidURL マッピング
        fetchPort.nextResult = .failure(VehicleWebPageTextFetchError.invalidURL)
        model.send(.webPageURLSpecificationExtractionRequested(urlText: "https://example.com/x", currentProfile: baseline))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil {
            model.state.specificationLookup.failureKey == "garage.spec_lookup.error.invalid_web_url"
        }

        // resolvedURL が非 HTTPS の場合は SSRF ブロックし抽出へ進まない
        let insecureResolved = try XCTUnwrap(URL(string: "http://example.com/downgraded"))
        fetchPort.nextResult = .success(VehicleWebPageTextFetchResult(text: "Subaru BRZ", resolvedURL: insecureResolved))
        model.send(.webPageURLSpecificationExtractionRequested(urlText: "https://example.com/start", currentProfile: baseline))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil {
            model.state.specificationLookup.failureKey == "garage.spec_lookup.error.web_ssrf_blocked"
        }
        XCTAssertTrue(extractionPort.recordedCalls.isEmpty)

        // 取得成功後の抽出失敗は extraction_failed
        let safeResolved = try XCTUnwrap(URL(string: "https://example.com/ok"))
        fetchPort.nextResult = .success(VehicleWebPageTextFetchResult(text: "Subaru BRZ", resolvedURL: safeResolved))
        extractionPort.nextResult = .failure(DummyError.failed)
        model.send(.webPageURLSpecificationExtractionRequested(urlText: "https://example.com/ok", currentProfile: baseline))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil {
            model.state.specificationLookup.failureKey == "garage.spec_lookup.error.extraction_failed"
        }

        // 貼付抽出のキャンセルと、Web 抽出成功・失敗の遅着破棄
        extractionPort.holds = true
        model.send(.pastedTextSpecificationExtractionRequested(text: "Subaru BRZ", sourceURLText: nil, currentProfile: baseline))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { extractionPort.pendingCount == 1 }
        model.send(.specificationLookupSheetDismissed)
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { extractionPort.cancellationCount == 1 }
        extractionPort.resumeOldest(with: .failure(CancellationError()))

        model.send(.specificationLookupSheetPresented(currentProfile: baseline))
        model.send(.pastedTextSpecificationExtractionRequested(text: "Subaru BRZ", sourceURLText: nil, currentProfile: baseline))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { extractionPort.pendingCount == 1 }
        model.send(.editCancelled)
        extractionPort.resumeOldest(with: .failure(DummyError.failed))
        await VehicleSpecificationLookupTestSupport.settle()
        XCTAssertNil(model.state.specificationLookup.failureKey)

        // 貼付抽出の成功結果も editCancelled 後は破棄される
        model.send(.manualRegistrationRequested)
        model.send(.specificationLookupSheetPresented(currentProfile: baseline))
        model.send(.pastedTextSpecificationExtractionRequested(text: "Subaru BRZ", sourceURLText: nil, currentProfile: baseline))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { extractionPort.pendingCount == 1 }
        model.send(.editCancelled)
        let delayedWebSuggestion = VehicleSpecificationSuggestion(manufacturer: "Subaru", name: "BRZ", sourceKind: .webTextLLM, confidence: .medium)
        extractionPort.resumeOldest(with: .success(delayedWebSuggestion))
        await VehicleSpecificationLookupTestSupport.settle()
        XCTAssertTrue(model.state.specificationLookup.suggestions.isEmpty)
        XCTAssertNil(model.state.specificationLookup.diffPreview)
    }

    /// `.specificationLookupCancelled` 送信時にシートを閉じず進行中の NHTSA / Web URL / 貼付抽出タスクのみ停止することを検証します。
    ///
    /// 責務: `phase == .idle`・`isSheetPresented == true`・`failureKey == nil`・各タスクキャンセルおよび Web 2 段階目未到達を確認します。
    func testSpecificationLookupCancelledStopsTasksPreservingSheet() async throws {
        let lookupPort = ControllableVehicleSpecificationLookupPort()
        let fetchPort = ControllableVehicleWebPageTextFetchPort()
        let extractionPort = ControllableVehicleSpecificationExtractionPort()
        lookupPort.holds = true
        fetchPort.holds = true
        extractionPort.holds = true
        let model = VehicleSpecificationLookupTestSupport.makeModel(
            lookupPort: lookupPort, extractionPort: extractionPort, webPageTextFetchPort: fetchPort
        )
        let baseline = VehicleProfile(vin: "", name: "")
        model.send(.manualRegistrationRequested)
        model.send(.specificationLookupSheetPresented(currentProfile: baseline))

        model.send(.nhtsaVINLookupRequested(vin: "JF1ZD8A10N9000123", currentProfile: baseline))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { lookupPort.pendingCount == 1 }
        model.send(.specificationLookupCancelled)
        XCTAssertEqual(model.state.specificationLookup.phase, .idle)
        XCTAssertTrue(model.state.specificationLookup.isSheetPresented)
        XCTAssertNil(model.state.specificationLookup.failureKey)
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { lookupPort.cancellationCount == 1 }
        lookupPort.resumeOldest(with: .failure(CancellationError()))

        model.send(.webPageURLSpecificationExtractionRequested(urlText: "https://example.com/spec", currentProfile: baseline))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { fetchPort.pendingCount == 1 }
        model.send(.specificationLookupCancelled)
        XCTAssertEqual(model.state.specificationLookup.phase, .idle)
        XCTAssertTrue(model.state.specificationLookup.isSheetPresented)
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { fetchPort.cancellationCount == 1 }
        fetchPort.resumeOldest(with: .success(VehicleWebPageTextFetchResult(text: "BRZ", resolvedURL: try XCTUnwrap(URL(string: "https://example.com/spec")))))
        await VehicleSpecificationLookupTestSupport.settle()
        XCTAssertTrue(extractionPort.recordedCalls.isEmpty)

        model.send(.pastedTextSpecificationExtractionRequested(text: "Subaru BRZ", sourceURLText: nil, currentProfile: baseline))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { extractionPort.pendingCount == 1 }
        model.send(.specificationLookupCancelled)
        XCTAssertEqual(model.state.specificationLookup.phase, .idle)
        XCTAssertTrue(model.state.specificationLookup.isSheetPresented)
        XCTAssertNil(model.state.specificationLookup.failureKey)
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { extractionPort.cancellationCount == 1 }
        extractionPort.resumeOldest(with: .failure(CancellationError()))
    }

    /// アカウント切替時に NHTSA / Web URL / 貼付抽出の進行中タスクを停止し、遅着成功・失敗を破棄することを検証します。
    ///
    /// 責務: `activateAccount` でのタスクキャンセルと `accountGeneration` / `accountIdentifier` 不一致結果の完全遮断を確認します。
    func testAccountSwitchCancelsWebAndNHTSALookupTasksAndDiscardsStaleOutcomes() async throws {
        let repo = ControllableVehicleRepository()
        let carA = VehicleProfile(vin: "VIN-A", name: "Car A")
        repo.vehiclesByAccount["acc-1"] = [carA]
        repo.vehiclesByAccount["acc-2"] = []
        let lookupPort = ControllableVehicleSpecificationLookupPort()
        let fetchPort = ControllableVehicleWebPageTextFetchPort()
        let extractionPort = ControllableVehicleSpecificationExtractionPort()
        lookupPort.holds = true
        fetchPort.holds = true
        extractionPort.holds = true
        let model = VehicleSpecificationLookupTestSupport.makeModel(
            repository: repo, lookupPort: lookupPort, extractionPort: extractionPort, webPageTextFetchPort: fetchPort
        )
        let staleSuggestion = VehicleSpecificationSuggestion(manufacturer: "Subaru", name: "BRZ", sourceKind: .nhtsaVPIC, confidence: .high)

        await prepareAccount1LookupSheet(model: model, car: carA)
        model.send(.nhtsaVINLookupRequested(vin: "JF1ZD8A10N9000123", currentProfile: carA))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { lookupPort.pendingCount == 1 }
        await switchToAccount2(model: model)
        XCTAssertEqual(lookupPort.cancellationCount, 1)
        lookupPort.resumeOldest(with: .success([staleSuggestion]))
        await assertCleanAccount2State(model: model)

        await prepareAccount1LookupSheet(model: model, car: carA)
        model.send(.webPageURLSpecificationExtractionRequested(urlText: "https://example.com/a", currentProfile: carA))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { fetchPort.pendingCount == 1 }
        await switchToAccount2(model: model)
        XCTAssertEqual(fetchPort.cancellationCount, 1)
        let resolvedURL = try XCTUnwrap(URL(string: "https://example.com/a"))
        fetchPort.resumeOldest(with: .success(VehicleWebPageTextFetchResult(text: "Subaru BRZ", resolvedURL: resolvedURL)))
        await assertCleanAccount2State(model: model)
        XCTAssertTrue(extractionPort.recordedCalls.isEmpty)

        await prepareAccount1LookupSheet(model: model, car: carA)
        model.send(.nhtsaVINLookupRequested(vin: "JF1ZD8A10N9000123", currentProfile: carA))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { lookupPort.pendingCount == 1 }
        await switchToAccount2(model: model)
        XCTAssertEqual(lookupPort.cancellationCount, 2)
        lookupPort.resumeOldest(with: .failure(DummyError.failed))
        await assertCleanAccount2State(model: model)

        await prepareAccount1LookupSheet(model: model, car: carA)
        model.send(.pastedTextSpecificationExtractionRequested(text: "Subaru BRZ", sourceURLText: nil, currentProfile: carA))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { extractionPort.pendingCount == 1 }
        await switchToAccount2(model: model)
        XCTAssertEqual(extractionPort.cancellationCount, 1)
        extractionPort.resumeOldest(with: .failure(DummyError.failed))
        await assertCleanAccount2State(model: model)

        await prepareAccount1LookupSheet(model: model, car: carA)
        model.send(.pastedTextSpecificationExtractionRequested(text: "Subaru BRZ", sourceURLText: nil, currentProfile: carA))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { extractionPort.pendingCount == 1 }
        await switchToAccount2(model: model)
        XCTAssertEqual(extractionPort.cancellationCount, 2)
        extractionPort.resumeOldest(with: .success(staleSuggestion))
        await assertCleanAccount2State(model: model)
    }

    /// `acc-1` へ切り替えて車両編集と諸元補完シートを開きます。
    ///
    /// 責務: アカウント切替検証前の共通セットアップを簡潔に整えます。
    private func prepareAccount1LookupSheet(model: VehicleManagementModel, car: VehicleProfile) async {
        model.send(.accountIdentifierChanged("acc-1"))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { model.state.hasLoadedVehicles }
        model.send(.editRequested(car.id))
        model.send(.specificationLookupSheetPresented(currentProfile: car))
    }

    /// `acc-2` へ切り替えて一覧読込完了まで待機します。
    ///
    /// 責務: `activateAccount` によるタスクキャンセルと状態初期化完了を決定論的に待ち合わせます。
    private func switchToAccount2(model: VehicleManagementModel) async {
        model.send(.accountIdentifierChanged("acc-2"))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { model.state.hasLoadedVehicles && model.state.phase == .idle }
    }

    /// アカウント切替後の新アカウント諸元補完状態が一切汚染されていないことを検証します。
    ///
    /// 責務: 遅着結果・遅着エラーの破棄後に検索フラグ・候補・プレビュー・エラーが初期値のまま保たれることを確認します。
    private func assertCleanAccount2State(model: VehicleManagementModel) async {
        await VehicleSpecificationLookupTestSupport.settle()
        XCTAssertFalse(model.state.specificationLookup.hasSearchedNHTSA)
        XCTAssertTrue(model.state.specificationLookup.suggestions.isEmpty)
        XCTAssertNil(model.state.specificationLookup.diffPreview)
        XCTAssertNil(model.state.specificationLookup.failureKey)
    }
}
