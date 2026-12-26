import Foundation

/// コミュニティ利用者が実車で検証して報告するPID挙動の観測結果種別です。
nonisolated public enum PIDReliabilityReportOutcome: String, Equatable, Hashable, Codable, Sendable, CaseIterable {
    /// 期待範囲内の有効な数値または正常なデコード結果を得られました。
    case successValid
    /// 応答は得られたが、妥当な範囲外の値となりました。
    case successOutOfRange
    /// ECUから否定応答（NRC）が返却されました。
    case negativeResponse
    /// 応答タイムアウトが発生しました。
    case timeout
    /// 応答バイト長不足または数式評価エラーが発生しました。
    case decodeError

    /// 信頼性スコア算出式で使用する結果符号重みです。
    public var scoreSign: Double {
        switch self {
        case .successValid: 1.0
        case .timeout: -0.4
        case .successOutOfRange: -0.8
        case .decodeError: -0.8
        case .negativeResponse: -1.0
        }
    }
}

/// 閉形式信頼性スコアから決定される確信度グレードです。
nonisolated public enum PIDReliabilityGrade: String, Equatable, Hashable, Codable, Sendable, CaseIterable {
    /// 独立報告者数が不足しており判定できません。
    case insufficient
    /// 失敗率が高い、またはスコアが基準未満で要検証です。
    case low
    /// 有望な候補ですが、昇格基準には未到達です。
    case medium
    /// 昇格候補要件を満たした高信頼状態です。
    case high
}

/// CloudKit Public DB から取得した1件の信頼性報告シグナルです。
nonisolated public struct PIDReliabilitySignal: Equatable, Codable, Sendable {
    /// ドメイン分離済み匿名報告者識別子です。
    public let reporterFingerprint: String
    /// 実車観測の成否・結果種別です。
    public let outcome: PIDReliabilityReportOutcome
    /// 自己申告による外部基準計器（参照メーター等）での裏取り有無です。
    public let hasReferenceMeterVerification: Bool
    /// 報告元で観測されたサンプル数です。
    public let observedSampleCount: Int
    /// 報告対象となった変換数式の正規化ダイジェストです。
    public let reportedFormulaDigest: String
    /// 報告日時です。
    public let reportedAt: Date

    /// 信頼性報告シグナルを生成します。
    ///
    /// 責務: 信頼性スコア算出に用いる1件の匿名報告データを不変値として保持します。
    /// - Parameters:
    ///   - reporterFingerprint: ドメイン分離済み匿名報告者識別子。
    ///   - outcome: 実車観測の結果種別。
    ///   - hasReferenceMeterVerification: 自己申告による参照器裏取り有無。
    ///   - observedSampleCount: 観測サンプル数。
    ///   - reportedFormulaDigest: 対象数式の正規化ダイジェスト。
    ///   - reportedAt: 報告日時。
    public init(
        reporterFingerprint: String,
        outcome: PIDReliabilityReportOutcome,
        hasReferenceMeterVerification: Bool = false,
        observedSampleCount: Int,
        reportedFormulaDigest: String,
        reportedAt: Date = Date()
    ) {
        self.reporterFingerprint = reporterFingerprint
        self.outcome = outcome
        self.hasReferenceMeterVerification = hasReferenceMeterVerification
        self.observedSampleCount = observedSampleCount
        self.reportedFormulaDigest = reportedFormulaDigest
        self.reportedAt = reportedAt
    }
}

/// 閉形式スコア算出ポリシーにより集約された信頼性評価結果です。
nonisolated public struct PIDReliabilityScore: Equatable, Codable, Sendable {
    /// 評価対象とした数式の正規化ダイジェストです。
    public let targetFormulaDigest: String
    /// `0.0...1.0` に正規化された閉形式信頼性スコアです。
    public let normalizedScore: Double
    /// 有効報告に対する非成功報告（`.successValid` 以外）の割合（`0.0...1.0`）です。
    public let failureRate: Double
    /// 重複排除・有効範囲フィルタ後の独立報告者数です。
    public let uniqueReporterCount: Int
    /// `.successValid` かつ参照器裏取りありと報告された有効報告件数です。
    public let referenceMeterVerifiedCount: Int
    /// 採用された有効報告における観測サンプル数の合計です。
    public let totalObservedSampleCount: Int
    /// MECE ルールに基づき決定された確信度グレードです。
    public let grade: PIDReliabilityGrade
    /// 評価基準時刻です。
    public let evaluatedAt: Date

    /// 信頼性スコア評価結果を生成します。
    ///
    /// 責務: 正規化スコア・失敗率・独立報告者数・確信度グレードを一貫した値として固定します。
    /// - Parameters:
    ///   - targetFormulaDigest: 評価対象数式の正規化ダイジェスト。
    ///   - normalizedScore: 正規化スコア（`0.0...1.0`）。
    ///   - failureRate: 失敗率（`0.0...1.0`）。
    ///   - uniqueReporterCount: 独立報告者数。
    ///   - referenceMeterVerifiedCount: `.successValid` 限定の参照器確認件数。
    ///   - totalObservedSampleCount: 採用報告の合計サンプル数。
    ///   - grade: 判定された確信度グレード。
    ///   - evaluatedAt: 評価基準日時。
    public init(
        targetFormulaDigest: String,
        normalizedScore: Double,
        failureRate: Double,
        uniqueReporterCount: Int,
        referenceMeterVerifiedCount: Int,
        totalObservedSampleCount: Int,
        grade: PIDReliabilityGrade,
        evaluatedAt: Date = Date()
    ) {
        self.targetFormulaDigest = targetFormulaDigest
        self.normalizedScore = normalizedScore
        self.failureRate = failureRate
        self.uniqueReporterCount = uniqueReporterCount
        self.referenceMeterVerifiedCount = referenceMeterVerifiedCount
        self.totalObservedSampleCount = totalObservedSampleCount
        self.grade = grade
        self.evaluatedAt = evaluatedAt
    }

    /// 公式マスタ昇格の信頼性要件（`.high`）を満たしているかどうかです。
    public var meetsPromotionGrade: Bool {
        grade == .high
    }
}
