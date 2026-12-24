import Foundation
import ZD8Domain

/// 正応答payloadを取得時PID定義で評価し、証跡用の分類と表示用の観測へ変換します。
nonisolated struct OBDPIDPayloadDecoder: Sendable {
    /// 取得時定義の制限付き数式を評価します。
    private let evaluator: OBDPIDFormulaEvaluator

    /// 数式評価器を固定します。
    ///
    /// 責務: payload評価に使う評価器を注入します。
    /// - Parameter evaluator: 取得時定義の数式評価器。
    init(evaluator: OBDPIDFormulaEvaluator = .init()) {
        self.evaluator = evaluator
    }

    /// 1件の正応答payloadを評価します。
    ///
    /// 責務: payloadをdecode・有限値・明示rangeの分類と、有限値なら表示用観測へ変換します。
    /// - Parameters:
    ///   - payload: 未デコード正応答bytes。
    ///   - definition: 数式と任意の両端range、表示metadataを持つ取得時定義。
    ///   - observedAt: 表示用観測に付ける観測日時。
    /// - Returns: 値の評価結果と、有限値が得られた場合の表示用観測。
    func decode(_ payload: [UInt8], definition: OBDPIDDefinition, observedAt: Date) -> OBDPIDPayloadDecoding {
        let value: Double
        do {
            value = try evaluator.evaluate(definition, bytes: payload)
        } catch OBDPIDFormulaError.nonFiniteResult {
            return OBDPIDPayloadDecoding(valueOutcome: .invalidValue, sample: nil, masterSource: definition.masterSource)
        } catch {
            return OBDPIDPayloadDecoding(valueOutcome: .decodeFailure, sample: nil, masterSource: definition.masterSource)
        }
        guard value.isFinite else {
            return OBDPIDPayloadDecoding(valueOutcome: .invalidValue, sample: nil, masterSource: definition.masterSource)
        }
        let sample = makeSample(value: value, payload: payload, definition: definition, observedAt: observedAt)
        let outcome = outcomeForValue(value, minimum: definition.minimumValue, maximum: definition.maximumValue)
        return OBDPIDPayloadDecoding(valueOutcome: outcome, sample: sample, masterSource: definition.masterSource)
    }

    /// DB保存を伴わない将来数式編集UI向けに、任意バイト列と仮数式を即時プレビュー評価します。
    ///
    /// 責務: `OBDPIDFormulaEvaluator.previewEvaluate` による安全検証と値域判定・仮サンプル生成を行い、`masterSource` を欠落なく引き継ぎます。
    /// - Parameters:
    ///   - bytes: プレビュー対象のデータバイト列。
    ///   - formula: 制限付き数式文字列。
    ///   - requiredByteCount: 宣言された必要バイト数。
    ///   - unit: 表示単位文字列。
    ///   - minimumValue: 任意の範囲下限。
    ///   - maximumValue: 任意の範囲上限。
    ///   - masterSource: 定義の配信元区分（既定は `.bundled`）。
    ///   - request: 仮サンプルへ付与する OBD 要求識別子。
    ///   - observedAt: 仮サンプルへ付与する観測日時。
    /// - Returns: 値の評価結果・プレビュー観測・配信元区分をまとめたデコード結果。
    func previewDecode(
        bytes: [UInt8],
        formula: String,
        requiredByteCount: Int,
        unit: String,
        minimumValue: Double? = nil,
        maximumValue: Double? = nil,
        masterSource: OBDPIDMasterSource = .bundled,
        request: OBDPIDRequest = OBDPIDRequest(service: 0x22, pid: 0x0000),
        observedAt: Date = Date()
    ) -> OBDPIDPayloadDecoding {
        switch OBDPIDFormulaEvaluator.previewEvaluate(
            formula: formula,
            requiredByteCount: requiredByteCount,
            bytes: bytes
        ) {
        case .failure(.nonFiniteResult):
            return OBDPIDPayloadDecoding(valueOutcome: .invalidValue, sample: nil, masterSource: masterSource)
        case .failure:
            return OBDPIDPayloadDecoding(valueOutcome: .decodeFailure, sample: nil, masterSource: masterSource)
        case let .success(value):
            guard value.isFinite else {
                return OBDPIDPayloadDecoding(valueOutcome: .invalidValue, sample: nil, masterSource: masterSource)
            }
            let sample = OBDPIDSample(
                request: request,
                nameKey: "obd.pid.preview.name",
                value: value,
                unit: unit,
                category: OBDPIDCategoryResolver.resolve(canonicalMetricKey: nil, explicitCategory: nil, request: request),
                verificationStatus: .experimental,
                rawPayload: bytes,
                observedAt: observedAt
            )
            let outcome = outcomeForValue(value, minimum: minimumValue, maximum: maximumValue)
            return OBDPIDPayloadDecoding(valueOutcome: outcome, sample: sample, masterSource: masterSource)
        }
    }

    /// 有限値に対する定義上下限の閉区間チェックを実行します。
    ///
    /// 責務: 両端が設定されている場合のみ閉区間判定を行い、未設定・片側のみは有効値として扱います。
    private func outcomeForValue(_ value: Double, minimum: Double?, maximum: Double?) -> PIDRequestValueOutcome {
        guard let minimum, let maximum else { return .decodedValid }
        guard minimum <= maximum, (minimum...maximum).contains(value) else { return .invalidValue }
        return .decodedValid
    }

    /// 評価済みの値を表示用観測へ変換します。
    ///
    /// 責務: 1件の数値と取得時定義の3段カテゴリ・検証状態・実験用生バイト列・表示metadataを数値観測へまとめます。
    /// - Parameters:
    ///   - value: 評価済みの有限値。
    ///   - payload: 未加工応答バイト列（`.experimental` 時のみ保持）。
    ///   - definition: 表示metadataを持つ取得時定義。
    ///   - observedAt: 観測日時。
    /// - Returns: 表示用の数値観測。
    private func makeSample(
        value: Double,
        payload: [UInt8],
        definition: OBDPIDDefinition,
        observedAt: Date
    ) -> OBDPIDSample {
        let resolvedCategory = OBDPIDCategoryResolver.resolve(for: definition)
        let retainedRawPayload: [UInt8]? = definition.verificationStatus == .experimental ? payload : nil
        return OBDPIDSample(
            request: definition.request,
            nameKey: definition.nameKey,
            value: value,
            unit: definition.unit,
            vehicleModelCode: definition.vehicleModelCode,
            canonicalMetricKey: definition.canonicalMetricKey,
            category: resolvedCategory,
            verificationStatus: definition.verificationStatus,
            rawPayload: retainedRawPayload,
            observedAt: observedAt,
            summaryKey: definition.summaryKey,
            highValueKey: definition.highValueKey,
            lowValueKey: definition.lowValueKey,
            correlationKey: definition.correlationKey
        )
    }
}
