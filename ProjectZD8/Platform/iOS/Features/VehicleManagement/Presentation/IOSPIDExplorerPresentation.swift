#if os(iOS)
import CoreGraphics
import Foundation
import ZD8Domain

/// iOS 版独自 PID 探索・数式ラボ（Screen #28 案A）およびコミュニティ共有（#29）の SwiftUI 非依存プレゼンテーション定義です。
enum IOSPIDExplorerPresentation {
    /// Apple HIG カラーにマッピングするための意味的トーン種別です。
    enum SemanticTone: String, Equatable, Hashable, Sendable {
        /// 主要アクション・公式・推奨を示すシアン強調です。
        case accentCyan
        /// 実験的隔離・範囲外・要確認を示すオレンジ警告です。
        case warningOrange
        /// コミュニティ承認済み・正常完了を示すグリーンです。
        case healthyGreen
        /// 保存失敗・通信エラー・送信エラーを示すレッドです。
        case criticalRed
        /// 端末独自や中立状態を示す標準ニュートラルです。
        case neutral
    }

    /// Screen #28 案A（`.insetGrouped` のゆったり余白・片手操作性重視）のレイアウト定数です。
    enum Layout {
        /// `.insetGrouped` リストスタイルを標準採用します。
        static let usesInsetGroupedStyle = true
        /// セクション間のゆったりした縦余白（20pt）です。
        static let sectionSpacing: CGFloat = 20
        /// カード内側の標準余白（16pt）です。
        static let cardPadding: CGFloat = 16
        /// カード内要素の標準間隔（12pt）です。
        static let elementSpacing: CGFloat = 12
        /// バッジ・チップ間の小間隔（8pt）です。
        static let compactSpacing: CGFloat = 8
        /// データ元・状態バッジの角丸半径（8pt）です。
        static let badgeCornerRadius: CGFloat = 8
        /// 折りたたみ数式ラボ等のカード角丸半径（16pt）です。
        static let cardCornerRadius: CGFloat = 16
        /// 片手操作時の最小タップ領域高さ（44pt）です。
        static let minimumTapTargetHeight: CGFloat = 44
    }

    /// データ元 3 種（管理者公式・コミュニティ承認済み・端末独自）の表示バッジ仕様です。
    struct OriginBadge: Equatable, Identifiable, Sendable {
        /// データ元バッジ区分です。
        let id: PIDExplorerState.OriginBadgeKind
        /// 正式名称のローカライズキーです。
        let titleKey: String
        /// ピル・リスト行向けの短縮表示キーです。
        let shortLabelKey: String
        /// 識別用 SF Symbol 名です。
        let symbolName: String
        /// 意味的配色トーンです。
        let tone: SemanticTone
        /// 該当データ元の表示件数です。
        let count: Int
    }

    /// 画面上部へ常時配置する `experimental` オレンジ警告バナー仕様です。
    struct ExperimentalWarningBanner: Equatable, Sendable {
        /// `experimental` バッジ表記用キーです。
        let badgeKey: String
        /// 警告バナーの見出しキーです。
        let titleKey: String
        /// 通常統計・AI 要約・全体解析ハブから除外される旨の本文キーです。
        let messageKey: String
        /// 警告配色トーン（オレンジ）です。
        let tone: SemanticTone
        /// 警告アイコンの SF Symbol 名です。
        let symbolName: String
    }

    /// 画面およびシート内のインラインバナー表示種別です。
    enum InlineBanner: Equatable, Sendable {
        /// 操作・通信・バリデーションの失敗バナーです。
        case error(String)
        /// タイムアウト停止や範囲外数値などの警告バナーです。
        case warning(String)
        /// 保存・キュー登録・初期化完了などの通知バナーです。
        case notice(String)

        /// 表示本文のローカライズキーです。
        var messageKey: String {
            switch self {
            case let .error(key), let .warning(key), let .notice(key):
                return key
            }
        }

        /// バナー種別に応じた意味的配色トーンです。
        var tone: SemanticTone {
            switch self {
            case .error: .criticalRed
            case .warning: .warningOrange
            case .notice: .accentCyan
            }
        }

        /// バナー左端に配置する SF Symbol 名です。
        var symbolName: String {
            switch self {
            case .error: "xmark.octagon.fill"
            case .warning: "exclamationmark.triangle.fill"
            case .notice: "checkmark.circle.fill"
            }
        }
    }

    /// iOS 案A の折りたたみ式数式ラボカード表示状態です。
    struct FormulaLabDisclosure: Equatable, Sendable {
        /// 現在カードを展開中かどうかです。
        var isExpanded: Bool
        /// 未保存の編集ドラフトを保持しているかどうかです。
        let hasUnsavedDraft: Bool
        /// 既存の端末独自 PID を編集中かどうかです。
        let isEditingExistingCustomPID: Bool
        /// 折りたたみカード見出しキーです。
        let titleKey: String
        /// 展開／折りたたみ補助ラベルキーです。
        let toggleHintKey: String
        /// 未保存または編集中を示す補助バッジキーです。
        let statusBadgeKey: String?
        /// 折りたたみ時にヘッダーへ要約表示する要求コード（例: `"22 1029"`）です。
        let summaryCode: String?
    }

    /// コミュニティ投稿・信頼性報告シート（#29）の同意チェック・匿名維持注記・送信可否仕様です。
    struct CommunityComplianceContent: Equatable, Sendable {
        /// 投稿確認シートのタイトルキーです。
        let submissionTitleKey: String
        /// 外部 DB（`OBDb` 等）からのコピー転載禁止を含む必須同意チェックのラベルキーです。
        let licenseAttestationLabelKey: String
        /// 同意事項の補足説明キーです。
        let licenseAttestationDetailKey: String
        /// アカウント削除時に公開済み匿名技術データを維持しつつ個人紐付けを消去する注記キーです。
        let anonymityRetentionNoteKey: String
        /// 投稿実行ボタンのラベルキーです。
        let submitButtonKey: String
        /// キャンセルボタンのラベルキーです。
        let cancelButtonKey: String
        /// 投稿ボタンを有効化できるかどうかです。
        let canSubmit: Bool
        /// 信頼性報告シートのタイトルキーです。
        let reliabilityTitleKey: String
        /// 信頼性報告における匿名維持・アカウント削除時扱い注記キーです。
        let reliabilityAnonymityNoteKey: String
        /// 参照メーター裏取りトグルのラベルキーです。
        let reliabilityReferenceMeterLabelKey: String
        /// 信頼性報告送信ボタンのラベルキーです。
        let reliabilitySubmitButtonKey: String
    }

    /// データ元 3 種のサマリーから一覧表示用のバッジ配列を構築します。
    ///
    /// 責務: 管理者公式・コミュニティ承認済み・端末独自の固定順で件数付きバッジ仕様を返します。
    /// - Parameter summary: 現在のカタログ件数サマリー。
    /// - Returns: 3 種の `OriginBadge` 配列。
    static func originBadges(from summary: PIDExplorerState.DataOriginSummary) -> [OriginBadge] {
        [
            originBadge(for: .officialAdmin, count: summary.officialAdminCount),
            originBadge(for: .communityApproved, count: summary.communityApprovedCount),
            originBadge(for: .localCustom, count: summary.localCustomCount)
        ]
    }

    /// データ元区分から 1 件分のバッジ表示仕様を生成します。
    ///
    /// 責務: 3 種のデータ元に対応するローカライズキー・短縮キー・SF Symbol・配色トーンを解決します。
    /// - Parameters:
    ///   - kind: データ元バッジ区分。
    ///   - count: バッジに併記する件数（既定は `0`）。
    /// - Returns: 構成済みの `OriginBadge`。
    static func originBadge(
        for kind: PIDExplorerState.OriginBadgeKind,
        count: Int = 0
    ) -> OriginBadge {
        switch kind {
        case .officialAdmin:
            return OriginBadge(
                id: kind,
                titleKey: kind.localizationKey,
                shortLabelKey: "pid_explorer.origin.short.official_admin",
                symbolName: "checkmark.seal.fill",
                tone: .accentCyan,
                count: count
            )
        case .communityApproved:
            return OriginBadge(
                id: kind,
                titleKey: kind.localizationKey,
                shortLabelKey: "pid_explorer.origin.short.community_approved",
                symbolName: "person.2.badge.gearshape.fill",
                tone: .healthyGreen,
                count: count
            )
        case .localCustom:
            return OriginBadge(
                id: kind,
                titleKey: kind.localizationKey,
                shortLabelKey: "pid_explorer.origin.short.local_custom",
                symbolName: "wrench.and.screwdriver.fill",
                tone: .neutral,
                count: count
            )
        }
    }

    /// 画面上部に常時表示する `experimental` オレンジ警告バナー仕様を返します。
    ///
    /// 責務: `PIDExplorerState` が提供する隔離警告キーとオレンジ警告表現を統合します。
    /// - Parameter state: 現在の探索画面状態。
    /// - Returns: 常時表示用の `ExperimentalWarningBanner`。
    static func experimentalWarningBanner(for state: PIDExplorerState) -> ExperimentalWarningBanner {
        ExperimentalWarningBanner(
            badgeKey: "pid_explorer.badge.experimental",
            titleKey: "pid_explorer.banner.experimental_title",
            messageKey: state.experimentalWarningBannerKey,
            tone: .warningOrange,
            symbolName: "exclamationmark.triangle.fill"
        )
    }

    /// メイン画面内に表示する最優先のインラインバナーを解決します。
    ///
    /// 責務: 無関係画面を乗っ取らず、探索画面内のエラー・停止警告・完了通知を優先順で 1 件へ整形します。
    /// - Parameter state: 現在の探索画面状態。
    /// - Returns: 表示すべきインラインバナー。不要時は `nil`。
    static func mainInlineBanner(for state: PIDExplorerState) -> InlineBanner? {
        resolveInlineBanner(
            errorKey: state.inlineErrorKey,
            stopNoticeKey: state.discoveryStopNoticeKey,
            noticeKey: state.inlineNoticeKey
        )
    }

    /// 数式プレビュー結果から数式ラボ内のインラインエラーまたは範囲外警告バナーを解決します。
    ///
    /// 責務: 範囲外警告をオレンジ警告、評価失敗をエラーとして一貫整形します。
    /// - Parameter preview: 即時プレビューの評価結果。
    /// - Returns: 表示すべきインラインバナー。正常時は `nil`。
    static func formulaPreviewBanner(
        for preview: PIDFormulaEditorPresentation.PreviewResult
    ) -> InlineBanner? {
        guard let key = normalizedKey(preview.errorKey) else { return nil }
        if preview.isOutOfRangeWarning {
            return .warning(key)
        }
        return preview.isSuccess ? nil : .error(key)
    }

    /// コミュニティ投稿確認シート内のインラインエラーバナーを解決します。
    ///
    /// 責務: シートを閉じずに表示する投稿検証エラーキーを正規化して返します。
    /// - Parameter sheet: 投稿確認シート状態。
    /// - Returns: エラーバナー。エラーなし時は `nil`。
    static func submissionInlineBanner(
        for sheet: PIDExplorerState.SubmissionSheetState
    ) -> InlineBanner? {
        resolveInlineBanner(errorKey: sheet.inlineErrorKey)
    }

    /// 信頼性報告シート内のインラインエラーバナーを解決します。
    ///
    /// 責務: 報告入力エラーや日次上限超過キーをシート内エラーバナーへ整形します。
    /// - Parameter sheet: 信頼性報告シート状態。
    /// - Returns: エラーバナー。エラーなし時は `nil`。
    static func reliabilityReportInlineBanner(
        for sheet: PIDExplorerState.ReliabilityReportSheetState
    ) -> InlineBanner? {
        resolveInlineBanner(errorKey: sheet.inlineErrorKey)
    }

    /// 折りたたみ式数式ラボカードの表示状態とヘッダー要約を構築します。
    ///
    /// 責務: 案A の折りたたみ状態・未保存ドラフト保護表示・編集対象コード要約を一貫生成します。
    /// - Parameters:
    ///   - state: 現在の探索画面状態。
    ///   - isExpanded: View 側で保持している現在の展開状態。
    /// - Returns: 折りたたみカード描画用の `FormulaLabDisclosure`。
    static func formulaLabDisclosure(
        for state: PIDExplorerState,
        isExpanded: Bool
    ) -> FormulaLabDisclosure {
        let isEditingExisting = state.formulaDraft.editingCustomID != nil
        let statusBadgeKey: String? =
            if state.hasUnsavedDraft {
                "pid_explorer.formula_lab.unsaved_badge"
            } else if isEditingExisting {
                "pid_explorer.formula_lab.editing_badge"
            } else {
                nil
            }
        return FormulaLabDisclosure(
            isExpanded: isExpanded,
            hasUnsavedDraft: state.hasUnsavedDraft,
            isEditingExistingCustomPID: isEditingExisting,
            titleKey: "pid_explorer.formula_lab.title",
            toggleHintKey: isExpanded
                ? "pid_explorer.formula_lab.collapse"
                : "pid_explorer.formula_lab.expand",
            statusBadgeKey: statusBadgeKey,
            summaryCode: formattedDraftCode(for: state.formulaDraft)
        )
    }

    /// 数式ラボカードを自動展開すべき状態かどうかを判定します。
    ///
    /// 責務: 未保存編集・既存独自 PID 編集中・代表 Hex プリフィル済みの場合は編集作業を妨げないよう展開推奨を返します。
    /// - Parameter state: 現在の探索画面状態。
    /// - Returns: 自動展開を推奨する場合は `true`。
    static func shouldAutoExpandFormulaLab(for state: PIDExplorerState) -> Bool {
        let hasSampleHex = !state.formulaDraft.sampleHexText
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return state.hasUnsavedDraft || state.formulaDraft.editingCustomID != nil || hasSampleHex
    }

    /// コミュニティ投稿確認および信頼性報告シート（#29）の法務同意・匿名維持注記仕様を構築します。
    ///
    /// 責務: 外部 DB 転載禁止チェックとアカウント削除時の匿名技術データ維持注記、および送信可否を返します。
    /// - Parameter sheet: 現在の投稿確認シート状態。
    /// - Returns: 投稿・報告シート用の `CommunityComplianceContent`。
    static func communityComplianceContent(
        for sheet: PIDExplorerState.SubmissionSheetState
    ) -> CommunityComplianceContent {
        let hasDisplayName = !sheet.displayName
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return CommunityComplianceContent(
            submissionTitleKey: "pid_explorer.submission.title",
            licenseAttestationLabelKey: "pid_explorer.submission.license_attestation",
            licenseAttestationDetailKey: "pid_explorer.submission.license_attestation_detail",
            anonymityRetentionNoteKey: "pid_explorer.submission.anonymity_retention_note",
            submitButtonKey: "pid_explorer.submission.submit",
            cancelButtonKey: "pid_explorer.common.cancel",
            canSubmit: !sheet.isSubmitting && sheet.hasAcceptedLicenseAttestation && hasDisplayName,
            reliabilityTitleKey: "pid_explorer.report.title",
            reliabilityAnonymityNoteKey: "pid_explorer.report.anonymity_retention_note",
            reliabilityReferenceMeterLabelKey: "pid_explorer.report.reference_meter_verification",
            reliabilitySubmitButtonKey: "pid_explorer.report.submit"
        )
    }

    /// 信頼性報告シートの送信ボタンを有効化できるかを判定します。
    ///
    /// 責務: 対象定義が存在し、サンプル数が 1 以上かつ送信中でない場合のみ送信を許可します。
    /// - Parameter sheet: 現在の信頼性報告シート状態。
    /// - Returns: 送信可能な場合は `true`。
    static func canSubmitReliabilityReport(
        _ sheet: PIDExplorerState.ReliabilityReportSheetState
    ) -> Bool {
        !sheet.isSubmitting && sheet.targetDefinition != nil && sheet.observedSampleCount > 0
    }

    /// 探索作業モードに対応するセグメント表示キーを返します。
    ///
    /// 責務: ライブ探索と過去セッション Hex 数式ラボの切替ラベルキーを解決します。
    /// - Parameter mode: 探索画面モード。
    /// - Returns: ローカライズキー文字列。
    static func modeTitleKey(for mode: PIDExplorerState.Mode) -> String {
        switch mode {
        case .liveDiscovery: "pid_explorer.mode.live_discovery"
        case .sessionHexLab: "pid_explorer.mode.session_hex_lab"
        }
    }

    /// 信頼性報告の観測結果種別に対応する表示キーを返します。
    ///
    /// 責務: 5 種の観測結果ピッカー項目をローカライズキーへ変換します。
    /// - Parameter outcome: 実車観測結果種別。
    /// - Returns: ローカライズキー文字列。
    static func outcomeTitleKey(for outcome: PIDReliabilityReportOutcome) -> String {
        switch outcome {
        case .successValid: "pid_explorer.report.outcome.success_valid"
        case .successOutOfRange: "pid_explorer.report.outcome.out_of_range"
        case .negativeResponse: "pid_explorer.report.outcome.negative_response"
        case .timeout: "pid_explorer.report.outcome.timeout"
        case .decodeError: "pid_explorer.report.outcome.decode_error"
        }
    }

    /// コミュニティ投稿審査状態に対応する表示キーを返します。
    ///
    /// 責務: 端末独自 PID に付与する投稿進行状態バッジの文言キーを解決します。
    /// - Parameter status: コミュニティ投稿審査状態。
    /// - Returns: ローカライズキー文字列。
    static func submissionStatusKey(for status: CommunitySubmissionStatus) -> String {
        switch status {
        case .notSubmitted: "pid_explorer.submission_status.not_submitted"
        case .pending: "pid_explorer.submission_status.pending"
        case .approved: "pid_explorer.submission_status.approved"
        case .rejected: "pid_explorer.submission_status.rejected"
        }
    }

    /// 信頼性評価グレードに対応する表示キーを返します。
    ///
    /// 責務: 閉形式スコアから算出された確信度グレードの表示キーを返します。
    /// - Parameter grade: 信頼性確信度グレード。
    /// - Returns: ローカライズキー文字列。
    static func reliabilityGradeKey(for grade: PIDReliabilityGrade) -> String {
        switch grade {
        case .insufficient: "pid_explorer.reliability_grade.insufficient"
        case .low: "pid_explorer.reliability_grade.low"
        case .medium: "pid_explorer.reliability_grade.medium"
        case .high: "pid_explorer.reliability_grade.high"
        }
    }

    /// エラー・停止通知・通常通知を優先順位付きでインラインバナーへ変換します。
    ///
    /// 責務: エラー優先で空文字・空白を除外し、1 件の表示バナーを決定します。
    private static func resolveInlineBanner(
        errorKey: String?,
        stopNoticeKey: String? = nil,
        noticeKey: String? = nil
    ) -> InlineBanner? {
        if let error = normalizedKey(errorKey) {
            return .error(error)
        }
        if let stopNotice = normalizedKey(stopNoticeKey) {
            return .warning(stopNotice)
        }
        if let notice = normalizedKey(noticeKey) {
            return .notice(notice)
        }
        return nil
    }

    /// 空白のみの文字列を `nil` へ正規化します。
    ///
    /// 責務: 空キーによる空バナー描画を防止します。
    private static func normalizedKey(_ rawKey: String?) -> String? {
        guard let trimmed = rawKey?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    /// 編集ドラフトの 16 進 PID とヘッダーから折りたたみヘッダー向けの要約コードを整形します。
    ///
    /// 責務: PID 入力が有効な 16 進数の場合のみ `OBDPIDRequest.formattedCode` を返します。
    private static func formattedDraftCode(for draft: PIDExplorerState.FormulaDraft) -> String? {
        let cleaned = draft.pidText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "0x", with: "", options: [.caseInsensitive])
        guard !cleaned.isEmpty, let pid = UInt16(cleaned, radix: 16) else {
            return nil
        }
        let cleanedHeader = draft.headerText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "0x", with: "", options: [.caseInsensitive])
        let header = cleanedHeader.isEmpty ? nil : UInt16(cleanedHeader, radix: 16)
        return OBDPIDRequest(service: draft.service, pid: pid, header: header).formattedCode
    }
}
#endif
