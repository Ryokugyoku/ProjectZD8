import XCTest
@testable import ProjectZD8

/// `NHTSAVPICVehicleLookupClient` のオプトイン制御・VIN 検証・JSON パース・異常系処理を検証します。
final class NHTSAVPICVehicleLookupClientTests: XCTestCase {
    private let publicDNS = VehicleLookupStubDNSResolver(
        responses: [
            "vpic.nhtsa.dot.gov": .success(["93.184.216.34"]),
            "mirror.nhtsa.example": .success(["93.184.216.35"])
        ]
    )

    override func setUp() {
        super.setUp()
        VehicleLookupStubbedNetwork.shared.reset()
    }

    override func tearDown() {
        VehicleLookupStubbedNetwork.shared.reset()
        super.tearDown()
    }

    /// `allowVINTransmission` の既定 `false` 時に通信せず拒否されることを確認します。
    ///
    /// 責務: ユーザー明示許可なしに VIN が外部へ送信されないこと（`URLProtocol` 呼び出し 0 回）を検証します。
    func testRejectsWithoutSendingRequestWhenVINTransmissionNotAllowed() async throws {
        let client = makeClient()
        let request = NHTSAVPICVehicleLookupRequest(vin: "JF1ZD8A10N9000123")
        XCTAssertFalse(request.allowVINTransmission)

        await assertLookupError(client: client, request: request, expected: .vinTransmissionNotAllowed)
        XCTAssertEqual(VehicleLookupStubbedNetwork.shared.requests.count, 0)
    }

    /// 17 桁 VIN のトリム・大文字正規化および不正桁数・禁止文字（I/O/Q）・記号拒否を確認します。
    ///
    /// 責務: 正規化ルールと送信前バリデーションで不正 VIN 時に通信を行わないことを検証します。
    func testVINValidationAndNormalization() async throws {
        XCTAssertEqual(
            try NHTSAVPICVehicleLookupClient.validateAndNormalizeVIN("  1hgcm82633a004352 \n"),
            "1HGCM82633A004352"
        )

        let client = makeClient()
        let invalidVINs = [
            "",
            "1HGCM82633A00435",
            "1HGCM82633A0043520",
            "1HGCM82633I004352",
            "1HGCM82633O004352",
            "1HGCM82633Q004352",
            "1HGCM82633A-04352",
            "1HGCM82633A 04352"
        ]
        for vin in invalidVINs {
            await assertLookupError(
                client: client,
                request: NHTSAVPICVehicleLookupRequest(vin: vin, allowVINTransmission: true),
                expected: .invalidVINFormat
            )
        }
        XCTAssertEqual(VehicleLookupStubbedNetwork.shared.requests.count, 0)
    }

    /// 正常 JSON のパース・`"Not Applicable"` / 空文字の `nil` 正規化・出典 URL 保持を確認します。
    ///
    /// 責務: トリム済み大文字 VIN での URL 構築、全仕様フィールド変換、リダイレクト後の出典 URL 保持を検証します。
    func testParsesValidJSONNormalizesNotApplicableAndPreservesSourceURL() async throws {
        let client = makeClient()
        let normalizedVIN = "JF1ZD8A10N9000123"
        let initialURL = "https://vpic.nhtsa.dot.gov/api/vehicles/DecodeVinValuesExtended/\(normalizedVIN)?format=json"
        let redirectedURL = "https://mirror.nhtsa.example/api/vehicles/DecodeVinValuesExtended/\(normalizedVIN)?format=json"
        let json = """
        {
          "Results": [
            {
              "Make": " SUBARU ",
              "Model": "BRZ",
              "ModelYear": "2023",
              "EngineModel": "FA24",
              "FuelTypePrimary": "Gasoline",
              "FuelTypeSecondary": "Not Applicable",
              "ElectrificationLevel": "  ",
              "BodyClass": "Coupe"
            }
          ]
        }
        """
        VehicleLookupStubbedNetwork.shared.stub(initialURL, .redirect(status: 302, location: redirectedURL))
        VehicleLookupStubbedNetwork.shared.stub(
            redirectedURL,
            .response(status: 200, headers: ["Content-Type": "application/json"], body: Data(json.utf8))
        )

        let result = try await client.lookup(
            NHTSAVPICVehicleLookupRequest(vin: "  jf1zd8a10n9000123 ", allowVINTransmission: true)
        )
        XCTAssertEqual(result.vin, normalizedVIN)
        XCTAssertEqual(result.make, "SUBARU")
        XCTAssertEqual(result.model, "BRZ")
        XCTAssertEqual(result.modelYear, 2023)
        XCTAssertEqual(result.engineModel, "FA24")
        XCTAssertEqual(result.fuelTypePrimary, "Gasoline")
        XCTAssertNil(result.fuelTypeSecondary)
        XCTAssertNil(result.electrificationLevel)
        XCTAssertEqual(result.bodyClass, "Coupe")
        XCTAssertEqual(result.sourceURL.absoluteString, redirectedURL)
    }

    /// HTTP エラー・不正 JSON・空 `Results`・サイズ超過・ネットワークエラー・SSRF 拒否を確認します。
    ///
    /// 責務: 各種異常応答が対応する `NHTSAVPICVehicleLookupError` ケースへ正しく変換されることを検証します。
    func testHandlesHTTPErrorInvalidJSONEmptyResultsSizeLimitAndNetworkError() async throws {
        let vin = "1HGCM82633A004352"
        let endpoint = "https://vpic.nhtsa.dot.gov/api/vehicles/DecodeVinValuesExtended/\(vin)?format=json"
        let request = NHTSAVPICVehicleLookupRequest(vin: vin, allowVINTransmission: true)

        let exactPayload = Data("{\"Results\":[{\"Make\":\"SUBARU\",\"Model\":\"BRZ\"}]}".utf8)
        let exactClient = makeClient(maxResponseBytes: exactPayload.count)
        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub(endpoint, .response(status: 200, body: exactPayload))
        let exactResult = try await exactClient.lookup(request)
        XCTAssertEqual(exactResult.make, "SUBARU")
        XCTAssertEqual(exactResult.model, "BRZ")

        let smallClient = makeClient(maxResponseBytes: 64)
        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub(endpoint, .response(status: 503))
        await assertLookupError(client: smallClient, request: request, expected: .httpStatusError(503))

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub(endpoint, .response(status: 200, body: Data("{invalid".utf8)))
        await assertLookupError(client: smallClient, request: request, expected: .decodingFailed)

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub(endpoint, .response(status: 200, body: Data("{}".utf8)))
        await assertLookupError(client: smallClient, request: request, expected: .decodingFailed)

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub(endpoint, .response(status: 200, body: Data("{\"Results\":[]}".utf8)))
        await assertLookupError(client: smallClient, request: request, expected: .noResultFound)

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub(endpoint, .response(status: 200, body: Data(repeating: 0x20, count: 65)))
        await assertLookupError(client: smallClient, request: request, expected: .responseTooLarge)

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub(endpoint, .failure(.notConnectedToInternet))
        await assertLookupError(client: smallClient, request: request, expected: .networkFailed)

        let insecureClient = NHTSAVPICVehicleLookupClient(
            baseURL: try XCTUnwrap(URL(string: "http://vpic.nhtsa.dot.gov")),
            dnsResolver: publicDNS,
            sessionConfiguration: VehicleLookupStubbedNetwork.makeSessionConfiguration()
        )
        await assertLookupError(client: insecureClient, request: request, expected: .urlValidationFailed(.insecureScheme))
    }

    /// テスト用 `NHTSAVPICVehicleLookupClient` を構築します。
    private func makeClient(
        maxResponseBytes: Int = NHTSAVPICVehicleLookupClient.defaultMaxResponseBytes
    ) -> NHTSAVPICVehicleLookupClient {
        NHTSAVPICVehicleLookupClient(
            dnsResolver: publicDNS,
            sessionConfiguration: VehicleLookupStubbedNetwork.makeSessionConfiguration(),
            maxResponseBytes: maxResponseBytes
        )
    }

    /// `lookup` が想定するエラーを送出することを検証します。
    private func assertLookupError(
        client: NHTSAVPICVehicleLookupClient,
        request: NHTSAVPICVehicleLookupRequest,
        expected: NHTSAVPICVehicleLookupError,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            _ = try await client.lookup(request)
            XCTFail("エラー \(expected) が期待されたが成功", file: file, line: line)
        } catch let error as NHTSAVPICVehicleLookupError {
            XCTAssertEqual(error, expected, file: file, line: line)
        } catch {
            XCTFail("想定外エラー型: \(error)", file: file, line: line)
        }
    }
}
