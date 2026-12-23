import Foundation

/// NHTSA vPIC API を利用して 17 桁 VIN から車両仕様を取得するクライアントです。
nonisolated struct NHTSAVPICVehicleLookupClient: Sendable {
    /// 既定の最大応答バイト数（2MB）。
    static let defaultMaxResponseBytes = 2 * 1024 * 1024
    private static let vinRegex = try? NSRegularExpression(pattern: #"^[A-HJ-NPR-Z0-9]{17}\z"#)

    private struct RawResponse: Decodable {
        let Results: [RawRecord]?
    }

    private struct RawRecord: Decodable {
        let Make: String?
        let Model: String?
        let ModelYear: String?
        let EngineModel: String?
        let FuelTypePrimary: String?
        let FuelTypeSecondary: String?
        let ElectrificationLevel: String?
        let BodyClass: String?
    }

    private let baseURL: URL
    private let transport: VehicleLookupHTTPTransport
    private let maxResponseBytes: Int

    /// NHTSA vPIC クライアントを生成します。
    ///
    /// 責務: ベース URL・DNS リゾルバ・`ephemeral` 通信構成・応答サイズ上限を保持します。
    /// - Parameters:
    ///   - baseURL: vPIC API ベース URL。既定は `https://vpic.nhtsa.dot.gov`。
    ///   - dnsResolver: ドメイン名解決に使うリゾルバ。
    ///   - sessionConfiguration: テスト用 `protocolClasses` 等を注入できる通信構成。
    ///   - maxResponseBytes: 実受信サイズ上限バイト数。
    init(
        baseURL: URL = URL(string: "https://vpic.nhtsa.dot.gov")!,
        dnsResolver: any VehicleLookupDNSResolver = SystemVehicleLookupDNSResolver(),
        sessionConfiguration: URLSessionConfiguration? = nil,
        maxResponseBytes: Int = defaultMaxResponseBytes
    ) {
        self.baseURL = baseURL
        let configuration = sessionConfiguration ?? VehicleLookupSessionConfiguration.make()
        self.transport = VehicleLookupHTTPTransport(
            urlValidator: VehicleLookupURLValidator(dnsResolver: dnsResolver),
            sessionConfiguration: configuration
        )
        self.maxResponseBytes = maxResponseBytes
    }

    /// 17 桁 VIN から車両仕様を照会します。
    ///
    /// 責務: `allowVINTransmission == true` かつ有効な VIN 形式を事前検証し、SSRF 防御済み通信で仕様を取得・正規化して返します。
    /// - Parameter request: VIN と送信許可フラグを含むリクエスト DTO。
    /// - Returns: 正規化済み車両仕様と出典 URL を含む DTO。
    func lookup(_ request: NHTSAVPICVehicleLookupRequest) async throws -> NHTSAVPICVehicleLookupResult {
        guard request.allowVINTransmission else {
            throw NHTSAVPICVehicleLookupError.vinTransmissionNotAllowed
        }
        let normalizedVIN = try Self.validateAndNormalizeVIN(request.vin)
        let endpointURL = try makeEndpointURL(for: normalizedVIN)

        let payload: Data
        let finalURL: URL
        do {
            let response = try await transport.fetchDataWithValidatedRedirects(
                initialURL: endpointURL,
                maxRedirects: 3,
                maxBytes: maxResponseBytes
            )
            payload = response.data
            finalURL = response.finalURL
        } catch let error as SafeHTTPWebPageFetchError {
            throw Self.mapFetchError(error)
        }

        return try Self.decodeResult(from: payload, vin: normalizedVIN, sourceURL: finalURL)
    }

    /// VIN をトリム・大文字化し、17 桁（`I`/`O`/`Q` 除外）形式を検証します。
    ///
    /// 責務: ネットワーク送信前に不正 VIN 形式を拒否します。
    static func validateAndNormalizeVIN(_ vin: String) throws -> String {
        let normalized = vin.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let range = NSRange(normalized.startIndex..<normalized.endIndex, in: normalized)
        guard let regex = vinRegex,
              regex.firstMatch(in: normalized, range: range) != nil else {
            throw NHTSAVPICVehicleLookupError.invalidVINFormat
        }
        return normalized
    }

    /// `DecodeVinValuesExtended` エンドポイント URL を構築します。
    ///
    /// 責務: 正規化済み VIN をパスへ埋め込んだ JSON 要求 URL を返します。
    private func makeEndpointURL(for normalizedVIN: String) throws -> URL {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: true) else {
            throw NHTSAVPICVehicleLookupError.urlValidationFailed(.invalidURL)
        }
        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = "\(basePath)/api/vehicles/DecodeVinValuesExtended/\(normalizedVIN)"
        components.queryItems = [URLQueryItem(name: "format", value: "json")]
        guard let url = components.url else {
            throw NHTSAVPICVehicleLookupError.urlValidationFailed(.invalidURL)
        }
        return url
    }

    /// JSON 応答を解析して `NHTSAVPICVehicleLookupResult` を組み立てます。
    ///
    /// 責務: `Results[0]` を取り出し、空文字や `"Not Applicable"` を `nil` に正規化します。
    private static func decodeResult(
        from data: Data,
        vin: String,
        sourceURL: URL
    ) throws -> NHTSAVPICVehicleLookupResult {
        let decoded: RawResponse
        do {
            decoded = try JSONDecoder().decode(RawResponse.self, from: data)
        } catch {
            throw NHTSAVPICVehicleLookupError.decodingFailed
        }
        guard let results = decoded.Results else {
            throw NHTSAVPICVehicleLookupError.decodingFailed
        }
        guard let first = results.first else {
            throw NHTSAVPICVehicleLookupError.noResultFound
        }
        let yearString = normalizeField(first.ModelYear)
        return NHTSAVPICVehicleLookupResult(
            vin: vin,
            make: normalizeField(first.Make),
            model: normalizeField(first.Model),
            modelYear: yearString.flatMap(Int.init),
            engineModel: normalizeField(first.EngineModel),
            fuelTypePrimary: normalizeField(first.FuelTypePrimary),
            fuelTypeSecondary: normalizeField(first.FuelTypeSecondary),
            electrificationLevel: normalizeField(first.ElectrificationLevel),
            bodyClass: normalizeField(first.BodyClass),
            sourceURL: sourceURL
        )
    }

    /// フィールド値をトリムし、空文字や `"Not Applicable"` を `nil` へ正規化します。
    ///
    /// 責務: NHTSA 固有の未該当表記を Swift の `nil` へ揃えます。
    private static func normalizeField(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              trimmed.caseInsensitiveCompare("Not Applicable") != .orderedSame else {
            return nil
        }
        return trimmed
    }

    /// 共通トランスポートエラーを NHTSA クライアントのエラー型へ変換します。
    ///
    /// 責務: ネットワーク・サイズ超過・ステータス異常・URL 検証失敗を対応するケースへ写像します。
    private static func mapFetchError(_ error: SafeHTTPWebPageFetchError) -> NHTSAVPICVehicleLookupError {
        switch error {
        case .urlValidationFailed(let validationError):
            return .urlValidationFailed(validationError)
        case .httpStatusError(let code):
            return .httpStatusError(code)
        case .responseTooLarge:
            return .responseTooLarge
        case .tooManyRedirects, .invalidRedirect, .timedOut, .networkFailed,
             .robotsTxtUnavailable, .disallowedByRobotsTxt,
             .unsupportedContentType, .unreadableTextEncoding:
            return .networkFailed
        }
    }
}
