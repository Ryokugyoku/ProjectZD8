import Foundation

/// NHTSA vPIC API から取得した車両仕様データを表す DTO です。
nonisolated struct NHTSAVPICVehicleLookupResult: Sendable, Equatable {
    /// 正規化済み（トリム・大文字化）の 17 桁 VIN。
    let vin: String
    /// メーカー名（`Make`）。
    let make: String?
    /// 車種名（`Model`）。
    let model: String?
    /// 年式（`ModelYear`）。
    let modelYear: Int?
    /// エンジン型式（`EngineModel`）。
    let engineModel: String?
    /// 主燃料種別（`FuelTypePrimary`）。
    let fuelTypePrimary: String?
    /// 副燃料種別（`FuelTypeSecondary`）。
    let fuelTypeSecondary: String?
    /// 電動化・動力系区分（`ElectrificationLevel`）。
    let electrificationLevel: String?
    /// 車体種別（`BodyClass`）。
    let bodyClass: String?
    /// 照会に使用した公式出典 URL。
    let sourceURL: URL
}
