import Foundation
import ZD8Domain

/// `OBDLinkEXPIDTelemetryAdapter` へ OBD-II 故障コード（Service 03 / 07 / 0A）およびフリーズフレーム（Service 02）読取機能を追加します。
extension OBDLinkEXPIDTelemetryAdapter: OBDDiagnosticTroubleCodePort {
    /// Service 03 / 07 / 0A の故障コードと必要時の Service 02 生データを読み取ります。
    ///
    /// 責務: 共有トランスポート上で安全なセッション調停・ヘッダー復帰を行い、値型実行器の結果をアクター状態へ反映します。
    /// - Parameter endpoint: ELM/STN バイトストリーム終端。
    /// - Returns: 各サービスの読取結果と生フリーズフレームを含むスナップショット。
    /// - Throws: 非対応終端、チャネル確立失敗、通信異常、またはキャンセル時のエラー。
    func readDiagnosticRawSnapshot(
        using endpoint: OBDConnectionEndpoint
    ) async throws -> DiagnosticTroubleCodeRawSnapshot {
        guard endpoint.transport.supportsELMByteStream else {
            throw OBDPIDTelemetryError.unavailable
        }
        let activeChannel = try await channel(for: endpoint)
        guard let transport = activeTransport else {
            throw OBDPIDTelemetryError.connectionLost
        }
        let executor = OBDLinkEXDiagnosticSessionExecutor()
        let execution = await executor.execute(
            channel: activeChannel,
            transport: transport,
            initialHeaderState: headerState
        )
        await applyDiagnosticExecutionResult(execution, expectedEndpoint: endpoint)
        return try execution.outcome.get()
    }

    /// `promptResync` 成功後や通常チャネル再利用時に `ATH1` 残留の可能性がある場合、`ATH0` を防御的に適用します。
    ///
    /// 責務: DTC 診断等で `ATH1` を試みた後に `ATH0` 復帰未確認のままチャネル放棄・再同期へ至った場合でも、
    /// 通常取得再開前に応答ヘッダーを確実に無効化します。
    /// - Parameter channel: 再同期済みまたは再利用予定のコマンドチャネル。
    /// - Throws: `ATH0` 適用に失敗した場合は通信・拒否エラーを送出します。
    func ensureHeadersDisabledAfterResyncIfNeeded(using channel: SerializedELMCommandChannel) async throws {
        guard headerState.requiresHeadersOffOnResync else { return }
        headerState = try await configurator.applyHeadersEnabled(
            false,
            currentState: headerState,
            using: channel
        )
    }

    /// 値型セッション実行器が返したヘッダー状態とチャネル処遇をアクターへ安全に反映します。
    ///
    /// 責務: 実行中に終端が切り替わった場合の上書きを防ぎつつ、チャネル維持・放棄・切断を適用します。
    /// - Parameters:
    ///   - execution: 診断セッション実行結果。
    ///   - expectedEndpoint: 診断を開始した接続終端。
    private func applyDiagnosticExecutionResult(
        _ execution: OBDLinkEXDiagnosticSessionExecutor.ExecutionResult,
        expectedEndpoint: OBDConnectionEndpoint
    ) async {
        guard activeEndpoint == expectedEndpoint else { return }
        headerState = execution.headerState
        switch execution.sessionDisposition {
        case .keepActive(let channel):
            activeChannel = channel
        case .abandonChannel:
            abandonChannelKeepingTransport()
        case .closeSession:
            await closeActiveSession()
        }
    }
}
