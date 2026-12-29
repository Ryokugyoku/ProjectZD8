import Foundation
import ZD8Domain

/// 実走行に近い相関を持つ決定的なデモPID応答を生成します。
@MainActor
final class DemoOBDPIDTelemetryAdapter: OBDPIDTelemetryPort, OBDDiagnosticTroubleCodePort {
    /// 連続する観測値を進行させる更新番号です。
    private var tick: UInt64 = 0

    /// 空のデモ走行状態を生成します。
    ///
    /// 責務: デモPID応答の更新番号を初期値へ設定します。
    init() {}

    /// 指定PID群へ物理通信なしの応答バイトを返します。
    ///
    /// 責務: 1回のデモ読取要求を相関した走行状態の未加工PIDバイトへ変換します。
    /// - Parameters:
    ///   - requests: PID定義DBから選ばれたService/PID要求。
    ///   - endpoint: デモOBD接続終端。
    /// - Returns: 要求ごとの決定的な未加工応答バイト。
    /// - Throws: デモ以外の終端では `OBDPIDTelemetryError.unavailable`。
    func read(
        _ requests: [OBDPIDRequest],
        using endpoint: OBDConnectionEndpoint
    ) async throws -> [OBDPIDRequest: [UInt8]] {
        guard DemoOBDAdapter.matches(endpoint) else { throw OBDPIDTelemetryError.unavailable }
        tick &+= 1
        let phase = Double(tick % 160) / 160.0
        let speed = UInt8(clamping: Int((sin(phase * .pi) * 92).rounded()))
        let rpm = max(760, Int(speed) * 38 + 820 + Int(tick % 9) * 12)
        let coolant = min(92, 72 + Int(tick / 12))
        var values: [OBDPIDRequest: [UInt8]] = [:]
        for request in requests where request.service == 0x01 {
            guard request.pid <= UInt16(UInt8.max) else { continue }
            values[request] = responseBytes(pid: UInt8(request.pid), speed: speed, rpm: rpm, coolant: coolant)
        }
        return values
    }

    /// 車種専用（Service 22 等）の拡張PID要求群へ要求単位の構造化デモ観測を返します。
    ///
    /// 責務: `ZD8OBDPIDSeed` の実車ヘッダー定義と一致する検証済み5項目および代表的 `experimental` 候補へ決定的なバイト列を返し、
    /// 未定義・ヘッダー不一致候補には `.noData` を返します。
    /// - Parameters:
    ///   - definitions: 送信対象の車種専用PID定義一覧。
    ///   - endpoint: デモOBD接続終端。
    /// - Returns: 定義順の要求単位Transport観測列。
    /// - Throws: デモ以外の終端では `OBDPIDTelemetryError.unavailable`。
    func readVehicleSpecificObservations(
        _ definitions: [OBDPIDDefinition],
        using endpoint: OBDConnectionEndpoint
    ) async throws -> [OBDPIDSpecificTransportObservation] {
        guard DemoOBDAdapter.matches(endpoint) else { throw OBDPIDTelemetryError.unavailable }
        tick &+= 1
        let phase = Double(tick % 160) / 160.0
        let speed = UInt8(clamping: Int((sin(phase * .pi) * 92).rounded()))
        return definitions.map { definition in
            let outcome: OBDPIDSpecificTransportOutcome = if let bytes = vehicleSpecificBytes(
                for: definition,
                phase: phase,
                speed: speed
            ) {
                .responded(bytes)
            } else {
                .noData
            }
            return OBDPIDSpecificTransportObservation(request: definition.request, outcome: outcome)
        }
    }

    /// 車種専用（Service 22 等）の拡張PID要求群へ正応答データバイト辞書を返します。
    ///
    /// 責務: `readVehicleSpecificObservations` の結果から `.responded` のみを抽出して辞書化します。
    /// - Parameters:
    ///   - definitions: 送信対象の車種専用PID定義一覧。
    ///   - endpoint: デモOBD接続終端。
    /// - Returns: 応答が確認できた要求ごとの未加工応答バイト。
    /// - Throws: デモ以外の終端では `OBDPIDTelemetryError.unavailable`。
    func readVehicleSpecific(
        _ definitions: [OBDPIDDefinition],
        using endpoint: OBDConnectionEndpoint
    ) async throws -> [OBDPIDRequest: [UInt8]] {
        let observations = try await readVehicleSpecificObservations(definitions, using: endpoint)
        var result: [OBDPIDRequest: [UInt8]] = [:]
        for observation in observations {
            if case let .responded(bytes) = observation.outcome {
                result[observation.request] = bytes
            }
        }
        return result
    }

    /// デモ終端向けに決定的なサンプル DTC（03 / 07 / 0A）と Service 02 生バイトを返します。
    ///
    /// 責務: 物理通信なしで確定・保留・永続・メーカー固有 DTC および数値化前のフリーズフレーム生データを返します。
    /// - Parameter endpoint: デモ OBD 接続終端。
    /// - Returns: サンプル故障コードと生フリーズフレームを含むスナップショット。
    /// - Throws: デモ以外の終端では `OBDPIDTelemetryError.unavailable`。
    func readDiagnosticRawSnapshot(
        using endpoint: OBDConnectionEndpoint
    ) async throws -> DiagnosticTroubleCodeRawSnapshot {
        guard DemoOBDAdapter.matches(endpoint) else { throw OBDPIDTelemetryError.unavailable }
        let confirmedCodes = Self.decodeDemoCodes([
            (high: 0x03, low: 0x01, kind: .confirmed),
            (high: 0x11, low: 0x23, kind: .confirmed)
        ])
        let pendingCodes = Self.decodeDemoCodes([
            (high: 0x04, low: 0x20, kind: .pending)
        ])
        let permanentCodes = Self.decodeDemoCodes([
            (high: 0xC1, low: 0x00, kind: .permanent)
        ])
        let outcomes: [DiagnosticTroubleCodeKind: DiagnosticServiceReadOutcome] = [
            .confirmed: .responded(codes: confirmedCodes, partialFailures: []),
            .pending: .responded(codes: pendingCodes, partialFailures: []),
            .permanent: .responded(codes: permanentCodes, partialFailures: [])
        ]
        return DiagnosticTroubleCodeRawSnapshot(
            scannedAt: Date(),
            protocolLabel: "CAN (A6)",
            serviceOutcomes: outcomes,
            codes: confirmedCodes + pendingCodes + permanentCodes,
            rawFreezeFrame: Self.demoFreezeFrameRawSnapshot()
        )
    }

    /// デモ用 2 バイト定義を SAE J2012 故障コード一覧へデコードします。
    ///
    /// 責務: 標準汎用およびメーカー固有のサンプルバイト列を `0x7E8` 由来コードとして生成します。
    nonisolated private static func decodeDemoCodes(
        _ pairs: [(high: UInt8, low: UInt8, kind: DiagnosticTroubleCodeKind)]
    ) -> [DiagnosticTroubleCode] {
        pairs.compactMap { pair in
            DiagnosticTroubleCodeDecoderPolicy.decode(
                highByte: pair.high,
                lowByte: pair.low,
                kind: pair.kind,
                ecuCanID: 0x7E8
            )
        }
    }

    /// デモ用 Service 02（フレーム 0）の決定的な生バイトスナップショットを生成します。
    ///
    /// 責務: `defaultFreezeFramePIDs` に対応した標準 OBD-II 定義式準拠の生バイト列を返します。
    nonisolated private static func demoFreezeFrameRawSnapshot() -> FreezeFrameRawSnapshot {
        let payloadsByPID: [UInt8: [UInt8]] = [
            0x04: [122],
            0x05: [126],
            0x06: [131],
            0x07: [126],
            0x0B: [68],
            0x0C: twoBytes(2_450 * 4),
            0x0D: [54],
            0x0E: [157],
            0x0F: [72],
            0x11: [61]
        ]
        let entries = ELM327DiagnosticCommand.defaultFreezeFramePIDs.map { pid in
            let status: FreezeFrameRawPIDStatus = payloadsByPID[pid].map { .rawPayload($0) } ?? .noData
            return FreezeFrameRawReading(pid: pid, status: status)
        }
        return FreezeFrameRawSnapshot(
            frameNumber: ELM327DiagnosticCommand.defaultFreezeFrameNumber,
            triggerDTCCode: "P0301",
            entries: entries,
            timedOutBudgetExceeded: false,
            hadTransportError: false
        )
    }

    /// 1件の車種専用PID定義が実車検証ヘッダーと一致する場合に合成応答バイトを返します。
    ///
    /// 責務: Service 22 の送信ヘッダー・応答ヘッダー整合を検査し、検証済み5項目と代表実験候補へ決定的バイト列を割り当てます。
    private func vehicleSpecificBytes(
        for definition: OBDPIDDefinition,
        phase: Double,
        speed: UInt8
    ) -> [UInt8]? {
        guard definition.service == 0x22,
              let spec = Self.vehicleSpecificSpecs[definition.pid],
              definition.header == spec.header,
              definition.responseHeader == nil || definition.responseHeader == spec.responseHeader else {
            return nil
        }
        return dynamicVehicleSpecificBytes(pid: definition.pid, phase: phase, speed: speed)
            ?? spec.fixedBytes
    }

    /// 走行状態（位相・車速・更新番号）に応じて変化する車種専用PIDの合成バイト列を生成します。
    ///
    /// 責務: ステアリング角・AT油温・ブレーキスイッチ・オドメータ・タービン回転・車輪速を決定的に符号化します。
    private func dynamicVehicleSpecificBytes(pid: UInt16, phase: Double, speed: UInt8) -> [UInt8]? {
        switch pid {
        case 0x1029:
            let degrees = Int16(clamping: Int((sin(phase * 2.0 * .pi) * 180.0).rounded()))
            let pattern = UInt16(bitPattern: degrees)
            return [UInt8(pattern >> 8), UInt8(pattern & 0xFF)]
        case 0x10D2:
            let tempCelsius = min(95, 65 + Int(tick / 15))
            return [UInt8(clamping: tempCelsius + 40)]
        case 0x1233:
            return [tick % 10 < 2 ? 0x01 : 0x00]
        case 0x10E5:
            return Self.twoBytes(6_173 + Int(tick / 20))
        case 0x1298:
            return Self.twoBytes(max(700, Int(speed) * 35 + 780))
        case 0x1024, 0x1025:
            return Self.twoBytes(Int(speed) * 100)
        default:
            return nil
        }
    }

    /// 車種専用デモ応答の正規ヘッダー・応答ヘッダー・固定実験バイト仕様です。
    private struct VehicleSpecificDemoSpec {
        let header: UInt16
        let responseHeader: UInt16
        let fixedBytes: [UInt8]?
    }

    /// `ZD8OBDPIDSeed` の実車検証ヘッダー定義と一致するデモ応答仕様表です。
    private static let vehicleSpecificSpecs: [UInt16: VehicleSpecificDemoSpec] = [
        // 検証済み5項目
        0x1029: VehicleSpecificDemoSpec(header: 0x7B0, responseHeader: 0x7B8, fixedBytes: nil),
        0x10D2: VehicleSpecificDemoSpec(header: 0x7A3, responseHeader: 0x7AB, fixedBytes: nil),
        0x1233: VehicleSpecificDemoSpec(header: 0x7A2, responseHeader: 0x7AA, fixedBytes: nil),
        0x10E5: VehicleSpecificDemoSpec(header: 0x7A2, responseHeader: 0x7AA, fixedBytes: nil),
        0x1298: VehicleSpecificDemoSpec(header: 0x7A2, responseHeader: 0x7AA, fixedBytes: nil),
        // 代表的 experimental 候補（1/2/4/6バイトおよび各ECU網羅）
        0x10CB: VehicleSpecificDemoSpec(header: 0x7A3, responseHeader: 0x7AB, fixedBytes: [0x2A]),
        0x1024: VehicleSpecificDemoSpec(header: 0x7B0, responseHeader: 0x7B8, fixedBytes: nil),
        0x1025: VehicleSpecificDemoSpec(header: 0x7B0, responseHeader: 0x7B8, fixedBytes: nil),
        0x10B4: VehicleSpecificDemoSpec(header: 0x7A2, responseHeader: 0x7AA, fixedBytes: [0x14]),
        0x1322: VehicleSpecificDemoSpec(header: 0x7A2, responseHeader: 0x7AA, fixedBytes: [0x00, 0x0A, 0x1F, 0x3C]),
        0x101E: VehicleSpecificDemoSpec(header: 0x7A2, responseHeader: 0x7AA, fixedBytes: [0x0A, 0x1F, 0x2B, 0x3C, 0x4D, 0x5E])
    ]

    /// デモ走行状態を指定PIDの正常域バイトへ符号化します。
    ///
    /// 責務: 1件の主要Service 01 PIDを決定的な合成応答バイトへ変換します。
    /// - Parameters:
    ///   - pid: 応答するService 01 PID番号。
    ///   - speed: 現在の合成車速。
    ///   - rpm: 現在の合成エンジン回転数。
    ///   - coolant: 現在の合成冷却水温。
    /// - Returns: 登録済み主要PIDでは正常域の応答バイト、未登録PIDでは `nil`。
    private func responseBytes(pid: UInt8, speed: UInt8, rpm: Int, coolant: Int) -> [UInt8]? {
        if pid % 0x20 == 0 { return supportedPIDBitmap(base: pid) }
        if let offset = Self.speedOffsetResponses[pid] { return [UInt8(clamping: offset + Int(speed))] }
        return stateResponseBytes(pid: pid, speed: speed, rpm: rpm, coolant: coolant)
            ?? Self.fixedResponses[pid]
    }

    /// 車速・回転数・水温・更新番号に連動するPIDの応答バイトを生成します。
    ///
    /// 責務: 単純な車速加算では表せない合成走行状態依存PIDだけを応答バイトへ符号化します。
    /// - Parameters:
    ///   - pid: 応答するService 01 PID番号。
    ///   - speed: 現在の合成車速。
    ///   - rpm: 現在の合成エンジン回転数。
    ///   - coolant: 現在の合成冷却水温。
    /// - Returns: 状態連動PIDでは応答バイト、それ以外では `nil`。
    private func stateResponseBytes(pid: UInt8, speed: UInt8, rpm: Int, coolant: Int) -> [UInt8]? {
        switch pid {
        case 0x05: [UInt8(clamping: coolant + 40)]
        case 0x0C: Self.twoBytes(rpm * 4)
        case 0x0D: [speed]
        case 0x10: Self.twoBytes(1_200 + Int(speed) * 18)
        case 0x1F: Self.twoBytes(Int(tick % 3_600))
        case 0x43: Self.twoBytes(64 + Int(speed) * 2)
        case 0xA6: Self.fourBytes(123_456 + tick / 10)
        default: nil
        }
    }

    /// 合成車速へ固定オフセットを加えた1バイトを返すPIDとそのオフセットです。
    private static let speedOffsetResponses: [UInt8: Int] = [
        0x04: 55, 0x11: 42,
        0x45: 40, 0x47: 40, 0x48: 40,
        0x49: 35, 0x4A: 35, 0x4B: 35, 0x4C: 35
    ]

    /// 走行状態に依存せず常に同じ正常域バイトを返すPIDの応答表です。
    private static let fixedResponses: [UInt8: [UInt8]] = {
        var table: [UInt8: [UInt8]] = [
            0x0A: [100], 0x0B: [42], 0x0E: [148], 0x0F: [70],
            0x21: [0, 0], 0x22: twoBytes(3_797), 0x23: twoBytes(400),
            0x2C: [77], 0x2D: [128], 0x2E: [38], 0x2F: [166], 0x30: [2],
            0x31: twoBytes(120), 0x32: [0x80, 0x00], 0x33: [100],
            0x42: twoBytes(14_200), 0x44: [0x80, 0x00], 0x46: [65],
            0x4D: [0, 0], 0x4E: [0, 0], 0x50: [20], 0x52: [128],
            0x53: [0x27, 0x10], 0x54: [0x7F, 0xFF], 0x59: [0x01, 0x90],
            0x5A: [128], 0x5B: [128], 0x5C: [120], 0x5D: [0x6E, 0x00], 0x5E: [0x00, 0xC8],
            0x61: [125], 0x62: [125], 0x63: [0x01, 0x90], 0x7C: [0x11, 0x30],
            0x8D: [128], 0x8E: [125], 0xA2: [0x01, 0x00],
            0xA4: [0x00, 0x00, 0x03, 0xE8], 0xA5: [0x00, 0x80]
        ]
        let rangeResponses: [(pids: ClosedRange<UInt8>, bytes: [UInt8])] = [
            (0x06...0x09, [128]),
            (0x14...0x1B, [140, 128]),
            (0x24...0x2B, [0x80, 0x00, 0x00, 0x00]),
            (0x34...0x3B, [0x80, 0x00, 0x00, 0x00]),
            (0x3C...0x3F, twoBytes(4_900))
        ]
        for range in rangeResponses {
            for pid in range.pids { table[pid] = range.bytes }
        }
        return table
    }()

    /// デモが数値化して返せるPIDをService 01対応ビットマップへ符号化します。
    ///
    /// 責務: 1件の0x20刻み範囲先頭を4バイトの対応PIDビットマップへ変換します。
    /// - Parameter base: 00、20、40以降の範囲先頭PID。
    /// - Returns: 範囲内の数値化可能PIDと後続範囲有無を示す4バイト。
    private func supportedPIDBitmap(base: UInt8) -> [UInt8] {
        let supported = Set(StandardOBDPIDSeed.definitions.filter(\.isDecodable).map(\.pid))
        var bytes = [UInt8](repeating: 0, count: 4)
        for offset in 1...32 {
            let value = Int(base) + offset
            let hasPID = value <= 0xFF && supported.contains(UInt16(value))
            let hasLaterRange = offset == 32 && supported.contains { Int($0) > Int(base) + 32 }
            guard hasPID || hasLaterRange else { continue }
            let zeroBased = offset - 1
            bytes[zeroBased / 8] |= 0x80 >> UInt8(zeroBased % 8)
        }
        return bytes
    }

    /// 非負整数を上位バイト優先の2バイトへ符号化します。
    ///
    /// 責務: 1件のデモ用整数をUInt16範囲へ制限した未加工バイトへ変換します。
    /// - Parameter value: 符号化する非負整数。
    /// - Returns: 上位、下位の順に並ぶ2バイト。
    nonisolated private static func twoBytes(_ value: Int) -> [UInt8] {
        let encoded = UInt16(clamping: value)
        return [UInt8(encoded >> 8), UInt8(encoded & 0xFF)]
    }

    /// 非負整数を上位バイト優先の4バイトへ符号化します。
    ///
    /// 責務: 1件のデモ用累積値をUInt32範囲へ制限した未加工バイトへ変換します。
    /// - Parameter value: 符号化する非負整数。
    /// - Returns: 上位から下位の順に並ぶ4バイト。
    nonisolated private static func fourBytes(_ value: UInt64) -> [UInt8] {
        let encoded = UInt32(clamping: value)
        return [
            UInt8(encoded >> 24),
            UInt8((encoded >> 16) & 0xFF),
            UInt8((encoded >> 8) & 0xFF),
            UInt8(encoded & 0xFF)
        ]
    }
}
