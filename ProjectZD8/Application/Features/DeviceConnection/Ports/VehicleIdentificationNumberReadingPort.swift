/// 応答した車両からVINおよび非VINのOBD由来識別子を読み取る能力です。
@MainActor
protocol VehicleIdentificationNumberReadingPort: AnyObject {
    /// 車両のVINを読み取ります。
    ///
    /// 責務: 1回の問い合わせで車両のVINを読み取ります。
    /// - Returns: 読み取ったVIN。車両がVINを返さない・解釈できない場合は `nil`。
    /// - Throws: 送受信の失敗・キャンセルなど、読取を完了できなかった場合のエラー。
    func readVehicleIdentificationNumber() async throws -> String?

    /// 車両のVINおよび非VINのOBD由来識別子を読み取ります。
    ///
    /// 責務: 1回の問い合わせで車両のVINまたは非VIN識別子を読み取ります。
    /// - Returns: 読み取った識別子。車両が返さない・解釈できない場合は空値。
    /// - Throws: 送受信の失敗・キャンセルなど、読取を完了できなかった場合のエラー。
    func readVehicleIdentifier() async throws -> AdapterLinkVehicleIdentifier
}

extension VehicleIdentificationNumberReadingPort {
    /// VINのみを返す既存実装向けの既定の識別読取です。
    ///
    /// 責務: `readVehicleIdentificationNumber()` の結果だけを `AdapterLinkVehicleIdentifier` へ包んで返します。
    /// - Returns: VINのみを保持した識別結果。
    /// - Throws: `readVehicleIdentificationNumber()` が投げたエラー。
    func readVehicleIdentifier() async throws -> AdapterLinkVehicleIdentifier {
        AdapterLinkVehicleIdentifier(vin: try await readVehicleIdentificationNumber(), obdIdentifier: nil)
    }
}
