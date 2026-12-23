import Foundation
import ZD8Domain

/// 車両諸元自動補完・書類 OCR・差分プレビューの一時状態を編集中プロフィールから分離して保持します。
struct VehicleSpecificationLookupState: Equatable, Sendable {
    /// 諸元補完ワークフローの実行中段階です。
    enum Phase: Equatable, Sendable {
        /// 待機中または候補・プレビュー表示中です。
        case idle
        /// オフライン車種辞書・外部ナレッジ検索を実行中です。
        case searchingCatalog
        /// 明示同意に基づく NHTSA vPIC VIN 照会を実行中です。
        case searchingNHTSAVIN
        /// 検証済み HTTPS Web ページ本文を取得中です。
        case fetchingWebPage
        /// 書類画像または PDF のテキスト認識を実行中です。
        case runningOCR
        /// 非 PII テキストから車両諸元を構造化抽出中です。
        case extractingSpecification

        /// 非同期処理を実行中かどうかを返します。
        var isBusy: Bool {
            self != .idle
        }
    }

    /// 諸元補完シートを表示中かどうかです。
    var isSheetPresented = false
    /// 現在の非同期処理フェーズです。
    var phase: Phase = .idle
    /// 検索または抽出で得られた候補一覧です。
    var suggestions: [VehicleSpecificationSuggestion] = []
    /// ユーザーが確認・採用切替中の差分プレビューです。
    var diffPreview: VehicleSpecificationDiffPreview?
    /// 補完処理失敗時のローカライズキーです（エディタ保存失敗とは独立）。
    var failureKey: String?
    /// 部分成功時の補助警告ローカライズキーです。
    var warningKey: String?
    /// オフライン辞書・RAG 検索を少なくとも 1 回実行済みかどうかです。
    var hasSearchedCatalog = false
    /// 明示同意による NHTSA vPIC 照会を少なくとも 1 回実行済みかどうかです。
    var hasSearchedNHTSA = false
    /// 差分比較基準として捕捉した最新の編集中ドラフトプロフィールです。
    var targetDraftProfile: VehicleProfile?
    /// 差分適用をエディタ `@State draft` へ安全に通知するための単調増加世代番号です。
    var specificationRevision: Int = 0
    /// 直近の差分適用で反映すべき採用項目パッチです。
    var lastAppliedSpecificationPatch: VehicleSpecificationDraftPatch?

    /// シート閉じ・キャンセル時に一時的な補完表示・検索結果を初期化します。
    ///
    /// 責務: 適用済み世代番号と直近パッチ履歴を壊さず、シートと検索・プレビュー一時状態だけを片付けます。
    mutating func resetTransientLookupState() {
        isSheetPresented = false
        phase = .idle
        suggestions = []
        diffPreview = nil
        failureKey = nil
        warningKey = nil
        hasSearchedCatalog = false
        hasSearchedNHTSA = false
        targetDraftProfile = nil
    }

    /// 編集セッションの開始・終了・車両切替時に補完セッション全体を初期化します。
    ///
    /// 責務: `specificationRevision` の単調増加性は維持しつつ、一時状態と直近適用パッチをクリアします。
    mutating func resetSession() {
        resetTransientLookupState()
        lastAppliedSpecificationPatch = nil
    }
}
