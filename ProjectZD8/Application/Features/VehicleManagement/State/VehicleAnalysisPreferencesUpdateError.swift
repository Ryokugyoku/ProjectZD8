import Foundation

/// 解析専用設定の専用パッチ更新で発生し得るエラーです。
nonisolated enum VehicleAnalysisPreferencesUpdateError: Error, Equatable, Sendable {
    /// サインイン済みアカウントが存在しません。
    case missingAccount
    /// 対象車両がローカル永続化先に存在しないか削除済みです。
    case vehicleNotFound
}
