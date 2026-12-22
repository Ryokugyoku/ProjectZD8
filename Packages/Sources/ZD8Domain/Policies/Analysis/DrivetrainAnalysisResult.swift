import Foundation

/// 駆動・トランスミッション解析ポリシーの統合出力モデルです。
nonisolated public struct DrivetrainAnalysisResult: Equatable, Sendable {
    /// 解析時に指定されたトランスミッション設定モードです。
    public let requestedMode: TransmissionKindSelection
    /// 自動判定または手動指定により最終的に適用された種別（`.stepped` または `.cvt`）です。
    public let effectiveTransmissionKind: TransmissionKindSelection
    /// モード `.auto` 時に十分な分布根拠をもって自動判定できたかを示します。手動時は `true`。
    public let isClassificationConfident: Bool
    /// 対象となったセッション数です。
    public let sessionCount: Int
    /// 有効走行ウィンドウ数（0.5 秒単位）です。
    public let validDrivingWindowCount: Int
    /// 有効走行の総時間（秒）です。
    public let validDrivingDurationSeconds: Double
    /// 有段モードのギア段別集計・シフト頻度結果です。CVT 適用時は `nil`。
    public let steppedResult: DrivetrainSteppedAnalysisResult?
    /// CVT モードの連続レシオ・張り付き・巡航ドリフト結果です。有段適用時は `nil`。
    public let cvtResult: DrivetrainCVTAnalysisResult?
    /// 電スロ追従応答の解析結果です。ペダルまたはスロットル未取得時は `nil`。
    public let throttleResponse: ElectronicThrottleResponseSummary?
    /// AT 油温の解析結果です。AT 油温 PID 未取得時は `nil`。
    public let atfTemperature: ATFTemperatureSummary?
    /// 種別判定および全体算出根拠の記述モデルです。
    public let classificationEvidence: CalculationEvidenceDescriptor

    /// 駆動・ミッション解析結果を生成します。
    ///
    /// 責務: ミッション判定・有段/CVT 別集計・電スロ・AT 油温と各算出根拠を統合保持します。
    public init(
        requestedMode: TransmissionKindSelection,
        effectiveTransmissionKind: TransmissionKindSelection,
        isClassificationConfident: Bool,
        sessionCount: Int,
        validDrivingWindowCount: Int,
        validDrivingDurationSeconds: Double,
        steppedResult: DrivetrainSteppedAnalysisResult?,
        cvtResult: DrivetrainCVTAnalysisResult?,
        throttleResponse: ElectronicThrottleResponseSummary?,
        atfTemperature: ATFTemperatureSummary?,
        classificationEvidence: CalculationEvidenceDescriptor
    ) {
        self.requestedMode = requestedMode
        self.effectiveTransmissionKind = effectiveTransmissionKind
        self.isClassificationConfident = isClassificationConfident
        self.sessionCount = max(0, sessionCount)
        self.validDrivingWindowCount = max(0, validDrivingWindowCount)
        self.validDrivingDurationSeconds = max(0, validDrivingDurationSeconds)
        self.steppedResult = steppedResult
        self.cvtResult = cvtResult
        self.throttleResponse = throttleResponse
        self.atfTemperature = atfTemperature
        self.classificationEvidence = classificationEvidence
    }
}
