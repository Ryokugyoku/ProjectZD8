import ZD8Domain
/// 常駐リンク上で検知した車両について、記録開始に引き継ぐ観測値の組です。
nonisolated struct AdapterLinkDetectedVehicle: Equatable, Sendable {
    /// 初期化時に判定したアダプターのチップ種別とATMA判定結果です。
    let adapterProbeEvidence: AcquisitionAdapterProbeEvidence

    /// 車両から読み取ったVINです。読取前・読取不能・読取失敗の場合は `nil` です。
    let vin: String?

    /// 車両から読み取った非VINのOBD由来識別子です。VINがある場合や未取得の場合は `nil` です。
    let obdIdentifier: String?

    /// アダプター判定結果と読み取った識別子を固定して生成します。
    ///
    /// 責務: 1回の検知で得た観測値を不変の値へまとめます。
    /// - Parameters:
    ///   - adapterProbeEvidence: 初期化時のアダプター判定結果。
    ///   - vin: 読み取ったVIN。読めなかった場合は `nil`。
    ///   - obdIdentifier: 読み取った非VINのOBD由来識別子。既定は `nil`。
    init(
        adapterProbeEvidence: AcquisitionAdapterProbeEvidence,
        vin: String?,
        obdIdentifier: String? = nil
    ) {
        self.adapterProbeEvidence = adapterProbeEvidence
        self.vin = vin
        self.obdIdentifier = obdIdentifier
    }
}
