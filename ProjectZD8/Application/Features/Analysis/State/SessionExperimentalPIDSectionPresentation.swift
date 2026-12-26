import Foundation
import ZD8Domain

/// 単一セッション解析の「実験的 PID（検証用）」セクション表示モデルを構築する純粋プレゼンテーション型です。
///
/// `showsExperimentalPIDs == true` の場合のみ `.experimental` 定義サンプルを集約し、
/// 統計・注目イベント・AI サマリー・ハブ集計とは完全に分離して表示用データを生成します。
nonisolated struct SessionExperimentalPIDSectionPresentation: Equatable, Sendable {
    /// 実験的 PID 1 項目分の検証用表示エントリです。
    nonisolated struct Entry: Identifiable, Equatable, Sendable {
        /// 送信ヘッダーを含む OBD 要求識別子です。
        let id: OBDPIDRequest
        /// 等幅表示用の 16 進 PID/DID・CAN ヘッダー文字列です。
        let formattedCode: String
        /// PID 定義が提供する表示名キーです。
        let nameKey: String?
        /// 適用された定義リビジョン文字列です（例: `"rev.2"`）。
        let revisionText: String?
        /// 定義配信元のローカライズキーです。
        let sourceKey: String?
        /// 暫定生値文字列です（未校正数式なし時は `nil`）。
        let provisionalValueText: String?
        /// 最新応答の 16 進バイト列（`HEX`、空白区切り大文字）です。
        let hexBytesText: String
        /// 最新応答の生バイト列です（「この Hex で数式を試す」導線への引継ぎ用）。
        let rawHexBytes: [UInt8]
        /// 受信フィルタに用いる 11bit CAN ヘッダーです。未定義または未指定時は `nil` です。
        let responseHeader: UInt16?
        /// 適用された PID 定義のデータ元区分です。
        let originKind: OBDPIDOriginKind?
        /// このセッション内で観測された総サンプル件数です。
        let sampleCount: Int

        /// 既存呼び出し側互換のデフォルト引数付きで実験的 PID 表示エントリを生成します。
        ///
        /// 責務: 検証用表示文字列に加え、数式エディタ引継ぎ用の生バイト列・受信ヘッダー・由来区分を保持します。
        init(
            id: OBDPIDRequest,
            formattedCode: String,
            nameKey: String?,
            revisionText: String?,
            sourceKey: String?,
            provisionalValueText: String?,
            hexBytesText: String,
            sampleCount: Int,
            rawHexBytes: [UInt8] = [],
            responseHeader: UInt16? = nil,
            originKind: OBDPIDOriginKind? = nil
        ) {
            self.id = id
            self.formattedCode = formattedCode
            self.nameKey = nameKey
            self.revisionText = revisionText
            self.sourceKey = sourceKey
            self.provisionalValueText = provisionalValueText
            self.hexBytesText = hexBytesText
            self.sampleCount = sampleCount
            self.rawHexBytes = rawHexBytes
            self.responseHeader = responseHeader
            self.originKind = originKind
        }
    }

    /// 表示対象となる実験的 PID エントリ一覧です。
    let entries: [Entry]

    /// 表示すべき実験的 PID 項目が存在しない場合に `true` です。
    var isEmpty: Bool { entries.isEmpty }

    /// タイムラインと表示設定から実験的 PID セクション表示データを構築します。
    ///
    /// 責務: `showsExperimentalPIDs == false` 時は空配列を返し、ON 時のみ `.experimental` サンプルの暫定生値・Hex 列をまとめます。
    /// - Parameters:
    ///   - timeline: デコード済み時系列サンプル配列。
    ///   - showsExperimentalPIDs: 実験的 PID 表示トグルが ON かどうか。
    ///   - locale: 暫定生値整形に使用するロケール。
    /// - Returns: 構築済みの表示モデル。
    static func build(
        from timeline: [SessionLogAnalysisState.TimelineSample],
        showsExperimentalPIDs: Bool,
        locale: Locale = .autoupdatingCurrent
    ) -> SessionExperimentalPIDSectionPresentation {
        guard showsExperimentalPIDs else {
            return SessionExperimentalPIDSectionPresentation(entries: [])
        }
        let experimentalSamples = timeline.filter { $0.verificationStatus == .experimental }
        guard !experimentalSamples.isEmpty else {
            return SessionExperimentalPIDSectionPresentation(entries: [])
        }
        let grouped = Dictionary(grouping: experimentalSamples, by: \.request)
        let entries = grouped.keys
            .sorted { requestSortTuple($0) < requestSortTuple($1) }
            .compactMap { request -> Entry? in
                guard let group = grouped[request], let latest = latestSample(in: group) else {
                    return nil
                }
                return makeEntry(request: request, group: group, latest: latest, locale: locale)
            }
        return SessionExperimentalPIDSectionPresentation(entries: entries)
    }

    /// グループ内から観測時刻・順序が最新のサンプルを返します。
    ///
    /// 責務: 表示する最新生バイト列と暫定値を選択します。
    private static func latestSample(
        in group: [SessionLogAnalysisState.TimelineSample]
    ) -> SessionLogAnalysisState.TimelineSample? {
        group.max { lhs, rhs in
            if lhs.observedAt != rhs.observedAt {
                return lhs.observedAt < rhs.observedAt
            }
            return lhs.sequence < rhs.sequence
        }
    }

    /// 1 項目分の実験的 PID 表示エントリを生成します。
    ///
    /// 責務: 等幅 16 進コード・リビジョン・採用ソース・暫定生値（`raw`）・16 進バイト列を整形します。
    private static func makeEntry(
        request: OBDPIDRequest,
        group: [SessionLogAnalysisState.TimelineSample],
        latest: SessionLogAnalysisState.TimelineSample,
        locale: Locale
    ) -> Entry {
        let bytes = latest.rawPayload ?? latest.payload
        let hexBytes = bytes.isEmpty
            ? "--"
            : bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
        let provisionalValue = formatProvisionalValue(from: latest, locale: locale)
        let sourceKey: String? = switch latest.masterSource {
        case .bundled: "analysis.inspector.source.bundled"
        case .cloudkitPublic: "analysis.inspector.source.cloudkit_public"
        case .none: nil
        }
        return Entry(
            id: request,
            formattedCode: request.formattedCode,
            nameKey: latest.nameKey,
            revisionText: latest.appliedDefinitionRevision.map { "rev.\($0)" },
            sourceKey: sourceKey,
            provisionalValueText: provisionalValue,
            hexBytesText: hexBytes,
            sampleCount: group.count,
            rawHexBytes: bytes,
            responseHeader: latest.responseHeader,
            originKind: latest.originKind
        )
    }

    /// 最新サンプルの暫定数値と単位を整形します。
    ///
    /// 責務: 有限数値が存在する場合のみ `raw` 等の単位付き文字列を返し、未評価時は `nil` を返します。
    private static func formatProvisionalValue(
        from sample: SessionLogAnalysisState.TimelineSample,
        locale: Locale
    ) -> String? {
        guard let value = sample.value, value.isFinite else { return nil }
        let numberText = value.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
        let rawUnit = sample.unit?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolvedUnit = rawUnit.isEmpty ? "raw" : rawUnit
        return "\(numberText) \(resolvedUnit)"
    }

    /// `OBDPIDRequest` の決定論的ソートタプルを返します。
    ///
    /// 責務: `service`, `pid`, `header` 昇順の安定表示順を保証します。
    private static func requestSortTuple(_ request: OBDPIDRequest) -> (UInt8, UInt16, Int) {
        (request.service, request.pid, request.header.map(Int.init) ?? -1)
    }
}
