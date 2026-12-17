/// 常駐リンクの車両識別読取で得たVINおよび非VINのOBD由来識別子の組です。
nonisolated struct AdapterLinkVehicleIdentifier: Equatable, Sendable {
    /// 識別子を何も取得できなかった場合の空値です。
    static let empty = AdapterLinkVehicleIdentifier(vin: nil, obdIdentifier: nil)

    /// 書式を満たす17桁のVINです。未取得または非VINの場合は `nil` です。
    let vin: String?

    /// 空白やNULL埋めを除いた非VINのOBD由来識別子です。VINがある場合や未取得の場合は `nil` です。
    let obdIdentifier: String?

    /// VINと非VIN識別子を指定して生成します。
    ///
    /// 責務: 常駐リンクの `0902` 読取結果を不変の値へまとめます。
    /// - Parameters:
    ///   - vin: 書式を満たすVIN。
    ///   - obdIdentifier: 非VINのOBD由来識別子。
    init(vin: String?, obdIdentifier: String?) {
        self.vin = vin
        self.obdIdentifier = obdIdentifier
    }
}
