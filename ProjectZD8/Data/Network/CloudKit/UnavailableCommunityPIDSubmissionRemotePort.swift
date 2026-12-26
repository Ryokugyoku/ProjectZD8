import Foundation
import ZD8Domain

/// Public DB コミュニティPID投稿・信頼性報告ポートが利用不能であることを読取・送信時まで保持します。
nonisolated struct UnavailableCommunityPIDSubmissionRemotePort: CommunityPIDSubmissionRemotePort {
    /// コミュニティPID公開DBポートを利用できないことを表す内部エラーです。
    private struct UnavailableError: Error {}

    /// 利用不能なコミュニティPID公開DBポートを生成します。
    ///
    /// 責務: 公開DBを利用できない環境向けの明示失敗境界を構築します。
    init() {}

    /// 常に利用不能エラーを送出します。
    ///
    /// 責務: コミュニティPID投稿送信の利用不能を明示的な失敗として通知します。
    /// - Parameter submission: 使用しない投稿候補。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `UnavailableError`。
    func submitDefinition(_ submission: CommunityPIDSubmission) async throws -> CommunityPIDSubmission {
        throw UnavailableError()
    }

    /// 常に利用不能エラーを送出します。
    ///
    /// 責務: コミュニティPID投稿単一取得の利用不能を明示的な失敗として通知します。
    /// - Parameter recordName: 使用しないレコード名。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `UnavailableError`。
    func fetchSubmission(recordName: String) async throws -> CommunityPIDSubmission? {
        throw UnavailableError()
    }

    /// 常に利用不能エラーを送出します。
    ///
    /// 責務: 車種型式別コミュニティPID投稿一覧取得の利用不能を明示的な失敗として通知します。
    /// - Parameter vehicleModelCode: 使用しない車両型式コード。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `UnavailableError`。
    func fetchSubmissions(vehicleModelCode: String) async throws -> [CommunityPIDSubmission] {
        throw UnavailableError()
    }

    /// 常に利用不能エラーを送出します。
    ///
    /// 責務: PID信頼性報告送信の利用不能を明示的な失敗として通知します。
    /// - Parameter report: 使用しない信頼性報告。
    /// - Throws: 常に `UnavailableError`。
    func submitReliabilityReport(_ report: CommunityPIDReliabilityReport) async throws {
        throw UnavailableError()
    }

    /// 常に利用不能エラーを送出します。
    ///
    /// 責務: PID信頼性報告単一取得の利用不能を明示的な失敗として通知します。
    /// - Parameter recordName: 使用しないレコード名。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `UnavailableError`。
    func fetchReliabilityReport(recordName: String) async throws -> CommunityPIDReliabilityReport? {
        throw UnavailableError()
    }

    /// 常に利用不能エラーを送出します。
    ///
    /// 責務: PID信頼性報告一覧取得の利用不能を明示的な失敗として通知します。
    /// - Parameters:
    ///   - definitionKey: 使用しないPID定義キー。
    ///   - reportedFormulaDigest: 使用しない数式ダイジェスト。
    ///   - earliestDate: 使用しない取得下限日時。
    ///   - latestDate: 使用しない取得上限日時。
    ///   - limit: 使用しない最大取得件数。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `UnavailableError`。
    func fetchReliabilityReports(
        definitionKey: String,
        reportedFormulaDigest: String,
        since earliestDate: Date,
        until latestDate: Date,
        limit: Int
    ) async throws -> [CommunityPIDReliabilityReport] {
        throw UnavailableError()
    }
}
