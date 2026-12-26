import Foundation

/// コミュニティPID候補を公式マスタ（`.verified`）へ昇格する際の適格性違反理由です。
nonisolated public enum PIDPromotionEligibilityError: Error, Equatable, Sendable {
    /// `.verified` 状態での公開マスタ基本検証に失敗しました。
    case invalidPublicMasterDefinition(PIDDefinitionValidationError)
    /// Service に対して許容されないPID範囲（`0x21` での `> 0xFF` 等）が指定されています。
    case invalidServicePIDRange(service: UInt8, pid: UInt16)
    /// 公式昇格に必須の `canonicalMetricKey` が未設定または空です。
    case missingCanonicalMetricKey
    /// `canonicalMetricKey` が `CanonicalMetricCatalog` に未登録の未知キーです。
    case unknownCanonicalMetricKey(String)
    /// 定義の単位が `CanonicalMetricCatalog` の期待単位契約と一致しません。
    case canonicalUnitContractMismatch(metricKey: String, expectedUnit: String, actualUnit: String)
    /// 信頼性スコアのグレードが `.high` に達していません。
    case insufficientReliabilityGrade(PIDReliabilityGrade)
    /// 管理者による最終審査承認が完了していません。
    case adminApprovalRequired
    /// 有効な投稿ライセンス同意証跡（`v1` および同意日時）が欠落しています。
    case missingLicenseAttestation
    /// 投稿テキスト（`displayName` / `notes`）に制御文字または長さ超過が含まれています。
    case invalidSubmissionText(field: String)
    /// 禁止された外部データベース参照や転載パターンが含まれています。
    case prohibitedExternalReference(field: String, pattern: String)
}

/// コミュニティPID投稿の公式マスタ（`.verified` / `.communityApproved`）への昇格適格性を判定するポリシーです。
nonisolated public struct PIDPromotionEligibilityPolicy: Sendable {
    /// 外部データベース転載を禁止する単語境界・ドメイン検出パターン一覧です。
    private static let prohibitedPatterns: [String] = [
        #"github\.com/obdb"#,
        #"raw\.githubusercontent\.com/obdb"#,
        #"obdb\.org"#,
        #"\bobdb\b"#
    ]

    /// 昇格適格性判定ポリシーを生成します。
    ///
    /// 責務: ステートレスな公式マスタ昇格バリデータを初期化します。
    public init() {}

    /// コミュニティ投稿が `.verified` 公式マスタへの全昇格要件を満たすか検証し、昇格済み定義を返します。
    ///
    /// 責務: `.verified` 公開マスタ再検証・`CanonicalMetricCatalog` 単位契約必須検証・信頼性 `.high`・管理者承認・ライセンス証跡/禁止パターン検査を強制します。
    /// - Parameters:
    ///   - submission: 審査対象のコミュニティPID投稿。
    ///   - reliabilityScore: 対象数式に対する最新の信頼性評価結果。
    ///   - isAdminApproved: 管理者による最終審査承認フラグ。
    /// - Returns: `.verified`・`.communityApproved`・`.cloudkitPublic` へ設定された昇格済み `OBDPIDDefinition`。
    /// - Throws: いずれかの必須条件を満たさない場合は `PIDPromotionEligibilityError`。
    public func evaluatePromotion(
        submission: CommunityPIDSubmission,
        reliabilityScore: PIDReliabilityScore,
        isAdminApproved: Bool
    ) throws -> OBDPIDDefinition {
        let promotedCandidate = makePromotedCandidate(from: submission)

        try validatePublicMasterCandidate(promotedCandidate)
        try validateCanonicalMetricContract(for: promotedCandidate)
        try validateScoreAndApproval(reliabilityScore: reliabilityScore, isAdminApproved: isAdminApproved)
        try validateLicenseAndProhibitedReferences(in: submission)

        return promotedCandidate
    }

    /// 昇格審査対象の `OBDPIDDefinition` を `.verified` / `.cloudkitPublic` / `.communityApproved` として構築します。
    ///
    /// 責務: 昇格後の公式マスタ状態でバリデーションを再実行できるよう候補定義を組み立てます。
    private func makePromotedCandidate(from submission: CommunityPIDSubmission) -> OBDPIDDefinition {
        let base = submission.definition
        let resolvedOrigin: OBDPIDOriginKind = base.originKind == .officialAdmin
            ? .officialAdmin
            : .communityApproved
        let resolvedRevision = submission.promotedRevision ?? base.revision

        return OBDPIDDefinition(
            service: base.service,
            pid: base.pid,
            header: base.header,
            responseHeader: base.responseHeader,
            vehicleModelCode: base.vehicleModelCode,
            canonicalMetricKey: base.canonicalMetricKey,
            category: base.category,
            transmissionType: base.transmissionType,
            modelYearFrom: base.modelYearFrom,
            modelYearTo: base.modelYearTo,
            vinPrefix: base.vinPrefix,
            nameKey: base.nameKey,
            requiredByteCount: base.requiredByteCount,
            formula: base.formula,
            unit: base.unit,
            minimumValue: base.minimumValue,
            maximumValue: base.maximumValue,
            priority: base.priority,
            pollingTier: base.pollingTier,
            verificationStatus: .verified,
            isDeprecated: base.isDeprecated,
            masterSource: .cloudkitPublic,
            sourceURI: base.sourceURI,
            revision: resolvedRevision,
            summaryKey: base.summaryKey,
            highValueKey: base.highValueKey,
            lowValueKey: base.lowValueKey,
            correlationKey: base.correlationKey,
            originKind: resolvedOrigin
        )
    }

    /// `.verified` 状態での公開マスタ基本検証および Service 別 PID 範囲を検証します。
    ///
    /// 責務: `0x01` 排除・`0x21` 1バイト制限（C-4）・CANヘッダー・数式安全性を強制します。
    private func validatePublicMasterCandidate(_ candidate: OBDPIDDefinition) throws {
        if (candidate.service == 0x01 || candidate.service == 0x21) && candidate.pid > 0xFF {
            throw PIDPromotionEligibilityError.invalidServicePIDRange(
                service: candidate.service,
                pid: candidate.pid
            )
        }
        do {
            try PIDDefinitionValidationPolicy().validatePublicMaster(candidate)
        } catch let error as PIDDefinitionValidationError {
            throw PIDPromotionEligibilityError.invalidPublicMasterDefinition(error)
        }
    }

    /// `CanonicalMetricCatalog` 登録および単位一致を例外なく必須検証します（MF-10）。
    ///
    /// 責務: `canonicalMetricKey` 未設定・未知キー・単位不一致をすべて型付きエラーで拒否します。
    private func validateCanonicalMetricContract(for definition: OBDPIDDefinition) throws {
        guard let rawKey = definition.canonicalMetricKey?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawKey.isEmpty else {
            throw PIDPromotionEligibilityError.missingCanonicalMetricKey
        }
        guard let descriptor = CanonicalMetricCatalog.descriptor(for: rawKey) else {
            throw PIDPromotionEligibilityError.unknownCanonicalMetricKey(rawKey)
        }
        guard descriptor.acceptsUnit(definition.unit) else {
            throw PIDPromotionEligibilityError.canonicalUnitContractMismatch(
                metricKey: descriptor.key.rawValue,
                expectedUnit: descriptor.expectedUnit,
                actualUnit: definition.unit
            )
        }
    }

    /// 信頼性グレード `.high` および管理者最終承認フラグを検証します。
    ///
    /// 責務: 閉形式評価で `.high` 未達または未承認の候補を昇格対象から除外します。
    private func validateScoreAndApproval(
        reliabilityScore: PIDReliabilityScore,
        isAdminApproved: Bool
    ) throws {
        guard reliabilityScore.grade == .high else {
            throw PIDPromotionEligibilityError.insufficientReliabilityGrade(reliabilityScore.grade)
        }
        guard isAdminApproved else {
            throw PIDPromotionEligibilityError.adminApprovalRequired
        }
    }

    /// ライセンス同意証跡・テキスト健全性・禁止外部DB参照パターンを検証します（MF-10 / NS-5）。
    ///
    /// 責務: 同意バージョン `v1` ＆同意日時必須確認と制御文字・外部DB転載パターンの遮断を行います。
    private func validateLicenseAndProhibitedReferences(in submission: CommunityPIDSubmission) throws {
        guard submission.hasValidLicenseAttestation else {
            throw PIDPromotionEligibilityError.missingLicenseAttestation
        }
        try validateTextField(
            submission.displayName,
            fieldName: "displayName",
            minLength: 1,
            maxLength: CustomOBDPIDDefinition.maxDisplayNameLength
        )
        try validateTextField(
            submission.notes,
            fieldName: "notes",
            minLength: 0,
            maxLength: CustomOBDPIDDefinition.maxNotesLength
        )

        let inspectTargets: [(field: String, text: String)] = [
            ("sourceURI", submission.definition.sourceURI),
            ("displayName", submission.displayName),
            ("notes", submission.notes),
            ("nameKey", submission.definition.nameKey)
        ]
        for target in inspectTargets {
            if let matchedPattern = firstMatchedProhibitedPattern(in: target.text) {
                throw PIDPromotionEligibilityError.prohibitedExternalReference(
                    field: target.field,
                    pattern: matchedPattern
                )
            }
        }
    }

    /// 投稿テキストフィールドの長さ範囲および制御文字不在を検証します。
    ///
    /// 責務: 空表示名・文字数超過・制御文字混入を型付きエラーで弾きます。
    private func validateTextField(
        _ value: String,
        fieldName: String,
        minLength: Int,
        maxLength: Int
    ) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasControlCharacters = value.unicodeScalars.contains {
            CharacterSet.controlCharacters.contains($0)
        }
        guard !hasControlCharacters,
              trimmed.count >= minLength,
              value.count <= maxLength else {
            throw PIDPromotionEligibilityError.invalidSubmissionText(field: fieldName)
        }
    }

    /// 対象文字列に禁止外部DB参照パターンが含まれる場合、最初に一致したパターンを返します。
    ///
    /// 責務: 単語境界・ドメイン正規表現（NS-5）により誤検知を抑えつつ転載疑いを検出します。
    private func firstMatchedProhibitedPattern(in text: String) -> String? {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        for pattern in Self.prohibitedPatterns {
            guard let regex = try? NSRegularExpression(
                pattern: pattern,
                options: [.caseInsensitive]
            ) else {
                continue
            }
            if regex.firstMatch(in: text, options: [], range: range) != nil {
                return pattern
            }
        }
        return nil
    }
}
