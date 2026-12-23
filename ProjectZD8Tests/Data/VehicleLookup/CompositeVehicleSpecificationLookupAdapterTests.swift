import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `CompositeVehicleSpecificationLookupAdapter` の非 PII RAG・NHTSA VIN 制限・障害耐性・URL 正規化を検証します。
final class CompositeVehicleSpecificationLookupAdapterTests: XCTestCase {
    private let publicDNS = VehicleLookupStubDNSResolver(
        responses: [
            "www.wikidata.org": .success(["93.184.216.34"]),
            "ja.wikipedia.org": .success(["93.184.216.35"]),
            "en.wikipedia.org": .success(["93.184.216.36"]),
            "vpic.nhtsa.dot.gov": .success(["93.184.216.37"]),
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

    /// `allowVINTransmission == false` 時は NHTSA を一切呼ばず、オフライン辞書と非 PII ナレッジ検索のみ統合することを検証します。
    ///
    /// 責務: VIN がクエリにあっても NHTSA 通信 0 回・Wikidata/Wikipedia クエリへの VIN 非混入・出典 URL 保持を確認します。
    func testNonVINSearchNeverCallsNHTSAAndCombinesOfflineWithKnowledgeCandidates() async throws {
        let adapter = makeAdapter()
        let wikidataURL = "https://www.wikidata.org/w/api.php?action=wbsearchentities"
            + "&search=Subaru%20BRZ%203BA-ZD8%202024&language=ja&uselang=ja&format=json&limit=5"
        let wikipediaURL = "https://ja.wikipedia.org/w/api.php?action=query&list=search"
            + "&srsearch=Subaru%20BRZ%203BA-ZD8%202024&srlimit=5&utf8=1&format=json"

        let wikidataJSON = #"{"search":[{"id":"Q109536932","label":"Subaru BRZ","description":"2024 sports car"}]}"#
        let wikipediaJSON = #"{"query":{"search":[{"pageid":555,"title":"スバル・BRZ","snippet":"3BA-ZD8 sports coupe"}]}}"#
        VehicleLookupStubbedNetwork.shared.stub(wikidataURL, .response(status: 200, body: Data(wikidataJSON.utf8)))
        VehicleLookupStubbedNetwork.shared.stub(wikipediaURL, .response(status: 200, body: Data(wikipediaJSON.utf8)))

        let query = VehicleSpecificationQuery(
            vin: "JF1ZD8A10N9000123",
            modelCode: "3BA-ZD8",
            manufacturer: "Subaru",
            name: "BRZ",
            modelYear: 2024,
            locale: Locale(identifier: "ja_JP"),
            allowVINTransmission: false
        )
        let results = try await adapter.lookupSpecifications(matching: query)

        let sentURLs = VehicleLookupStubbedNetwork.shared.requests.compactMap(\.url?.absoluteString)
        XCTAssertEqual(sentURLs.count, 2)
        XCTAssertFalse(sentURLs.contains { $0.contains("vpic.nhtsa.dot.gov") })
        XCTAssertFalse(sentURLs.contains { $0.contains("JF1ZD8A10N9000123") })

        XCTAssertTrue(results.contains { $0.sourceKind == .offlineCatalog && $0.engineModel == "FA24" })
        let wikidata = try XCTUnwrap(results.first { $0.sourceKind == .wikidata })
        XCTAssertEqual(wikidata.manufacturer, "Subaru")
        XCTAssertEqual(wikidata.name, "BRZ")
        XCTAssertEqual(wikidata.modelYear, 2024)
        XCTAssertEqual(wikidata.sourceURL?.absoluteString, "https://www.wikidata.org/wiki/Q109536932")
        XCTAssertTrue(wikidata.requiresConfirmation)
        XCTAssertFalse(wikidata.isAIGenerated)

        let wikipedia = try XCTUnwrap(results.first { $0.sourceKind == .wikipedia })
        XCTAssertEqual(wikipedia.modelCode, "3BA-ZD8")
        XCTAssertEqual(wikipedia.sourceURL?.absoluteString, "https://ja.wikipedia.org/wiki/%E3%82%B9%E3%83%90%E3%83%AB%E3%83%BBBRZ")
        XCTAssertTrue(wikipedia.requiresConfirmation)
    }

    /// キーワード欄に PII のみ入力された場合や VIN 単独検索時は外部通信を行わず、片系失敗時も有効候補を活かすことを検証します。
    ///
    /// 責務: PII 単独入力での無通信・Wikidata 障害時の Wikipedia 単独生存・両系障害かつオフライン 0 件時の明示エラーを確認します。
    func testPIIOnlyQuerySkipsNetworkAndPartialFailureToleranceAndExplicitErrorPropagation() async throws {
        let adapter = makeAdapter()

        let piiOnlyQuery = VehicleSpecificationQuery(
            vin: nil,
            modelCode: nil,
            manufacturer: "owner@example.com",
            name: "JF1ZD8A10N9000123",
            locale: Locale(identifier: "en_US"),
            allowVINTransmission: false
        )
        let piiResults = try await adapter.lookupSpecifications(matching: piiOnlyQuery)
        XCTAssertTrue(piiResults.isEmpty)
        XCTAssertTrue(VehicleLookupStubbedNetwork.shared.requests.isEmpty)

        // Wikidata が HTTP 500 でも Wikipedia が成功すれば候補を返す
        let wikidataURL = "https://www.wikidata.org/w/api.php?action=wbsearchentities"
            + "&search=Alpine%20A110&language=en&uselang=en&format=json&limit=5"
        let wikipediaURL = "https://en.wikipedia.org/w/api.php?action=query&list=search"
            + "&srsearch=Alpine%20A110&srlimit=5&utf8=1&format=json"
        VehicleLookupStubbedNetwork.shared.stub(wikidataURL, .response(status: 500))
        VehicleLookupStubbedNetwork.shared.stub(
            wikipediaURL,
            .response(status: 200, body: Data(#"{"query":{"search":[{"pageid":91,"title":"Alpine A110","snippet":"hybrid coupe"}]}}"#.utf8))
        )
        let partialQuery = VehicleSpecificationQuery(name: "Alpine A110", locale: Locale(identifier: "en_US"), allowVINTransmission: false)
        let partialResults = try await adapter.lookupSpecifications(matching: partialQuery)
        XCTAssertEqual(partialResults.count, 1)
        XCTAssertEqual(partialResults[0].sourceKind, .wikipedia)
        XCTAssertEqual(partialResults[0].powertrain, .hybrid)

        // オフライン候補 0 件かつネットワーク両系失敗時は空成功に潰さずエラーを送出する
        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub(wikidataURL, .response(status: 500))
        VehicleLookupStubbedNetwork.shared.stub(wikipediaURL, .failure(.cannotConnectToHost))
        do {
            _ = try await adapter.lookupSpecifications(matching: partialQuery)
            XCTFail("ネットワーク失敗かつオフライン候補 0 件ではエラーを送出すべき")
        } catch is WikidataWikipediaVehicleLookupError {
            // 期待通り
        }

        // オフライン候補がある場合はネットワーク失敗時もオフライン候補を維持する
        let offlineHitQuery = VehicleSpecificationQuery(
            modelCode: "ZD8",
            manufacturer: "Subaru",
            name: "BRZ",
            locale: Locale(identifier: "en_US"),
            allowVINTransmission: false
        )
        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub(
            "https://www.wikidata.org/w/api.php?action=wbsearchentities&search=Subaru%20BRZ%20ZD8&language=en&uselang=en&format=json&limit=5",
            .failure(.cannotConnectToHost)
        )
        VehicleLookupStubbedNetwork.shared.stub(
            "https://en.wikipedia.org/w/api.php?action=query&list=search&srsearch=Subaru%20BRZ%20ZD8&srlimit=5&utf8=1&format=json",
            .failure(.cannotConnectToHost)
        )
        let offlineFallbackResults = try await adapter.lookupSpecifications(matching: offlineHitQuery)
        XCTAssertTrue(offlineFallbackResults.contains { $0.sourceKind == .offlineCatalog && $0.modelCode == "ZD8" })
    }

    /// `allowVINTransmission == true` 時は NHTSA vPIC を照会し、出典 URL から生 VIN を完全に除去することを検証します。
    ///
    /// 責務: `sourceURL` の `https://vpic.nhtsa.dot.gov/api/` 正規化、生 VIN 非露出、NHTSA エラーの型変換を確認します。
    func testExplicitNHTSALookupStripsRawVINFromSourceURLAndMapsErrors() async throws {
        let adapter = makeAdapter()
        let rawVIN = "JF1ZD8A10N9000123"
        let nhtsaURL = "https://vpic.nhtsa.dot.gov/api/vehicles/DecodeVinValuesExtended/\(rawVIN)?format=json"
        let payload = """
        {
          "Results": [
            {
              "Make": "SUBARU",
              "Model": "BRZ",
              "ModelYear": "2022",
              "EngineModel": "FA24",
              "FuelTypePrimary": "Gasoline",
              "FuelTypeSecondary": "Not Applicable",
              "ElectrificationLevel": "",
              "BodyClass": "Coupe"
            }
          ]
        }
        """
        VehicleLookupStubbedNetwork.shared.stub(nhtsaURL, .response(status: 200, body: Data(payload.utf8)))

        let query = VehicleSpecificationQuery(vin: rawVIN, locale: Locale(identifier: "en_US"), allowVINTransmission: true)
        let results = try await adapter.lookupSpecifications(matching: query)

        XCTAssertEqual(results.count, 1)
        let suggestion = results[0]
        XCTAssertEqual(suggestion.sourceKind, .nhtsaVPIC)
        XCTAssertEqual(suggestion.manufacturer, "SUBARU")
        XCTAssertEqual(suggestion.name, "BRZ")
        XCTAssertEqual(suggestion.modelYear, 2022)
        XCTAssertEqual(suggestion.engineModel, "FA24")
        XCTAssertEqual(suggestion.powertrain, .combustion)
        XCTAssertEqual(suggestion.energySources, [.gasoline])
        XCTAssertEqual(suggestion.sourceURL?.absoluteString, "https://vpic.nhtsa.dot.gov/api/")
        XCTAssertFalse(suggestion.sourceURL?.absoluteString.contains(rawVIN) == true)
        XCTAssertTrue(suggestion.requiresConfirmation)
        XCTAssertFalse(suggestion.isAIGenerated)

        // 不正 VIN・該当なし・通信障害が Application ポートエラーへ変換されること
        do {
            _ = try await adapter.lookupSpecifications(
                matching: VehicleSpecificationQuery(vin: "BAD-VIN", allowVINTransmission: true)
            )
            XCTFail("不正 VIN はエラーになるべき")
        } catch let error as VehicleSpecificationLookupError {
            XCTAssertEqual(error, .invalidVINFormat)
        }

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub(nhtsaURL, .response(status: 200, body: Data(#"{"Results":[]}"#.utf8)))
        do {
            _ = try await adapter.lookupSpecifications(matching: query)
            XCTFail("空 Results は noResultFound になるべき")
        } catch let error as VehicleSpecificationLookupError {
            XCTAssertEqual(error, .noResultFound)
        }

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub(nhtsaURL, .response(status: 500))
        do {
            _ = try await adapter.lookupSpecifications(matching: query)
            XCTFail("HTTP 500 は externalLookupFailed になるべき")
        } catch let error as VehicleSpecificationLookupError {
            XCTAssertEqual(error, .externalLookupFailed)
        }
    }

    /// テスト用 `CompositeVehicleSpecificationLookupAdapter` をスタブネットワークで構築します。
    ///
    /// 責務: 公開 DNS スタブと `ephemeral` セッション構成を注入したアダプターを返します。
    private func makeAdapter(
        dnsResolver: any VehicleLookupDNSResolver? = nil
    ) -> CompositeVehicleSpecificationLookupAdapter {
        let sessionConfig = VehicleLookupStubbedNetwork.makeSessionConfiguration()
        let resolver = dnsResolver ?? publicDNS
        return CompositeVehicleSpecificationLookupAdapter(
            offlineCatalog: OfflineVehicleSpecificationCatalog { 2026 },
            wikidataWikipediaClient: WikidataWikipediaVehicleLookupClient(
                dnsResolver: resolver,
                sessionConfiguration: sessionConfig
            ),
            nhtsaClient: NHTSAVPICVehicleLookupClient(
                dnsResolver: resolver,
                sessionConfiguration: sessionConfig
            ),
            currentYearProvider: { 2026 }
        )
    }

    /// 既定イニシャライザの動作と、非 VIN / NHTSA 両経路での `CancellationError` 伝播を検証します。
    ///
    /// 責務: 外部通信中のキャンセルが握り潰されず `CancellationError` として上位へ伝播することを確認します。
    func testDefaultInitAndCancellationPropagation() async throws {
        let defaultAdapter = CompositeVehicleSpecificationLookupAdapter()
        let emptyResult = try await defaultAdapter.lookupSpecifications(
            matching: VehicleSpecificationQuery(allowVINTransmission: false)
        )
        XCTAssertEqual(emptyResult, [])

        let cancelAdapter = makeAdapter(dnsResolver: CancellationDNSResolver())
        await assertThrowsCancellation {
            try await cancelAdapter.lookupSpecifications(
                matching: VehicleSpecificationQuery(
                    name: "Alpine A110",
                    locale: Locale(identifier: "en_US"),
                    allowVINTransmission: false
                )
            )
        }
        await assertThrowsCancellation {
            try await cancelAdapter.lookupSpecifications(
                matching: VehicleSpecificationQuery(
                    vin: "JF1ZD8A10N9000123",
                    locale: Locale(identifier: "en_US"),
                    allowVINTransmission: true
                )
            )
        }
    }

    /// NHTSA `sourceURL` 正規化と空・PII のみの応答除外を検証します。
    ///
    /// 責務: 非 HTTPS・資格情報付き URL の公式ルート正規化、および有効項目 0 件時の空配列返却を確認します。
    func testNormalizedNHTSASourceURLAndEmptySuggestionFiltering() async throws {
        let rawHTTP = try XCTUnwrap(URL(string: "http://vpic.nhtsa.dot.gov/api/vehicles/DecodeVinValuesExtended/VIN123"))
        XCTAssertEqual(
            CompositeVehicleSpecificationLookupAdapter.normalizedNHTSASourceURL(from: rawHTTP).absoluteString,
            "https://vpic.nhtsa.dot.gov/api/"
        )
        let rawWithAuthAndQuery = try XCTUnwrap(
            URL(string: "https://user:pass@vpic.nhtsa.dot.gov/api/vehicles/DecodeVinValuesExtended/VIN123?format=json#top")
        )
        XCTAssertEqual(
            CompositeVehicleSpecificationLookupAdapter.normalizedNHTSASourceURL(from: rawWithAuthAndQuery).absoluteString,
            "https://vpic.nhtsa.dot.gov/api/"
        )
        let rawWithPort = try XCTUnwrap(
            URL(string: "https://vpic.nhtsa.dot.gov:8443/api/vehicles/DecodeVinValuesExtended/VIN123")
        )
        XCTAssertEqual(
            CompositeVehicleSpecificationLookupAdapter.normalizedNHTSASourceURL(from: rawWithPort).absoluteString,
            "https://vpic.nhtsa.dot.gov/api/"
        )

        let adapter = makeAdapter()
        let rawVIN = "JF1ZD8A10N9000123"
        let nhtsaURL = "https://vpic.nhtsa.dot.gov/api/vehicles/DecodeVinValuesExtended/\(rawVIN)?format=json"
        let piiOnlyPayload = """
        {
          "Results": [
            {
              "Make": "owner@example.com",
              "Model": "",
              "ModelYear": "1940",
              "EngineModel": "Not Applicable",
              "FuelTypePrimary": "",
              "FuelTypeSecondary": "",
              "ElectrificationLevel": ""
            }
          ]
        }
        """
        VehicleLookupStubbedNetwork.shared.stub(nhtsaURL, .response(status: 200, body: Data(piiOnlyPayload.utf8)))
        let results = try await adapter.lookupSpecifications(
            matching: VehicleSpecificationQuery(vin: rawVIN, allowVINTransmission: true)
        )
        XCTAssertTrue(results.isEmpty)
    }

    /// NHTSA の各種電動化区分・燃料種別マッピングが正しくドメイン型へ変換されることを検証します。
    ///
    /// 責務: PHEV・HEV・FCEV・BEV・Diesel・LPG・CNG 等の全マッピング経路を確認します。
    func testNHTSAPowertrainAndEnergySourceMappings() async throws {
        let adapter = makeAdapter()
        let rawVIN = "JF1ZD8A10N9000123"
        let nhtsaURL = "https://vpic.nhtsa.dot.gov/api/vehicles/DecodeVinValuesExtended/\(rawVIN)?format=json"
        let query = VehicleSpecificationQuery(vin: rawVIN, allowVINTransmission: true)

        let cases: [(
            electrification: String,
            primary: String,
            secondary: String,
            expectedPowertrain: VehiclePowertrainKind,
            expectedEnergy: [VehicleEnergySource]
        )] = [
            ("Plug-in Hybrid (PHEV)", "Gasoline", "Electric", .plugInHybrid, [.gasoline, .electricity]),
            ("HEV", "Premium", "Electric", .hybrid, [.gasolinePremium, .electricity]),
            ("FCEV", "Hydrogen", "", .fuelCell, [.hydrogen]),
            ("", "Electric", "", .batteryElectric, [.electricity]),
            ("", "Diesel", "LPG", .combustion, [.diesel, .lpg]),
            ("", "Regular", "Compressed Natural Gas (CNG)", .combustion, [.gasolineRegular, .cng]),
        ]

        for entry in cases {
            VehicleLookupStubbedNetwork.shared.reset()
            let payload = """
            {"Results":[{"Make":"TEST","Model":"MODEL","ModelYear":"2024","EngineModel":"",\
            "FuelTypePrimary":"\(entry.primary)","FuelTypeSecondary":"\(entry.secondary)",\
            "ElectrificationLevel":"\(entry.electrification)"}]}
            """
            VehicleLookupStubbedNetwork.shared.stub(nhtsaURL, .response(status: 200, body: Data(payload.utf8)))
            let items = try await adapter.lookupSpecifications(matching: query)
            let result = try XCTUnwrap(items.first)
            XCTAssertEqual(result.powertrain, entry.expectedPowertrain)
            XCTAssertEqual(result.energySources, entry.expectedEnergy)
        }
    }

    /// `"Liquefied Petroleum Gas (LPG)"` に `"petrol"` が誤一致せず `.lpg` のみとなり、`"Petrol"` が `.gasoline` になることを検証します。
    ///
    /// 責務: 単語境界マッチにより `"petroleum"` への `.gasoline` 混入バグを防止できることを確認します。
    func testNHTSALiquefiedPetroleumGasDoesNotMisclassifyAsGasoline() async throws {
        let adapter = makeAdapter()
        let rawVIN = "JF1ZD8A10N9000123"
        let nhtsaURL = "https://vpic.nhtsa.dot.gov/api/vehicles/DecodeVinValuesExtended/\(rawVIN)?format=json"
        let query = VehicleSpecificationQuery(vin: rawVIN, allowVINTransmission: true)

        let lpgPayload = """
        {"Results":[{"Make":"TEST","Model":"LPG","ModelYear":"2024","EngineModel":"",\
        "FuelTypePrimary":"Liquefied Petroleum Gas (LPG)","FuelTypeSecondary":"","ElectrificationLevel":""}]}
        """
        VehicleLookupStubbedNetwork.shared.stub(nhtsaURL, .response(status: 200, body: Data(lpgPayload.utf8)))
        let lpgItems = try await adapter.lookupSpecifications(matching: query)
        let lpgResult = try XCTUnwrap(lpgItems.first)
        XCTAssertEqual(lpgResult.energySources, [.lpg])
        XCTAssertFalse(lpgResult.energySources.contains(.gasoline))

        VehicleLookupStubbedNetwork.shared.reset()
        let petrolPayload = """
        {"Results":[{"Make":"TEST","Model":"PETROL","ModelYear":"2024","EngineModel":"",\
        "FuelTypePrimary":"Petrol","FuelTypeSecondary":"","ElectrificationLevel":""}]}
        """
        VehicleLookupStubbedNetwork.shared.stub(nhtsaURL, .response(status: 200, body: Data(petrolPayload.utf8)))
        let petrolItems = try await adapter.lookupSpecifications(matching: query)
        let petrolResult = try XCTUnwrap(petrolItems.first)
        XCTAssertEqual(petrolResult.energySources, [.gasoline])
    }

    /// ロケール言語解決・記事本文の動力区分判定・PII タイトル候補除外を検証します。
    ///
    /// 責務: `zh-Hans` とフォールバック `"en"`、PHEV/FCEV/BEV/Diesel/Gasoline 検出、PII 候補フィルタを確認します。
    func testKnowledgeLocalePowertrainDetectionAndPIIFiltering() async throws {
        let zhDNS = VehicleLookupStubDNSResolver(
            responses: [
                "www.wikidata.org": .success(["93.184.216.34"]),
                "zh-hans.wikipedia.org": .success(["93.184.216.35"]),
                "en.wikipedia.org": .success(["93.184.216.36"]),
            ]
        )
        let adapter = makeAdapter(dnsResolver: zhDNS)

        let zhWikidataURL = "https://www.wikidata.org/w/api.php?action=wbsearchentities"
            + "&search=Demo%20Car&language=zh-hans&uselang=zh-hans&format=json&limit=5"
        let zhWikipediaURL = "https://zh-hans.wikipedia.org/w/api.php?action=query&list=search"
            + "&srsearch=Demo%20Car&srlimit=5&utf8=1&format=json"
        let zhWikidataJSON = """
        {"search":[
          {"id":"Q1","label":"owner@example.com","description":"should be skipped"},
          {"id":"Q2","label":"Demo Car","description":"プラグインハイブリッド PHEV"}
        ]}
        """
        let zhWikipediaJSON = """
        {"query":{"search":[
          {"pageid":1,"title":"Demo FCEV","snippet":"燃料電池 2024"},
          {"pageid":2,"title":"Demo BEV","snippet":"電気自動車"},
          {"pageid":3,"title":"Demo Diesel","snippet":"ディーゼル車"},
          {"pageid":4,"title":"Demo Petrol","snippet":"ガソリン車"}
        ]}}
        """
        VehicleLookupStubbedNetwork.shared.stub(zhWikidataURL, .response(status: 200, body: Data(zhWikidataJSON.utf8)))
        VehicleLookupStubbedNetwork.shared.stub(zhWikipediaURL, .response(status: 200, body: Data(zhWikipediaJSON.utf8)))

        let zhResults = try await adapter.lookupSpecifications(
            matching: VehicleSpecificationQuery(
                name: "Demo Car",
                locale: Locale(identifier: "zh_Hans_CN"),
                allowVINTransmission: false
            )
        )
        XCTAssertFalse(zhResults.contains { $0.name == "owner@example.com" })
        XCTAssertTrue(zhResults.contains { $0.powertrain == .plugInHybrid && $0.energySources == [.gasoline, .electricity] })
        XCTAssertTrue(zhResults.contains { $0.powertrain == .fuelCell && $0.energySources == [.hydrogen] })
        XCTAssertTrue(zhResults.contains { $0.powertrain == .batteryElectric && $0.energySources == [.electricity] })
        XCTAssertTrue(zhResults.contains { $0.powertrain == .combustion && $0.energySources == [.diesel] })
        XCTAssertTrue(zhResults.contains { $0.powertrain == .combustion && $0.energySources == [.gasoline] })

        VehicleLookupStubbedNetwork.shared.reset()
        let fallbackWikidata = "https://www.wikidata.org/w/api.php?action=wbsearchentities"
            + "&search=Demo%20Fallback&language=en&uselang=en&format=json&limit=5"
        let fallbackWikipedia = "https://en.wikipedia.org/w/api.php?action=query&list=search"
            + "&srsearch=Demo%20Fallback&srlimit=5&utf8=1&format=json"
        VehicleLookupStubbedNetwork.shared.stub(fallbackWikidata, .response(status: 200, body: Data(#"{"search":[]}"#.utf8)))
        VehicleLookupStubbedNetwork.shared.stub(fallbackWikipedia, .response(status: 200, body: Data(#"{"query":{"search":[]}}"#.utf8)))
        _ = try await adapter.lookupSpecifications(
            matching: VehicleSpecificationQuery(name: "Demo Fallback", locale: Locale(identifier: "root"), allowVINTransmission: false)
        )
        XCTAssertTrue(VehicleLookupStubbedNetwork.shared.requests.contains { $0.url?.absoluteString == fallbackWikipedia })
    }

    /// 操作が `CancellationError` を送出することを検証する補助です。
    private func assertThrowsCancellation<T>(
        file: StaticString = #filePath,
        line: UInt = #line,
        _ operation: () async throws -> T
    ) async {
        do {
            _ = try await operation()
            XCTFail("CancellationError を期待したが成功", file: file, line: line)
        } catch is CancellationError {
            // 期待通り
        } catch {
            XCTFail("CancellationError 以外のエラー: \(error)", file: file, line: line)
        }
    }
}

/// 名前解決時に即座に `CancellationError` を送出するテスト用 DNS リゾルバです。
private nonisolated struct CancellationDNSResolver: VehicleLookupDNSResolver {
    /// 常に `CancellationError` を送出してタスク中断パスを再現します。
    func resolveIPAddresses(for host: String) async throws -> [String] {
        throw CancellationError()
    }
}
