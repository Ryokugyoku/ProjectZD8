/// 故障コード（DTC）単発読取の調停および実行時に送出されるエラーです。
nonisolated enum DiagnosticTroubleCodeReadError: Error, Equatable, Sendable {
    /// ライブテレメトリ取得が途切れの回復中または一時停止中のため、割り込み読取を実行できません。
    case acquisitionPaused
    /// 接続終端または読取ポートが利用できないため、故障コードを読み取れません。
    case unavailable
    /// 読取要求がキャンセルされました。
    case cancelled
}
