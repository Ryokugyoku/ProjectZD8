import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleManagementModelComposition` およびプラットフォーム別 Composition の `localeProvider` DI 対称性を検証します。
@MainActor
final class VehicleManagementModelCompositionTests: XCTestCase {
    /// 同一 `VehicleManagementModel` インスタンスへ渡した `localeProvider` の動的変更が検索・抽出双方へ伝播することを検証します。
    ///
    /// 責務: モデル再生成なしにアカウント言語切替（`ja_JP` → `en_US`）が辞書検索および OCR 構造化抽出へ反映されることを確認します。
    func testDynamicLocaleProviderPropagatesToLookupAndExtractionPorts() async {
        let lookupPort = ControllableVehicleSpecificationLookupPort()
        let ocrPort = ControllableVehicleDocumentOCRPort()
        let extractionPort = ControllableVehicleSpecificationExtractionPort()
        let localeBox = LockedLocaleBox(Locale(identifier: "ja_JP"))

        let model = VehicleSpecificationLookupTestSupport.makeModel(
            lookupPort: lookupPort,
            ocrPort: ocrPort,
            extractionPort: extractionPort,
            localeProvider: { localeBox.current }
        )
        let draft = VehicleProfile(vin: "", name: "BRZ", modelCode: "ZD8")
        model.send(.manualRegistrationRequested)
        model.send(.specificationLookupSheetPresented(currentProfile: draft))

        model.send(.specificationCatalogSearchRequested(query: nil, currentProfile: draft))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { lookupPort.recordedQueries.count == 1 }
        model.send(.specificationDocumentOCRRequested(source: .data(Data([1]), kind: .image), currentProfile: draft))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { extractionPort.recordedCalls.count == 1 }
        XCTAssertEqual(lookupPort.recordedQueries[0].locale, Locale(identifier: "ja_JP"))
        XCTAssertEqual(extractionPort.recordedCalls[0].localeIdentifier, "ja_JP")

        localeBox.current = Locale(identifier: "en_US")
        model.send(.specificationCatalogSearchRequested(query: nil, currentProfile: draft))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { lookupPort.recordedQueries.count == 2 }
        model.send(.specificationDocumentOCRRequested(source: .data(Data([1]), kind: .image), currentProfile: draft))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { extractionPort.recordedCalls.count == 2 }
        XCTAssertEqual(lookupPort.recordedQueries[1].locale, Locale(identifier: "en_US"))
        XCTAssertEqual(extractionPort.recordedCalls[1].localeIdentifier, "en_US")
    }

    /// `VehicleManagementModelComposition.makeModel` が実 PR2/PR3 ポート群と `localeProvider` を接続することを検証します。
    ///
    /// 責務: `CompositeVehicleSpecificationLookupAdapter` / `VisionVehicleDocumentOCRAdapter` / `SafeHTTPWebPageTextFetcher` / 抽出ポートと `localeProvider` 結線を保証します。
    func testCompositionWiresPR2PortsAndDynamicLocaleProvider() async throws {
        let queue = try DatabaseQueue()
        let database = ApplicationDatabaseConnection(openDatabaseQueue: { queue })
        let factory = ProductDatabaseRepositoryFactory()
        let vehicleRepo = factory.makeVehicleRepository(database: database)
        let sessionRepo = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let capabilityRepo = factory.makeVehiclePIDCapabilityRepository(database: database)
        let definitionRepo = factory.makeOBDPIDDefinitionRepository(database: database)

        let localeBox = LockedLocaleBox(Locale(identifier: "ja_JP"))
        let model = VehicleManagementModelComposition.makeModel(
            database: database,
            vehicleRepository: vehicleRepo,
            connectionSessionRepository: sessionRepo,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(
                identification: DemoVehicleIdentificationAdapter()
            ),
            pidCapabilityRepository: capabilityRepo,
            pidDefinitionRepository: definitionRepo,
            localeProvider: { localeBox.current },
            performSynchronizedHistoryOperation: { try await $0() },
            vehicleSessionsDidDelete: {},
            vehicleMaintenanceDidDelete: {},
            connectionVehicleDidResolve: { _, _, _ in },
            unregisteredConnectionDidStart: { _, _ in },
            unregisteredConnectionVehicleDidRegister: { _ in },
            registeredVehicleDidUpdate: { _ in },
            vehicleDidRegister: { _, _ in },
            connectionIdentificationWillBegin: {},
            connectionIdentificationDidEnd: {}
        )

        XCTAssertTrue(model.specificationLookupPort is CompositeVehicleSpecificationLookupAdapter)
        XCTAssertTrue(model.documentOCRPort is VisionVehicleDocumentOCRAdapter)
        XCTAssertTrue(model.specificationExtractionPort is FoundationModelsVehicleSpecExtractor)
        XCTAssertTrue(model.webPageTextFetchPort is SafeHTTPWebPageTextFetcher)
        XCTAssertEqual(model.localeProvider(), Locale(identifier: "ja_JP"))

        localeBox.current = Locale(identifier: "en_US")
        XCTAssertEqual(model.localeProvider(), Locale(identifier: "en_US"))

        model.send(.manualRegistrationRequested)
        model.send(
            .specificationCatalogSearchRequested(
                query: VehicleSpecificationQuery(vin: "JF1ZD8A10N9000123"),
                currentProfile: VehicleProfile(vin: "JF1ZD8A10N9000123", name: "")
            )
        )
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil {
            model.state.specificationLookup.hasSearchedCatalog
        }
        XCTAssertEqual(model.state.specificationLookup.diffPreview?.suggestion.manufacturer, "Subaru")
        XCTAssertEqual(model.state.specificationLookup.diffPreview?.suggestion.sourceKind, .vinDecoded)
    }

    #if os(macOS)
    /// `MacOSApplicationComposition.makeVehicleManagementModel` が PR2 ポート群と `localeProvider` を注入することを検証します。
    ///
    /// 責務: macOS 側 Composition 経路の `localeProvider` と諸元補完ポート対称性を確認します。
    func testMacOSCompositionMakeVehicleManagementModelWiresPR2PortsAndLocaleProvider() throws {
        let queue = try DatabaseQueue()
        let database = ApplicationDatabaseConnection(openDatabaseQueue: { queue })
        let vehicleRepo = MacOSApplicationComposition.makeLocalVehicleRepository(database: database)
        let sessionRepo = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let localeBox = LockedLocaleBox(Locale(identifier: "ja_JP"))

        let model = MacOSApplicationComposition.makeVehicleManagementModel(
            database: database,
            vehicleRepository: vehicleRepo,
            connectionSessionRepository: sessionRepo,
            localeProvider: { localeBox.current }
        )

        XCTAssertTrue(model.specificationLookupPort is CompositeVehicleSpecificationLookupAdapter)
        XCTAssertTrue(model.documentOCRPort is VisionVehicleDocumentOCRAdapter)
        XCTAssertTrue(model.specificationExtractionPort is FoundationModelsVehicleSpecExtractor)
        XCTAssertTrue(model.webPageTextFetchPort is SafeHTTPWebPageTextFetcher)
        XCTAssertEqual(model.localeProvider(), Locale(identifier: "ja_JP"))
        localeBox.current = Locale(identifier: "es_ES")
        XCTAssertEqual(model.localeProvider(), Locale(identifier: "es_ES"))
    }
    #endif

    #if os(iOS)
    /// `IOSApplicationComposition.makeVehicleManagementModel` が PR2/PR3 ポート群と `localeProvider` を注入することを検証します。
    ///
    /// 責務: iOS 側 Composition 経路の `localeProvider` と諸元補完ポート対称性を確認します。
    func testIOSCompositionMakeVehicleManagementModelWiresPR2PortsAndLocaleProvider() throws {
        let queue = try DatabaseQueue()
        let database = ApplicationDatabaseConnection(openDatabaseQueue: { queue })
        let vehicleRepo = IOSApplicationComposition.makeLocalVehicleRepository(database: database)
        let sessionRepo = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let localeBox = LockedLocaleBox(Locale(identifier: "ja_JP"))

        let model = IOSApplicationComposition.makeVehicleManagementModel(
            database: database,
            vehicleRepository: vehicleRepo,
            connectionSessionRepository: sessionRepo,
            localeProvider: { localeBox.current }
        )

        XCTAssertTrue(model.specificationLookupPort is CompositeVehicleSpecificationLookupAdapter)
        XCTAssertTrue(model.documentOCRPort is VisionVehicleDocumentOCRAdapter)
        XCTAssertTrue(model.specificationExtractionPort is FoundationModelsVehicleSpecExtractor)
        XCTAssertTrue(model.webPageTextFetchPort is SafeHTTPWebPageTextFetcher)
        XCTAssertEqual(model.localeProvider(), Locale(identifier: "ja_JP"))
        localeBox.current = Locale(identifier: "es_ES")
        XCTAssertEqual(model.localeProvider(), Locale(identifier: "es_ES"))
    }
    #endif
}
