import ZD8Domain

/// OBD アダプターから数値化前の故障コード（DTC）および Service 02 フリーズフレーム生データを読み取る境界です。
protocol OBDDiagnosticTroubleCodePort: Sendable {
    /// 指定した接続終端から Service 03 / 07 / 0A の故障コードと必要時の Service 02 生データを読み取ります。
    ///
    /// 責務: アダプター通信により取得した数値化前の故障コード生スナップショットを返します。
    /// - Parameter endpoint: OBD アダプターの物理またはデモ接続終端。
    /// - Returns: 各サービスの読取結果と生フリーズフレームを含むスナップショット。
    /// - Throws: 接続終端非対応、通信確立失敗、またはキャンセル時のエラー。
    func readDiagnosticRawSnapshot(using endpoint: OBDConnectionEndpoint) async throws -> DiagnosticTroubleCodeRawSnapshot
}
