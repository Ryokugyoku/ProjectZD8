import Foundation
import ZD8Domain

extension PIDExplorerState.FormulaDraft {
    /// 既存の独自PID定義から編集ドラフトを復元します。
    ///
    /// 責務: 永続化済み独自PIDの全項目を編集可能なテキスト・選択状態へ展開します。
    static func fromCustomDefinition(_ custom: CustomOBDPIDDefinition) -> PIDExplorerState.FormulaDraft {
        let def = custom.definition
        let pidFormat = (def.service == 0x22 || def.pid > 0xFF) ? "%04X" : "%02X"
        return PIDExplorerState.FormulaDraft(
            editingCustomID: custom.id, vehicleID: custom.vehicleID, service: def.service,
            pidText: String(format: pidFormat, def.pid),
            headerText: def.header.map { String(format: "%03X", $0) } ?? "",
            responseHeaderText: def.responseHeader.map { String(format: "%03X", $0) } ?? "",
            vehicleModelCode: def.vehicleModelCode ?? "",
            canonicalMetricKey: def.canonicalMetricKey, category: def.category,
            transmissionType: def.transmissionType, displayName: custom.displayName, notes: custom.notes,
            requiredByteCount: def.requiredByteCount ?? 1, formula: def.formula ?? "A", unit: def.unit,
            minimumValueText: def.minimumValue.map { String($0) } ?? "",
            maximumValueText: def.maximumValue.map { String($0) } ?? "",
            pollingTier: def.pollingTier,
            sourceURI: def.sourceURI == CustomOBDPIDDefinition.defaultLocalSourceURI ? "" : def.sourceURI,
            sampleHexText: PIDFormulaEditorPresentation.formatHexString(from: custom.sampleHexPayload),
            isDraft: custom.isDraft, isDirty: false, lastSavedAt: custom.updatedAt
        )
    }

    /// ライブ探索候補や過去セッションHex抽出結果から新規編集ドラフトを初期化します。
    ///
    /// 責務: 観測したService・PID・CANヘッダー・代表生バイト列を数式エディタへ損失なく引き継ぎます。
    static func fromPrefill(
        service: UInt8, pid: UInt16, header: UInt16?, responseHeader: UInt16?,
        rawBytes: [UInt8], vehicleID: VehicleID?, modelCode: String?
    ) -> PIDExplorerState.FormulaDraft {
        let pidFormat = (service == 0x22 || pid > 0xFF) ? "%04X" : "%02X"
        let byteCount = max(1, min(8, rawBytes.isEmpty ? 1 : rawBytes.count))
        return PIDExplorerState.FormulaDraft(
            editingCustomID: nil, vehicleID: vehicleID, service: service,
            pidText: String(format: pidFormat, pid),
            headerText: header.map { String(format: "%03X", $0) } ?? "",
            responseHeaderText: responseHeader.map { String(format: "%03X", $0) } ?? "",
            vehicleModelCode: service == 0x01 ? "" : (modelCode ?? ""),
            requiredByteCount: byteCount, formula: "A",
            sampleHexText: PIDFormulaEditorPresentation.formatHexString(from: rawBytes),
            isDraft: true, isDirty: true, lastSavedAt: nil
        )
    }

    /// 入力テキストを解析して `ManageCustomOBDPIDUseCase.DraftInput` を構築します。
    ///
    /// 責務: 16進PID・CANヘッダー・数値範囲・代表Hexバイト列を検証し、不備時はエラーキーを返します。
    func makeDraftInput(asDraftOverride: Bool? = nil) -> Result<ManageCustomOBDPIDUseCase.DraftInput, ValidationMessageKey> {
        guard let pidValue = Self.parseHexUInt16(pidText) else { return .failure("pid_explorer.error.invalid_pid_format") }
        guard let headerValue = Self.parseOptionalHexUInt16(headerText),
              let responseHeaderValue = Self.parseOptionalHexUInt16(responseHeaderText) else {
            return .failure("pid_explorer.error.invalid_header_format")
        }
        guard let minVal = Self.parseOptionalDouble(minimumValueText),
              let maxVal = Self.parseOptionalDouble(maximumValueText) else {
            return .failure("pid_explorer.error.invalid_value_range")
        }
        let sampleBytes: [UInt8]
        switch PIDFormulaEditorPresentation.parseOptionalHexBytes(sampleHexText) {
        case let .success(parsed): sampleBytes = parsed ?? []
        case let .failure(hexError): return .failure(ValidationMessageKey(hexError.errorKey))
        }
        let trimmedFormula = Self.nilIfBlank(formula)
        return .success(ManageCustomOBDPIDUseCase.DraftInput(
            vehicleID: vehicleID, service: service, pid: pidValue,
            header: headerValue, responseHeader: responseHeaderValue,
            vehicleModelCode: Self.nilIfBlank(vehicleModelCode),
            canonicalMetricKey: canonicalMetricKey, category: category,
            transmissionType: transmissionType, displayName: displayName, notes: notes,
            requiredByteCount: trimmedFormula == nil ? nil : requiredByteCount,
            formula: trimmedFormula, unit: unit.trimmingCharacters(in: .whitespacesAndNewlines),
            minimumValue: minVal, maximumValue: maxVal, pollingTier: pollingTier,
            sourceURI: Self.nilIfBlank(sourceURI), sampleHexPayload: sampleBytes,
            isDraft: asDraftOverride ?? isDraft
        ))
    }

    /// 現在のドラフト入力値を用いて数式プレビューを即時評価します。
    ///
    /// 責務: `PIDFormulaEditorPresentation` 経由で `OBDPIDPayloadDecoder.previewDecode` を実行します。
    func evaluatePreview(locale: Locale = .autoupdatingCurrent) -> PIDFormulaEditorPresentation.PreviewResult {
        let pidValue = Self.parseHexUInt16(pidText) ?? 0
        let headerValue = Self.parseOptionalHexUInt16(headerText) ?? nil
        let minVal = Self.parseOptionalDouble(minimumValueText) ?? nil
        let maxVal = Self.parseOptionalDouble(maximumValueText) ?? nil
        return PIDFormulaEditorPresentation.evaluatePreview(
            hexText: sampleHexText, formula: formula, requiredByteCount: requiredByteCount,
            unit: unit, minimumValue: minVal, maximumValue: maxVal, masterSource: .bundled,
            request: OBDPIDRequest(service: service, pid: pidValue, header: headerValue), locale: locale
        )
    }

    /// 16進文字列を `UInt16` に変換します（`0x` 接頭辞許容・空白除去）。
    ///
    /// 責務: PIDやCANヘッダーの16進入力を数値へ正規化します。
    private static func parseHexUInt16(_ raw: String) -> UInt16? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "0x", with: "", options: [.caseInsensitive])
        return cleaned.isEmpty ? nil : UInt16(cleaned, radix: 16)
    }

    /// 任意入力の16進文字列を `UInt16?` に変換します（空欄は `.some(nil)`、不正値は `nil`）。
    ///
    /// 責務: 省略可能なCANヘッダー入力の「未指定」と「書式エラー」を区別します。
    private static func parseOptionalHexUInt16(_ raw: String) -> UInt16?? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .some(nil) }
        guard let parsed = parseHexUInt16(trimmed) else { return nil }
        return .some(parsed)
    }

    /// 任意入力の数値文字列を有限な `Double?` に変換します（空欄は `.some(nil)`、不正値は `nil`）。
    ///
    /// 責務: 最小値・最大値入力の「未指定」と「非数・無限大エラー」を区別します。
    private static func parseOptionalDouble(_ raw: String) -> Double?? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .some(nil) }
        guard let parsed = Double(trimmed), parsed.isFinite else { return nil }
        return .some(parsed)
    }

    /// 前後空白を除去し、空文字なら `nil` を返します。
    ///
    /// 責務: 任意テキスト項目の空白のみ入力を未指定として正規化します。
    private static func nilIfBlank(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

extension PIDExplorerState {
    /// アカウント識別子をトリム正規化し、空文字なら `nil` を返します。
    ///
    /// 責務: 空白のみのアカウント識別子を未サインインとして一貫判定します。
    static func normalizedAccountIdentifier(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    /// ユースケース・ドメイン・通信の各種エラーを表示用ローカライズキーへ変換します。
    ///
    /// 責務: `@MainActor` 隔離ユースケースエラーとドメインエラーを統合してインライン表示キーへ解決します。
    @MainActor
    static func errorKey(for error: any Error, fallback: String) -> String {
        if let domainKey = PIDFormulaEditorPresentation.domainErrorKey(for: error) { return domainKey }
        switch error {
        case ManageCustomOBDPIDUseCase.Error.emptyAccountIdentifier,
             SubmitCommunityPIDUseCase.Error.emptyAccountIdentifier,
             SubmitPIDReliabilityReportUseCase.Error.emptyAccountIdentifier,
             RunPIDLiveDiscoveryUseCase.Error.emptyAccountIdentifier:
            return "pid_explorer.error.account_required"
        case ManageCustomOBDPIDUseCase.Error.definitionNotFound,
             SubmitCommunityPIDUseCase.Error.customDefinitionNotFound:
            return "pid_explorer.error.custom_pid_not_found"
        case SubmitCommunityPIDUseCase.Error.licenseAttestationRequired:
            return "pid_explorer.submission.error.license_required"
        case SubmitCommunityPIDUseCase.Error.dailySubmissionQuotaExceeded:
            return "pid_explorer.submission.error.daily_quota_exceeded"
        case SubmitPIDReliabilityReportUseCase.Error.invalidVehicleModelCode:
            return "pid_explorer.report.error.invalid_vehicle_model"
        case SubmitPIDReliabilityReportUseCase.Error.invalidObservedSampleCount:
            return "pid_explorer.report.error.invalid_sample_count"
        case SubmitPIDReliabilityReportUseCase.Error.dailyTotalReportQuotaExceeded:
            return "pid_explorer.report.error.daily_total_quota_exceeded"
        case SubmitPIDReliabilityReportUseCase.Error.dailyDefinitionReportQuotaExceeded:
            return "pid_explorer.report.error.daily_definition_quota_exceeded"
        default:
            return fallback
        }
    }
}
