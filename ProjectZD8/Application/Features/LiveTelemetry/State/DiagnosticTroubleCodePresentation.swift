import Foundation
import ZD8Domain

/// 故障コード（DTC）およびフリーズフレーム表示用の SwiftUI 非依存プレゼンテーション定義です。
///
/// iOS と macOS で共通の色分類・ローカライズキー・数値整形・安全基準準拠の定型表現を提供します。
nonisolated enum DiagnosticTroubleCodePresentation {
    /// 故障コード種別（Service 03 / 07 / 0A）に対応する表示トーンです。
    enum KindTone: Equatable, Sendable {
        /// 確定故障コード（Service 03）向けの赤（`#FF3B30`）トーンです。
        case confirmedRed
        /// 保留故障コード（Service 07）向けのオレンジ（`#FF9500`）トーンです。
        case pendingOrange
        /// 永続故障コード（Service 0A）向けのグレー（`#8E8E93`）トーンです。
        case permanentGray
    }

    /// サービス単位読取結果のステータス表示トーンです。
    enum ServiceTone: Equatable, Sendable {
        /// 1 件以上のコードが検出された状態です。
        case detected(KindTone)
        /// 故障コード 0 件の正応答が確定した状態です。
        case confirmedZero
        /// `NO DATA` または非対応など応答が得られなかった状態です。
        case muted
        /// 負応答 `7F`・タイムアウト・形式不正・通信障害・一部 ECU 失敗がある警告状態です。
        case warning
    }

    /// スキャン全体の集約サマリ分類です。
    enum OverallStatus: Equatable, Sendable {
        /// 1 件以上の故障コードが検出されました。
        case hasCodes(count: Int)
        /// 全対象サービス（03 / 07 / 0A）が部分失敗なしの確定 0 件応答でした。
        case confirmedZeroAllServices
        /// 表示コードは 0 件ですが、一部サービスに `NO DATA`・負応答 `7F`・通信障害等があります。
        case noCodesWithIncompleteServices
    }

    /// サービス（03 / 07 / 0A）ごとの表示行データです。
    struct ServiceOutcomeRow: Equatable, Identifiable, Sendable {
        /// 対象サービス種別です。
        let kind: DiagnosticTroubleCodeKind
        /// サービス番号表示文字列（`"03"` / `"07"` / `"0A"`）です。
        let serviceNumberText: String
        /// サービス種別名のローカライズキーです。
        let kindTitleKey: String
        /// 読取状態を表すローカライズキーです。
        let statusKey: String
        /// 負応答コード（例: `"0x11"`）等の補助引数文字列です。
        let statusArgumentText: String?
        /// 検出された故障コード件数です。
        let codeCount: Int
        /// 複数 ECU 応答内で発生した部分失敗件数です。
        let partialFailureCount: Int
        /// サービス状態バッジのトーンです。
        let tone: ServiceTone

        /// 行識別子としてのサービス種別です。
        var id: DiagnosticTroubleCodeKind { kind }
        /// 部分 ECU 失敗が混在しているかどうかです。
        var hasPartialFailures: Bool { partialFailureCount > 0 }
    }

    /// 一部 ECU で発生した失敗の表示情報です。
    struct ECUFailureRow: Equatable, Sendable {
        /// 送信元 ECU の CAN ID 表記（例: `"0x7E9"`）です。不明時は `nil` です。
        let canIDText: String?
        /// 失敗理由を表すローカライズキーです。
        let reasonKey: String
        /// 負応答 `7F` 時の NRC 16 進表記（例: `"0x11"`）です。
        let nrcHexText: String?
    }

    /// フリーズフレーム計測値 1 行分の表示情報です。
    struct FreezeFrameRow: Equatable, Identifiable, Sendable {
        /// 対象の Service/PID 識別子です。
        let id: OBDPIDRequest
        /// PID 表示名称のローカライズキーです。
        let nameKey: String
        /// ロケール適用済みの数値文字列です。
        let formattedValueText: String
        /// 単位文字列です。
        let unitText: String
        /// 16 進 HEX 生バイト表記です。
        let rawHexText: String?
    }

    /// 故障コード画面起動ボタンのタイトルキーです。
    static let buttonTitleKey = "telemetry.dtc.button.title"
    /// 診断シートタイトルキーです。
    static let sheetTitleKey = "telemetry.dtc.sheet.title"
    /// 再読取ボタンのタイトルキーです。
    static let rescanButtonTitleKey = "telemetry.dtc.button.rescan"
    /// 読取中止ボタンのタイトルキーです。
    static let cancelButtonTitleKey = "telemetry.dtc.button.cancel"
    /// 読取中の進行メッセージキーです。
    static let scanningMessageKey = "telemetry.dtc.status.scanning"
    /// 読取専用方針（Service 04 非搭載）の案内キーです。
    static let readOnlyNoticeKey = "telemetry.dtc.read_only_notice"
    /// 常時表示する客観的免責注記のキーです。
    static let disclaimerKey = "telemetry.dtc.disclaimer"
    /// メーカー固有・予約領域コード向け注記のキーです。
    static let manufacturerSpecificNoticeKey = "telemetry.dtc.manufacturer_specific_notice"
    /// 全サービス確定 0 件時のサマリキーです。
    static let emptyConfirmedZeroKey = "telemetry.dtc.empty.confirmed_zero"
    /// コード 0 件かつ一部サービス異常・非応答時の注意キーです。
    static let emptyWithAnomaliesKey = "telemetry.dtc.empty.with_anomalies"

    /// 故障コード種別に対応する表示トーンを返します。
    ///
    /// 責務: 確定（赤）・保留（オレンジ）・永続（グレー）の色分類を統一します。
    /// - Parameter kind: 故障コード種別。
    /// - Returns: 種別に対応する表示トーン。
    static func tone(for kind: DiagnosticTroubleCodeKind) -> KindTone {
        switch kind {
        case .confirmed: .confirmedRed
        case .pending: .pendingOrange
        case .permanent: .permanentGray
        }
    }

    /// 故障コード種別の表示名ローカライズキーを返します。
    ///
    /// 責務: Service 03 / 07 / 0A ごとの見出し文言キーを解決します。
    /// - Parameter kind: 故障コード種別。
    /// - Returns: ローカライズキー。
    static func kindTitleKey(for kind: DiagnosticTroubleCodeKind) -> String {
        switch kind {
        case .confirmed: "telemetry.dtc.kind.confirmed"
        case .pending: "telemetry.dtc.kind.pending"
        case .permanent: "telemetry.dtc.kind.permanent"
        }
    }

    /// スナップショットから 03 / 07 / 0A 各サービスの表示行一覧を生成します。
    ///
    /// 責務: `NO DATA`・負応答 `7F`・通信障害を確定 0 件に丸め込まず、サービス別表示行へ変換します。
    /// - Parameter snapshot: 読取済み DTC スナップショット。
    /// - Returns: 03 → 07 → 0A の順で整列したサービス状態行一覧。
    static func serviceOutcomeRows(from snapshot: DiagnosticTroubleCodeSnapshot) -> [ServiceOutcomeRow] {
        DiagnosticTroubleCodeKind.allCases.map { kind in
            let outcome = snapshot.serviceOutcomes[kind] ?? .unsupported
            return makeServiceOutcomeRow(kind: kind, outcome: outcome)
        }
    }

    /// 複数 ECU の部分失敗配列を表示用データへ変換します。
    ///
    /// 責務: CAN ID と失敗理由（NRC 含む）を UI 表示向けの値へ整形します。
    /// - Parameter failures: 部分失敗した ECU の一覧。
    /// - Returns: 表示用の部分失敗配列。
    static func ecuFailureRows(from failures: [DiagnosticECUFailure]) -> [ECUFailureRow] {
        failures.map { failure in
            let canIDText = ecuCanIDText(failure.canID)
            switch failure.reason {
            case let .negativeResponse(nrc):
                return ECUFailureRow(
                    canIDText: canIDText,
                    reasonKey: "telemetry.dtc.ecu_failure.negative_response %@",
                    nrcHexText: formatHexByte(nrc.rawByte)
                )
            case .malformed:
                return ECUFailureRow(
                    canIDText: canIDText,
                    reasonKey: "telemetry.dtc.ecu_failure.malformed",
                    nrcHexText: nil
                )
            case .rejected:
                return ECUFailureRow(
                    canIDText: canIDText,
                    reasonKey: "telemetry.dtc.ecu_failure.rejected",
                    nrcHexText: nil
                )
            }
        }
    }

    /// スナップショット全体の確定 0 件／異常混在／検出ありを判定します。
    ///
    /// 責務: 全サービスが部分失敗なしの `.responded([], [])` の場合のみ確定 0 件と判定し、
    /// `NO DATA` や負応答 `7F` を「異常なし」として扱わないようにします。
    /// - Parameter snapshot: 判定対象のスナップショット。
    /// - Returns: スキャン全体の集約状態。
    static func overallStatus(for snapshot: DiagnosticTroubleCodeSnapshot) -> OverallStatus {
        if !snapshot.codes.isEmpty {
            return .hasCodes(count: snapshot.codes.count)
        }
        let allConfirmedZero = DiagnosticTroubleCodeKind.allCases.allSatisfy { kind in
            guard case let .responded(codes, partialFailures) = snapshot.serviceOutcomes[kind] else {
                return false
            }
            return codes.isEmpty && partialFailures.isEmpty
        }
        return allConfirmedZero ? .confirmedZeroAllServices : .noCodesWithIncompleteServices
    }

    /// シート表示時に単発スキャンを自動開始すべきかどうかを判定します。
    ///
    /// 責務: 未取得かつ読取未実行の場合のみ自動開始とし、前回スキャン結果がある再表示時は結果保持のまま表示します。
    /// - Parameter scanState: 現在の故障コードスキャン状態。
    /// - Returns: 自動スキャンを開始する場合は `true`。
    static func shouldAutoStartScanOnOpen(_ scanState: DiagnosticTroubleCodeScanState) -> Bool {
        scanState.snapshot == nil && !scanState.isScanning
    }

    /// Service 02 フリーズフレームの数値化済み計測値をロケール適用済みの行一覧へ変換します。
    ///
    /// 責務: 小数 0〜2 桁の数値整形と 16 進 HEX 表記を iOS/macOS 共通で生成します。
    /// - Parameters:
    ///   - freezeFrame: 数値化済みフリーズフレーム。
    ///   - locale: 数値整形に用いるロケール。
    /// - Returns: 表示用のフリーズフレーム行一覧。
    static func freezeFrameRows(
        from freezeFrame: FreezeFrameSnapshot,
        locale: Locale
    ) -> [FreezeFrameRow] {
        let formatter = LiveTelemetrySampleFormatter()
        return freezeFrame.readings.map { reading in
            let formattedValue = reading.value.formatted(
                .number.precision(.fractionLength(0...2)).locale(locale)
            )
            return FreezeFrameRow(
                id: reading.request,
                nameKey: reading.nameKey,
                formattedValueText: formattedValue,
                unitText: reading.unit,
                rawHexText: formatter.rawPayloadHexText(reading.rawPayload)
            )
        }
    }

    /// フリーズフレーム収集の打切りや未取得に関する注意文言キー一覧を返します。
    ///
    /// 責務: 時間予算超過・通信エラー・未取得 PID がある場合に明示的な注意キーを返します。
    /// - Parameter freezeFrame: 数値化済みフリーズフレーム。
    /// - Returns: 表示すべき注意文言ローカライズキーの配列。
    static func freezeFrameNoticeKeys(from freezeFrame: FreezeFrameSnapshot) -> [String] {
        var keys: [String] = []
        if freezeFrame.timedOutBudgetExceeded {
            keys.append("telemetry.dtc.freeze_frame.notice.budget_exceeded")
        }
        if freezeFrame.hadTransportError {
            keys.append("telemetry.dtc.freeze_frame.notice.transport_error")
        }
        if freezeFrame.unreceivedCount > 0 {
            keys.append("telemetry.dtc.freeze_frame.notice.partial_unreceived")
        }
        return keys
    }

    /// 1 件の故障コードに対するオフライン辞書解説またはメーカー固有案内を返します。
    ///
    /// 責務: `StandardDTCDictionary` による客観的な解説・メーカー固有非推測案内を解決します。
    /// - Parameters:
    ///   - code: 対象の故障コード。
    ///   - dictionary: 参照する標準 DTC 辞書（既定は `.shared`）。
    /// - Returns: 客観的解説および点検目安。
    static func explanation(
        for code: DiagnosticTroubleCode,
        dictionary: StandardDTCDictionary = .shared
    ) -> DiagnosticTroubleCodeExplanation {
        dictionary.explanation(for: code)
    }

    /// ECU CAN ID を 16 進表記文字列（例: `"0x7E8"`）へ整形します。
    ///
    /// 責務: ヘッダー有効時に記録された送信元 CAN ID を等幅表示向け文字列に変換します。
    /// - Parameter canID: 送信元 ECU の CAN ID。
    /// - Returns: `"0x..."` 形式の文字列。`nil` 時は `nil`。
    static func ecuCanIDText(_ canID: UInt32?) -> String? {
        canID.map { String(format: "0x%03X", $0) }
    }

    /// 単発読取で送出されたエラーを表示用のローカライズキーへ変換します。
    ///
    /// 責務: 回復中・一時停止中・通信切断・コマンド拒否等の原因を明示エラーキーへ写像します。
    /// - Parameter error: 読取処理が送出したエラー。
    /// - Returns: ローカライズキー。
    static func failureKey(for error: any Error) -> String {
        switch error {
        case DiagnosticTroubleCodeReadError.acquisitionPaused:
            "telemetry.dtc.error.acquisition_paused"
        case DiagnosticTroubleCodeReadError.unavailable, OBDPIDTelemetryError.unavailable:
            "telemetry.dtc.error.unavailable"
        case OBDPIDTelemetryError.connectionLost:
            "telemetry.dtc.error.connection_lost"
        case OBDPIDTelemetryError.noVehicleResponse:
            "telemetry.dtc.error.no_vehicle_response"
        case OBDPIDTelemetryError.commandRejected:
            "telemetry.dtc.error.command_rejected"
        case OBDPIDTelemetryError.malformedResponse:
            "telemetry.dtc.error.malformed_response"
        default:
            "telemetry.dtc.error.scan_failed"
        }
    }

    /// 1 サービス分の読取結果をサービス状態行へ変換します。
    ///
    /// 責務: `DiagnosticServiceReadOutcome` の各ケースに対応する文言キー・引数・トーンを決定します。
    private static func makeServiceOutcomeRow(
        kind: DiagnosticTroubleCodeKind,
        outcome: DiagnosticServiceReadOutcome
    ) -> ServiceOutcomeRow {
        let base = (
            kind: kind,
            number: kind.commandText,
            titleKey: kindTitleKey(for: kind)
        )
        switch outcome {
        case let .responded(codes, partialFailures):
            return makeRespondedRow(base: base, codes: codes, partialFailures: partialFailures)
        case .noData:
            return ServiceOutcomeRow(
                kind: base.kind, serviceNumberText: base.number, kindTitleKey: base.titleKey,
                statusKey: "telemetry.dtc.service.no_data", statusArgumentText: nil,
                codeCount: 0, partialFailureCount: 0, tone: .muted
            )
        case let .negativeResponse(nrc):
            return ServiceOutcomeRow(
                kind: base.kind, serviceNumberText: base.number, kindTitleKey: base.titleKey,
                statusKey: "telemetry.dtc.service.negative_response %@", statusArgumentText: formatHexByte(nrc.rawByte),
                codeCount: 0, partialFailureCount: 0, tone: .warning
            )
        case .rejected, .timedOut, .malformed, .transportFailure, .unsupported:
            let mapped = nonRespondedStatus(for: outcome)
            return ServiceOutcomeRow(
                kind: base.kind, serviceNumberText: base.number, kindTitleKey: base.titleKey,
                statusKey: mapped.key, statusArgumentText: nil,
                codeCount: 0, partialFailureCount: 0, tone: mapped.tone
            )
        }
    }

    /// 正応答（部分失敗混在含む）に対応するサービス状態行を構築します。
    ///
    /// 責務: 検出件数と部分 ECU 失敗の有無に応じて文言キーとトーンを決定します。
    private static func makeRespondedRow(
        base: (kind: DiagnosticTroubleCodeKind, number: String, titleKey: String),
        codes: [DiagnosticTroubleCode],
        partialFailures: [DiagnosticECUFailure]
    ) -> ServiceOutcomeRow {
        let statusKey: String
        let serviceTone: ServiceTone
        if !codes.isEmpty {
            statusKey = "telemetry.dtc.service.detected_count %lld"
            serviceTone = partialFailures.isEmpty ? .detected(tone(for: base.kind)) : .warning
        } else if !partialFailures.isEmpty {
            statusKey = "telemetry.dtc.service.partial_failure_no_codes"
            serviceTone = .warning
        } else {
            statusKey = "telemetry.dtc.service.confirmed_zero"
            serviceTone = .confirmedZero
        }
        return ServiceOutcomeRow(
            kind: base.kind,
            serviceNumberText: base.number,
            kindTitleKey: base.titleKey,
            statusKey: statusKey,
            statusArgumentText: nil,
            codeCount: codes.count,
            partialFailureCount: partialFailures.count,
            tone: serviceTone
        )
    }

    /// 正応答・`NO DATA`・負応答以外のサービス状態に対するキーとトーンを返します。
    ///
    /// 責務: 拒否・タイムアウト・形式不正・通信障害・非対応を一意な状態表現へ変換します。
    private static func nonRespondedStatus(
        for outcome: DiagnosticServiceReadOutcome
    ) -> (key: String, tone: ServiceTone) {
        switch outcome {
        case .rejected:
            ("telemetry.dtc.service.rejected", .warning)
        case .timedOut:
            ("telemetry.dtc.service.timed_out", .warning)
        case .malformed:
            ("telemetry.dtc.service.malformed", .warning)
        case .transportFailure:
            ("telemetry.dtc.service.transport_failure", .warning)
        case .unsupported:
            ("telemetry.dtc.service.unsupported", .muted)
        case .responded, .noData, .negativeResponse:
            ("telemetry.dtc.service.unsupported", .muted)
        }
    }

    /// 1 バイト値を `"0x11"` 形式の大文字 16 進表記へ整形します。
    ///
    /// 責務: UDS 否定応答コード（NRC）等の表示を統一します。
    private static func formatHexByte(_ byte: UInt8) -> String {
        String(format: "0x%02X", byte)
    }
}
