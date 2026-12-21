import Foundation

/// 走行環境のサンプリング・気象取得・永続化で発生するドメインエラーです。
nonisolated public enum DrivingEnvironmentError: Error, Equatable, Sendable {
    /// 対象セッションが存在しない、または操作対象アカウントと一致しない。
    case invalidSession
    /// 有効な位置サンプルが不足しており環境サンプリングを行えない。
    case insufficientLocationSamples
    /// 気象データの自動取得設定が無効化されている。
    case automaticFetchDisabled
    /// 気象プロバイダが利用できない（オフライン・利用制限等）。
    case weatherProviderUnavailable
    /// 気象データの取得に失敗した。
    case weatherFetchFailed
    /// リモートストア（CloudKit）の操作に失敗した。
    case remoteStoreFailed
    /// ローカル永続化先が利用できない。
    case persistenceUnavailable
    /// 保存データの整合性またはアカウント境界制約に違反した。
    case integrityConflict
}
