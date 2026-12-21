import ZD8Domain
/// DomainのPID通信境界結果 `AcquisitionPIDTransportOutcome` への互換エイリアスです。
typealias OBDPIDRequestTransportOutcome = AcquisitionPIDTransportOutcome

/// 1件のPID要求とTransport観測結果を対応付けます。
nonisolated struct OBDPIDRequestTransportObservation: Equatable, Sendable {
    /// 観測対象のService/PID要求です。
    let request: OBDPIDRequest
    /// Transport境界で直接確認した結果です。
    let outcome: OBDPIDRequestTransportOutcome

    /// PID要求と確認済みTransport結果を固定します。
    ///
    /// 責務: 1件の要求を推測を含まないTransport観測結果へ対応付けます。
    /// - Parameters:
    ///   - request: 観測対象のService/PID要求。
    ///   - outcome: Transport境界で直接確認した結果。
    init(request: OBDPIDRequest, outcome: OBDPIDRequestTransportOutcome) {
        self.request = request
        self.outcome = outcome
    }
}
