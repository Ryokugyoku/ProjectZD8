import ZD8Domain
/// 1件の正応答payloadを取得時定義で評価した結果です。
nonisolated struct OBDPIDPayloadDecoding: Equatable, Sendable {
    /// 取得証跡へ残す値の評価結果です。
    let valueOutcome: PIDRequestValueOutcome
    /// 表示へ流す数値観測です。数値化できない場合は `nil` です。
    let sample: OBDPIDSample?
    /// 評価に使用した定義の配信元区分です。
    let masterSource: OBDPIDMasterSource
    /// 評価に使用した定義のデータ元（公式管理者・コミュニティ承認・端末独自）区分です。
    let originKind: OBDPIDOriginKind

    /// 値の評価結果と表示用観測を対応付けます。
    ///
    /// 責務: 同じpayloadから得た証跡用の分類と表示用の観測・配信元区分・データ元区分を1件にまとめます。
    /// - Parameters:
    ///   - valueOutcome: 取得証跡へ残す値の評価結果。
    ///   - sample: 表示へ流す数値観測。数値化できない場合は `nil`。
    ///   - masterSource: 評価元定義の配信元区分（既定は `.bundled`）。
    ///   - originKind: 評価元定義のデータ元区分（既定は `.officialAdmin`）。
    init(
        valueOutcome: PIDRequestValueOutcome,
        sample: OBDPIDSample?,
        masterSource: OBDPIDMasterSource = .bundled,
        originKind: OBDPIDOriginKind = .officialAdmin
    ) {
        self.valueOutcome = valueOutcome
        self.sample = sample
        self.masterSource = masterSource
        self.originKind = originKind
    }
}
