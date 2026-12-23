import Foundation
@testable import ProjectZD8
import ZD8Domain

/// 既存単体テスト向けに諸元補完ポートの最小スタブと互換初期化子を提供します。
///
/// 責務: 本番コードへデフォルト引数の逃げ道を作らず、既存テスト群の `VehicleManagementModel` 初期化を安全に補完します。
extension VehicleManagementModel {
    /// 既存単体テスト互換用の最小スタブ注入初期化子です。
    ///
    /// 責務: 新規追加の PR2 必須境界へテスト用スタブと固定ロケールを注入して指定初期化子へ委譲します。
    convenience init(
        state: VehicleManagementState,
        repository: any VehicleRepository,
        identifyForConnection: IdentifyVehicleForConnectionUseCase,
        photoImporter: any VehiclePhotoImportPort,
        pidCapabilityRepository: (any VehiclePIDCapabilityRepository)? = nil,
        pidDefinitionRepository: (any OBDPIDDefinitionRepository)? = nil,
        loadVehicleActivitySummaries: LoadVehicleActivitySummariesUseCase? = nil,
        deleteVehicleWithSessions: DeleteVehicleWithSessionsUseCase? = nil,
        synchronizeVehicles: SynchronizeVehiclesUseCase? = nil,
        vehicleSessionsDidDelete: @escaping @MainActor () -> Void = {},
        vehicleMaintenanceDidDelete: @escaping @MainActor () -> Void = {},
        connectionVehicleDidResolve: @escaping @MainActor (
            VehicleProfile,
            OBDConnectionEndpoint,
            VehicleIdentificationSnapshot
        ) -> Void = { _, _, _ in },
        unregisteredConnectionDidStart: @escaping @MainActor (
            OBDConnectionEndpoint,
            VehicleIdentificationSnapshot
        ) -> Void = { _, _ in },
        unregisteredConnectionVehicleDidRegister: @escaping @MainActor (VehicleProfile) -> Void = { _ in },
        registeredVehicleDidUpdate: @escaping @MainActor (VehicleProfile) -> Void = { _ in },
        vehicleDidRegister: @escaping @MainActor (VehicleProfile, String) throws -> Void = { _, _ in },
        connectionIdentificationWillBegin: @escaping @MainActor () -> Void = {},
        connectionIdentificationDidEnd: @escaping @MainActor () -> Void = {}
    ) {
        self.init(
            state: state,
            repository: repository,
            identifyForConnection: identifyForConnection,
            photoImporter: photoImporter,
            specificationLookupPort: StubVehicleSpecificationLookupPort(),
            documentOCRPort: StubVehicleDocumentOCRPort(),
            specificationExtractionPort: StubVehicleSpecificationExtractionPort(),
            webPageTextFetchPort: StubVehicleWebPageTextFetchPort(),
            localeProvider: { Locale(identifier: "en_US") },
            pidCapabilityRepository: pidCapabilityRepository,
            pidDefinitionRepository: pidDefinitionRepository,
            loadVehicleActivitySummaries: loadVehicleActivitySummaries,
            deleteVehicleWithSessions: deleteVehicleWithSessions,
            synchronizeVehicles: synchronizeVehicles,
            vehicleSessionsDidDelete: vehicleSessionsDidDelete,
            vehicleMaintenanceDidDelete: vehicleMaintenanceDidDelete,
            connectionVehicleDidResolve: connectionVehicleDidResolve,
            unregisteredConnectionDidStart: unregisteredConnectionDidStart,
            unregisteredConnectionVehicleDidRegister: unregisteredConnectionVehicleDidRegister,
            registeredVehicleDidUpdate: registeredVehicleDidUpdate,
            vehicleDidRegister: vehicleDidRegister,
            connectionIdentificationWillBegin: connectionIdentificationWillBegin,
            connectionIdentificationDidEnd: connectionIdentificationDidEnd
        )
    }
}

/// 既存テスト向けの空結果スタブ辞書検索ポートです。
nonisolated struct StubVehicleSpecificationLookupPort: VehicleSpecificationLookupPort {
    /// 常に空配列を返します。
    func lookupSpecifications(matching query: VehicleSpecificationQuery) async throws -> [VehicleSpecificationSuggestion] {
        []
    }
}

/// 既存テスト向けのスタブ書類 OCR ポートです。
nonisolated struct StubVehicleDocumentOCRPort: VehicleDocumentOCRPort {
    /// 常に空文字認識エラーを返します。
    func extractNonPIIText(from source: VehicleDocumentSource) async throws -> String {
        throw VehicleDocumentOCRError.emptyRecognizedText
    }
}

/// 既存テスト向けのスタブ諸元構造化抽出ポートです。
nonisolated struct StubVehicleSpecificationExtractionPort: VehicleSpecificationExtractionPort {
    /// 常に `nil` を返します。
    func extractSpecification(
        from nonPIIText: String,
        sourceKind: VehicleSpecificationTextSourceKind,
        sourceURL: URL?,
        locale: Locale
    ) async throws -> VehicleSpecificationSuggestion? {
        nil
    }
}

/// 既存テスト向けのスタブ Web テキスト取得ポートです。
nonisolated struct StubVehicleWebPageTextFetchPort: VehicleWebPageTextFetchPort {
    /// 常にネットワーク失敗エラーを返します。
    func fetchVisibleText(from url: URL) async throws -> VehicleWebPageTextFetchResult {
        throw VehicleWebPageTextFetchError.networkFailed
    }
}
