import ZD8Domain
/// デモ終端と実終端を対応するPID取得境界へ振り分けます。
struct DemoAwareOBDPIDTelemetryAdapter: OBDPIDTelemetryPort, OBDDiagnosticTroubleCodePort {
    /// 実OBD通信を行うPID取得境界です。
    private let live: any OBDPIDTelemetryPort
    /// 物理通信なしで応答を返すPID取得境界です。
    private let demo: any OBDPIDTelemetryPort

    /// 実通信境界とデモ境界を保持して生成します。
    ///
    /// 責務: 2種類のPID取得境界を終端識別子による振分けへ固定します。
    /// - Parameters:
    ///   - live: 実終端を処理するPID取得境界。
    ///   - demo: デモ終端を処理するPID取得境界。
    init(live: any OBDPIDTelemetryPort, demo: any OBDPIDTelemetryPort) {
        self.live = live
        self.demo = demo
    }

    /// 終端識別子に対応する要求単位のTransport観測境界を実行します。
    ///
    /// 責務: 1件のPID要求群をデモまたは実車のtyped観測処理へ振り分けます。
    /// - Parameters:
    ///   - requests: 読み取るService/PID要求。
    ///   - endpoint: OBDアダプターの接続終端。
    /// - Returns: 選択した境界が直接確認した要求単位の結果。
    /// - Throws: 選択した取得境界の要求送信前エラー。
    func readObservations(
        _ requests: [OBDPIDRequest],
        using endpoint: OBDConnectionEndpoint
    ) async throws -> [OBDPIDRequestTransportObservation] {
        if DemoOBDAdapter.matches(endpoint) {
            return try await demo.readObservations(requests, using: endpoint)
        }
        return try await live.readObservations(requests, using: endpoint)
    }

    /// 終端識別子に対応するPID取得境界を実行します。
    ///
    /// 責務: 1件のPID読取要求群をデモまたは実車の取得処理へ振り分けます。
    /// - Parameters:
    ///   - requests: 読み取るService/PID要求。
    ///   - endpoint: OBDアダプターの接続終端。
    /// - Returns: 選択した境界が返した未加工応答バイト。
    func read(
        _ requests: [OBDPIDRequest],
        using endpoint: OBDConnectionEndpoint
    ) async throws -> [OBDPIDRequest: [UInt8]] {
        if DemoOBDAdapter.matches(endpoint) {
            return try await demo.read(requests, using: endpoint)
        }
        return try await live.read(requests, using: endpoint)
    }

    /// 終端識別子に対応する車種専用PID取得境界を実行します。
    ///
    /// 責務: 1件の専用PID読取要求群をデモまたは実OBD取得へ振り分けます。
    /// - Parameters:
    ///   - definitions: 型式適用済みの専用PID定義。
    ///   - endpoint: OBDアダプターの接続終端。
    /// - Returns: 選択した境界が返した未加工応答バイト。
    /// - Throws: 選択した境界の要求送信前エラー。
    func readVehicleSpecific(
        _ definitions: [OBDPIDDefinition],
        using endpoint: OBDConnectionEndpoint
    ) async throws -> [OBDPIDRequest: [UInt8]] {
        if DemoOBDAdapter.matches(endpoint) {
            return try await demo.readVehicleSpecific(definitions, using: endpoint)
        }
        return try await live.readVehicleSpecific(definitions, using: endpoint)
    }

    /// 終端識別子に対応する車種専用PIDの構造化観測境界を実行します。
    ///
    /// 責務: 1件の専用PID観測要求をデモまたは実OBD観測取得へ振り分けます。
    /// - Parameters:
    ///   - definitions: 型式適用済みの専用PID定義。
    ///   - endpoint: OBDアダプターの接続終端。
    /// - Returns: 選択した境界が直接確認した要求単位の観測列。
    /// - Throws: 選択した境界の要求送信前エラー。
    func readVehicleSpecificObservations(
        _ definitions: [OBDPIDDefinition],
        using endpoint: OBDConnectionEndpoint
    ) async throws -> [OBDPIDSpecificTransportObservation] {
        if DemoOBDAdapter.matches(endpoint) {
            return try await demo.readVehicleSpecificObservations(definitions, using: endpoint)
        }
        return try await live.readVehicleSpecificObservations(definitions, using: endpoint)
    }

    /// 終端識別子に対応する故障コード・フリーズフレーム取得境界を実行します。
    ///
    /// 責務: 1 件の故障コード読取要求をデモまたは実 OBD 境界へ振り分けます。
    /// - Parameter endpoint: OBD アダプターの接続終端。
    /// - Returns: 選択した境界が取得した数値化前の故障コード生スナップショット。
    /// - Throws: 選択した境界が診断読取未対応の場合の `OBDPIDTelemetryError.unavailable` または通信エラー。
    func readDiagnosticRawSnapshot(
        using endpoint: OBDConnectionEndpoint
    ) async throws -> DiagnosticTroubleCodeRawSnapshot {
        let target: any OBDPIDTelemetryPort = DemoOBDAdapter.matches(endpoint) ? demo : live
        guard let diagnosticPort = target as? any OBDDiagnosticTroubleCodePort else {
            throw OBDPIDTelemetryError.unavailable
        }
        return try await diagnosticPort.readDiagnosticRawSnapshot(using: endpoint)
    }

    /// デモと実通信の両PID取得セッションを終了します。
    ///
    /// 責務: 保持する2件のPID取得境界へ終了要求を伝播します。
    func endSession() async {
        await demo.endSession()
        await live.endSession()
    }
}
