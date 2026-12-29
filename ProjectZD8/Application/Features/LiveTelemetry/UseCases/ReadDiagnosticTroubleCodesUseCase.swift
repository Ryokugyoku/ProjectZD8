import Foundation
import ZD8Domain

/// OBD-II 故障コード（Service 03 / 07 / 0A）とフリーズフレーム（Service 02）を読み取り、数値化・解説解決を行うユースケースです。
struct ReadDiagnosticTroubleCodesUseCase: Sendable {
    /// 生 DTC およびフリーズフレーム生バイトを取得する通信境界です。
    private let diagnosticPort: any OBDDiagnosticTroubleCodePort
    /// ライブ取得ループとのチャネル調停を担う実行境界です。
    private let acquisitionLoop: LiveTelemetryAcquisitionLoop
    /// Service 02 生バイトの数値化に用いる標準 PID 定義リポジトリです。
    private let definitionRepository: any OBDPIDDefinitionRepository
    /// 制限付き数式で生バイトを数値へ変換するデコーダです。
    private let payloadDecoder: OBDPIDPayloadDecoder
    /// 標準汎用 DTC の日本語解説とメーカー固有案内を解決する辞書です。
    private let dictionary: StandardDTCDictionary

    /// 診断取得ユースケースの依存境界を注入します。
    ///
    /// 責務: 通信ポート・調停ループ・PID 定義リポジトリ・数式デコーダ・オフライン辞書を固定します。
    /// - Parameters:
    ///   - diagnosticPort: 生の故障コードとフリーズフレームを読み取る境界。
    ///   - acquisitionLoop: ライブテレメトリとのチャネル競合を調停するループ。
    ///   - definitionRepository: Service 01 標準定義を提供するリポジトリ。
    ///   - payloadDecoder: 生バイト数値化デコーダ（既定は `.init()`）。
    ///   - dictionary: 標準 DTC 日本語辞書（既定は `.shared`）。
    init(
        diagnosticPort: any OBDDiagnosticTroubleCodePort,
        acquisitionLoop: LiveTelemetryAcquisitionLoop,
        definitionRepository: any OBDPIDDefinitionRepository,
        payloadDecoder: OBDPIDPayloadDecoder = .init(),
        dictionary: StandardDTCDictionary = .shared
    ) {
        self.diagnosticPort = diagnosticPort
        self.acquisitionLoop = acquisitionLoop
        self.definitionRepository = definitionRepository
        self.payloadDecoder = payloadDecoder
        self.dictionary = dictionary
    }

    /// 指定した接続終端から故障コード一覧と数値化済みフリーズフレームを読み取ります。
    ///
    /// 責務: 調停ループ経由で取得した生スナップショットの Service 02 バイト列を標準 PID 定義式で数値化し、
    /// 表示用の `DiagnosticTroubleCodeSnapshot` を構築します。
    /// - Parameter endpoint: OBD アダプターの物理またはデモ接続終端。
    /// - Returns: 各サービスの読取結果・故障コード・数値化済みフリーズフレームを含むスナップショット。
    /// - Throws: 回復中/一時停止中の `.acquisitionPaused`、通信失敗、またはキャンセルエラー。
    func execute(using endpoint: OBDConnectionEndpoint) async throws -> DiagnosticTroubleCodeSnapshot {
        let port = diagnosticPort
        let rawSnapshot = try await acquisitionLoop.executeDiagnosticInterrupt {
            try await port.readDiagnosticRawSnapshot(using: endpoint)
        }
        let freezeFrame = rawSnapshot.rawFreezeFrame.map {
            buildFreezeFrameSnapshot(from: $0, observedAt: rawSnapshot.scannedAt)
        }
        return DiagnosticTroubleCodeSnapshot(
            scannedAt: rawSnapshot.scannedAt,
            protocolLabel: rawSnapshot.protocolLabel,
            serviceOutcomes: rawSnapshot.serviceOutcomes,
            codes: rawSnapshot.codes,
            freezeFrame: freezeFrame
        )
    }

    /// 1 件の故障コードに対応するオフライン辞書解説またはメーカー固有案内を返します。
    ///
    /// 責務: 標準コードの日本語解説引き当ておよびメーカー固有コードの非推測フォールバックを辞書へ委譲します。
    /// - Parameter code: 対象のデコード済み故障コード。
    /// - Returns: 客観的な概要および点検目安情報。
    func explanation(for code: DiagnosticTroubleCode) -> DiagnosticTroubleCodeExplanation {
        dictionary.explanation(for: code)
    }

    /// 複数の故障コードに対応する解説辞書（コード文字列キー）をまとめて解決します。
    ///
    /// 責務: スキャン結果の故障コード群に対する辞書引き当てを一括で組み立てます。
    /// - Parameter codes: 対象の故障コード配列。
    /// - Returns: 故障コード文字列をキー、解説情報を値とする辞書。
    func explanations(for codes: [DiagnosticTroubleCode]) -> [String: DiagnosticTroubleCodeExplanation] {
        var result: [String: DiagnosticTroubleCodeExplanation] = [:]
        for code in codes where result[code.code] == nil {
            result[code.code] = dictionary.explanation(for: code)
        }
        return result
    }

    /// 生フリーズフレームを標準 Service 01 PID 定義式で数値化済みスナップショットへ変換します。
    ///
    /// 責務: 各 PID の生ペイロードを `OBDPIDPayloadDecoder` で評価し、成功値と失敗/未取得分類を集約します。
    /// - Parameters:
    ///   - raw: `Data` 層が抽出した生フリーズフレームスナップショット。
    ///   - observedAt: 数値化結果に紐付けるスキャン日時。
    /// - Returns: 数値化済み計測値と PID 別状態を含む `FreezeFrameSnapshot`。
    private func buildFreezeFrameSnapshot(
        from raw: FreezeFrameRawSnapshot,
        observedAt: Date
    ) -> FreezeFrameSnapshot {
        let definitionsByPID = loadStandardService01DefinitionsByPID()
        var readings: [FreezeFrameReading] = []
        var statusByPID: [UInt8: FreezeFramePIDStatus] = [:]
        var unreceivedCount = 0

        for entry in raw.entries {
            let status = decodeFreezeFrameEntry(
                entry,
                definitionsByPID: definitionsByPID,
                observedAt: observedAt
            )
            statusByPID[entry.pid] = status
            if case let .decoded(reading) = status {
                readings.append(reading)
            } else {
                unreceivedCount += 1
            }
        }

        return FreezeFrameSnapshot(
            frameNumber: raw.frameNumber,
            triggerDTCCode: raw.triggerDTCCode,
            readings: readings,
            statusByPID: statusByPID,
            unreceivedCount: unreceivedCount,
            timedOutBudgetExceeded: raw.timedOutBudgetExceeded,
            hadTransportError: raw.hadTransportError
        )
    }

    /// 1 PID 分の Service 02 生応答状態を数値化後の状態へ変換します。
    ///
    /// 責務: 生ペイロードが存在する場合は標準定義式で有限値へ変換し、異常状態は分類を保ったまま引き継ぎます。
    private func decodeFreezeFrameEntry(
        _ entry: FreezeFrameRawReading,
        definitionsByPID: [UInt8: OBDPIDDefinition],
        observedAt: Date
    ) -> FreezeFramePIDStatus {
        switch entry.status {
        case let .rawPayload(payload):
            guard let definition = definitionsByPID[entry.pid] else {
                return .decodeFailure
            }
            let decoding = payloadDecoder.decode(payload, definition: definition, observedAt: observedAt)
            guard let sample = decoding.sample else {
                return .decodeFailure
            }
            let reading = FreezeFrameReading(
                request: definition.request,
                nameKey: definition.nameKey,
                value: sample.value,
                unit: definition.unit,
                rawPayload: payload
            )
            return .decoded(reading)
        case .noData:
            return .noData
        case let .negativeResponse(code):
            return .negativeResponse(code)
        case .timedOut:
            return .timedOut
        case .rejected:
            return .rejected
        case .malformed:
            return .malformed
        }
    }

    /// Service 01 の有効な標準 PID 定義を PID 番号（`UInt8`）別に読み込みます。
    ///
    /// 責務: 車種専用や廃止済み定義を除外し、1 バイト PID ごとに最優先の標準数値化定義を索引化します。
    private func loadStandardService01DefinitionsByPID() -> [UInt8: OBDPIDDefinition] {
        guard let definitions = try? definitionRepository.activeDefinitions() else {
            return [:]
        }
        var result: [UInt8: OBDPIDDefinition] = [:]
        for definition in definitions {
            guard !definition.isDeprecated,
                  !definition.isVehicleSpecific,
                  definition.service == 0x01,
                  definition.isDecodable,
                  definition.pid <= UInt16(UInt8.max) else {
                continue
            }
            let pid = UInt8(definition.pid)
            if let existing = result[pid], !isHigherPriority(definition, over: existing) {
                continue
            }
            result[pid] = definition
        }
        return result
    }

    /// 同一 PID の候補から優先採用すべき定義を判定します。
    ///
    /// 責務: 検証済み優先・`priority` 降順・`revision` 降順・`definitionKey` 昇順で決定的に選択します。
    private func isHigherPriority(_ lhs: OBDPIDDefinition, over rhs: OBDPIDDefinition) -> Bool {
        if lhs.verificationStatus != rhs.verificationStatus {
            return lhs.verificationStatus == .verified
        }
        if lhs.priority != rhs.priority {
            return lhs.priority > rhs.priority
        }
        if lhs.revision != rhs.revision {
            return lhs.revision > rhs.revision
        }
        return lhs.definitionKey < rhs.definitionKey
    }
}
