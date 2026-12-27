import Foundation
import ZD8Domain

/// 2026-12-23 ZD8実車一次検証に基づく車種専用読取りPID定義（出荷時スナップショット）を提供します。
enum ZD8OBDPIDSeed {
    /// 実測一次検証の出典URIです。
    private static let verificationSourceURI = "projectzd8://verification/zd8/2026-12-23"
    /// 旧非対応定義の出典URIです。
    private static let legacySourceURI = "projectzd8://requirements/zd8-pids/2026-07-23"

    /// 未校正実測候補を簡潔に宣言するための内部仕様です。
    private struct ExperimentalSpec {
        let pid: UInt16
        let header: UInt16
        let responseHeader: UInt16
        let byteCount: Int
        let tier: OBDPIDPollingTier
        let transmission: OBDPIDTransmissionFilter
        let category: OBDPIDCategory
        let revision: Int

        /// 未校正候補の仕様項目を生成します。
        ///
        /// 責務: 送信/受信ヘッダー、応答バイト数、更新頻度階層、表示分類、改訂番号を1件の仕様値へ固定します。
        init(
            _ pid: UInt16,
            header: UInt16 = 0x7A2,
            responseHeader: UInt16 = 0x7AA,
            bytes: Int,
            tier: OBDPIDPollingTier,
            transmission: OBDPIDTransmissionFilter = .any,
            category: OBDPIDCategory,
            revision: Int = 3
        ) {
            self.pid = pid
            self.header = header
            self.responseHeader = responseHeader
            byteCount = bytes
            self.tier = tier
            self.transmission = transmission
            self.category = category
            self.revision = revision
        }
    }

    /// 廃止済み旧定義2件、一次裏取り済み5件、および未校正実測正応答候補49件を統合した一覧です。
    static let definitions: [OBDPIDDefinition] =
        deprecatedDefinitions + verifiedDefinitions + experimentalSpecs.map(makeExperimentalDefinition)

    /// 実車検証で非対応が確認された旧21系定義（廃止フラグ付き）です。
    private static let deprecatedDefinitions: [OBDPIDDefinition] = [
        OBDPIDDefinition(
            service: 0x21,
            pid: 0x02,
            header: 0x7E0,
            vehicleModelCode: ZD8VehicleModelPolicy.modelCode,
            nameKey: "obd.pid.zd8.21.02.name",
            requiredByteCount: 4,
            formula: "(A * 16777216 + B * 65536 + C * 256 + D) / 10",
            unit: "km",
            minimumValue: 0,
            maximumValue: 429_496_729.5,
            isDeprecated: true,
            sourceURI: legacySourceURI,
            revision: 2,
            summaryKey: "obd.pid.zd8.21.02.summary",
            highValueKey: "obd.pid.help.unconfirmed.high",
            lowValueKey: "obd.pid.help.unconfirmed.low",
            correlationKey: legacyCorrelationKey("02")
        ),
        OBDPIDDefinition(
            service: 0x21,
            pid: 0x17,
            header: 0x7E1,
            vehicleModelCode: ZD8VehicleModelPolicy.modelCode,
            nameKey: "obd.pid.zd8.21.17.name",
            requiredByteCount: 1,
            formula: "A - 58",
            unit: "°C",
            minimumValue: -58,
            maximumValue: 197,
            isDeprecated: true,
            sourceURI: legacySourceURI,
            revision: 2,
            summaryKey: "obd.pid.zd8.21.17.summary",
            highValueKey: "obd.pid.zd8.21.17.high",
            lowValueKey: "obd.pid.zd8.21.17.low",
            correlationKey: legacyCorrelationKey("17")
        )
    ]

    /// 旧 21 系廃止定義向けの相関テキストキーを組み立てます。
    ///
    /// 責務: 指定した PID サフィックスに対応するローカライズ相関キーを生成します。
    private static func legacyCorrelationKey(_ pidSuffix: String) -> String {
        ["obd", "pid", "zd8", "21", pidSuffix, "correlation"].joined(separator: ".")
    }

    /// 操作・暖機・メーター照合で一次裏取り済みのService 22定義です。
    private static let verifiedDefinitions: [OBDPIDDefinition] = [
        verified(
            pid: 0x1029,
            header: 0x7B0,
            responseHeader: 0x7B8,
            canonicalMetricKey: "steering_angle",
            category: .drivingBehavior,
            requiredByteCount: 2,
            formula: "s16(A, B)",
            unit: "°",
            minimumValue: -720,
            maximumValue: 720,
            pollingTier: .high
        ),
        verified(
            pid: 0x1233,
            header: 0x7A2,
            responseHeader: 0x7AA,
            canonicalMetricKey: "brake_switch",
            category: .drivingBehavior,
            requiredByteCount: 1,
            formula: "bit(A, 0)",
            unit: "state",
            minimumValue: 0,
            maximumValue: 1,
            pollingTier: .high
        ),
        verified(
            pid: 0x10D2,
            header: 0x7A3,
            responseHeader: 0x7AB,
            canonicalMetricKey: "at_fluid_temperature",
            category: .thermalManagement,
            transmissionType: .at,
            requiredByteCount: 1,
            formula: "A - 40",
            unit: "°C",
            minimumValue: -40,
            maximumValue: 215,
            pollingTier: .low
        ),
        verified(
            pid: 0x10E5,
            header: 0x7A2,
            responseHeader: 0x7AA,
            canonicalMetricKey: "odometer",
            category: .electrical,
            requiredByteCount: 2,
            formula: "(A * 256 + B) * 2",
            unit: "km",
            minimumValue: 0,
            maximumValue: 131_070,
            pollingTier: .low
        ),
        verified(
            pid: 0x1298,
            header: 0x7A2,
            responseHeader: 0x7AA,
            canonicalMetricKey: "turbine_speed",
            category: .drivetrain,
            requiredByteCount: 2,
            formula: "A * 256 + B",
            unit: "rpm",
            minimumValue: 0,
            maximumValue: 65_535,
            pollingTier: .normal
        )
    ]

    /// 早期Rawバイト列収集対象とする未校正の実測正応答候補一覧です（標準PID重複除外済み）。
    private static let experimentalSpecs: [ExperimentalSpec] = [
        // AT / トランスミッション系
        ExperimentalSpec(0x10CB, header: 0x7A3, responseHeader: 0x7AB, bytes: 1, tier: .normal, transmission: .at, category: .drivetrain),
        ExperimentalSpec(0x1299, bytes: 1, tier: .normal, transmission: .at, category: .drivetrain),
        // シャシー / 4輪車輪速（案A: .drivingBehavior 統一 / revision: 4）
        ExperimentalSpec(0x1024, header: 0x7B0, responseHeader: 0x7B8, bytes: 2, tier: .high, category: .drivingBehavior, revision: 4),
        ExperimentalSpec(0x1025, header: 0x7B0, responseHeader: 0x7B8, bytes: 2, tier: .high, category: .drivingBehavior, revision: 4),
        ExperimentalSpec(0x1026, header: 0x7B0, responseHeader: 0x7B8, bytes: 2, tier: .high, category: .drivingBehavior, revision: 4),
        ExperimentalSpec(0x1027, header: 0x7B0, responseHeader: 0x7B8, bytes: 2, tier: .high, category: .drivingBehavior, revision: 4),
        // VVT / AVCS 系
        ExperimentalSpec(0x10B4, bytes: 1, tier: .normal, category: .engine),
        ExperimentalSpec(0x10B5, bytes: 1, tier: .normal, category: .engine),
        ExperimentalSpec(0x10EC, bytes: 1, tier: .normal, category: .engine),
        ExperimentalSpec(0x10ED, bytes: 1, tier: .normal, category: .engine),
        ExperimentalSpec(0x128F, bytes: 1, tier: .normal, category: .engine),
        ExperimentalSpec(0x1290, bytes: 1, tier: .normal, category: .engine),
        ExperimentalSpec(0x1291, bytes: 1, tier: .normal, category: .engine),
        ExperimentalSpec(0x1292, bytes: 1, tier: .normal, category: .engine),
        ExperimentalSpec(0x10B6, bytes: 1, tier: .normal, category: .engine),
        ExperimentalSpec(0x10B7, bytes: 1, tier: .normal, category: .engine),
        ExperimentalSpec(0x10EE, bytes: 1, tier: .normal, category: .engine),
        ExperimentalSpec(0x10EF, bytes: 1, tier: .normal, category: .engine),
        ExperimentalSpec(0x11BE, bytes: 1, tier: .low, category: .engine),
        ExperimentalSpec(0x11BF, bytes: 1, tier: .low, category: .engine),
        // 燃焼 / 失火 / ノック / 劣化学習系
        ExperimentalSpec(0x110B, bytes: 1, tier: .normal, category: .engine),
        ExperimentalSpec(0x110C, bytes: 1, tier: .normal, category: .engine),
        ExperimentalSpec(0x110D, bytes: 1, tier: .normal, category: .engine),
        ExperimentalSpec(0x110E, bytes: 1, tier: .normal, category: .engine),
        ExperimentalSpec(0x1314, bytes: 2, tier: .normal, category: .engine),
        ExperimentalSpec(0x1315, bytes: 2, tier: .normal, category: .engine),
        ExperimentalSpec(0x1316, bytes: 2, tier: .normal, category: .engine),
        ExperimentalSpec(0x1317, bytes: 2, tier: .normal, category: .engine),
        ExperimentalSpec(0x11D0, bytes: 1, tier: .normal, category: .engine),
        ExperimentalSpec(0x1121, bytes: 2, tier: .normal, category: .engine),
        ExperimentalSpec(0x1289, bytes: 2, tier: .normal, category: .engine),
        ExperimentalSpec(0x128A, bytes: 2, tier: .low, category: .engine),
        ExperimentalSpec(0x128B, bytes: 2, tier: .low, category: .engine),
        ExperimentalSpec(0x128C, bytes: 2, tier: .low, category: .engine),
        ExperimentalSpec(0x128D, bytes: 2, tier: .low, category: .engine),
        ExperimentalSpec(0x128E, bytes: 2, tier: .low, category: .engine),
        ExperimentalSpec(0x1295, bytes: 1, tier: .low, category: .engine),
        // バッテリー / 電源 / 冷却制御系
        ExperimentalSpec(0x1322, bytes: 4, tier: .low, category: .electrical),
        ExperimentalSpec(0x1323, bytes: 2, tier: .low, category: .electrical),
        ExperimentalSpec(0x1324, bytes: 2, tier: .low, category: .electrical),
        ExperimentalSpec(0x10B2, bytes: 1, tier: .low, category: .electrical),
        ExperimentalSpec(0x10AB, bytes: 1, tier: .low, category: .thermalManagement),
        // 車両管理 / 運転支援系
        ExperimentalSpec(0x10A5, bytes: 1, tier: .low, category: .electrical),
        ExperimentalSpec(0x101E, bytes: 6, tier: .low, category: .electrical),
        ExperimentalSpec(0x10E3, bytes: 1, tier: .low, category: .drivingBehavior),
        ExperimentalSpec(0x1231, bytes: 1, tier: .low, category: .drivingBehavior),
        ExperimentalSpec(0x1232, bytes: 1, tier: .low, category: .drivingBehavior),
        ExperimentalSpec(0x1234, bytes: 1, tier: .low, category: .drivingBehavior),
        ExperimentalSpec(0x124A, bytes: 1, tier: .low, category: .drivingBehavior)
    ]

    /// 一次裏取り済みService 22定義を生成します。
    ///
    /// 責務: 個別ヘルプキーと検証済みステータスを持つZD8専用定義を構築します。
    /// - Parameters:
    ///   - pid: UDS 2バイトDID番号。
    ///   - header: 送信先11bit CANヘッダー。
    ///   - responseHeader: 受信フィルタ用11bit CANヘッダー。
    ///   - canonicalMetricKey: 標準優先フォールバック用の共通指標キー。
    ///   - category: 5系統カテゴリの明示指定。
    ///   - transmissionType: 対象トランスミッション区分。
    ///   - requiredByteCount: 数式評価に必要なバイト数。
    ///   - formula: 制限付き数式。
    ///   - unit: 単位文字列。
    ///   - minimumValue: 許容最小値。
    ///   - maximumValue: 許容最大値。
    ///   - pollingTier: ポーリング頻度階層。
    /// - Returns: 検証済みのZD8専用 `OBDPIDDefinition`。
    private static func verified(
        pid: UInt16,
        header: UInt16,
        responseHeader: UInt16,
        canonicalMetricKey: String,
        category: OBDPIDCategory,
        transmissionType: OBDPIDTransmissionFilter = .any,
        requiredByteCount: Int,
        formula: String,
        unit: String,
        minimumValue: Double,
        maximumValue: Double,
        pollingTier: OBDPIDPollingTier
    ) -> OBDPIDDefinition {
        let hex = String(format: "%04X", pid)
        return OBDPIDDefinition(
            service: 0x22,
            pid: pid,
            header: header,
            responseHeader: responseHeader,
            vehicleModelCode: ZD8VehicleModelPolicy.modelCode,
            canonicalMetricKey: canonicalMetricKey,
            category: category,
            transmissionType: transmissionType,
            nameKey: "obd.pid.zd8.22.\(hex).name",
            requiredByteCount: requiredByteCount,
            formula: formula,
            unit: unit,
            minimumValue: minimumValue,
            maximumValue: maximumValue,
            priority: 10,
            pollingTier: pollingTier,
            verificationStatus: .verified,
            sourceURI: verificationSourceURI,
            revision: 3,
            summaryKey: "obd.pid.zd8.22.\(hex).summary",
            highValueKey: "obd.pid.zd8.22.\(hex).high",
            lowValueKey: "obd.pid.zd8.22.\(hex).low",
            correlationKey: "obd.pid.zd8.22.\(hex).correlation"
        )
    }

    /// 未校正の実測正応答候補から暫定生値式付きの実験定義を生成します。
    ///
    /// 責務: 実測バイト数を要求し全生バイト列をRawログへ記録できる `experimental` 定義を構築します。
    /// - Parameter spec: 未校正候補の仕様。
    /// - Returns: 暫定生値式と `unit: "raw"` を持つZD8専用 `OBDPIDDefinition`。
    private static func makeExperimentalDefinition(from spec: ExperimentalSpec) -> OBDPIDDefinition {
        let hex = String(format: "%04X", spec.pid)
        return OBDPIDDefinition(
            service: 0x22,
            pid: spec.pid,
            header: spec.header,
            responseHeader: spec.responseHeader,
            vehicleModelCode: ZD8VehicleModelPolicy.modelCode,
            category: spec.category,
            transmissionType: spec.transmission,
            nameKey: "obd.pid.zd8.22.\(hex).name",
            requiredByteCount: spec.byteCount,
            formula: provisionalRawFormula(forByteCount: spec.byteCount),
            unit: "raw",
            minimumValue: nil,
            maximumValue: nil,
            priority: 1,
            pollingTier: spec.tier,
            verificationStatus: .experimental,
            sourceURI: verificationSourceURI,
            revision: spec.revision
        )
    }

    /// 実測応答バイト長に応じた暫定生値デコード式を返します。
    ///
    /// 責務: DomainおよびDB制約を満たしつつ実測バイト長を保証する暫定数式を選択します。
    /// 6 バイト候補（例: `22 101E`）は表示数値評価では先頭 4 バイトのみ `u32(A, B, C, D)` でデコードし、
    /// 6 バイト全量は `connection_session_raw_logs.payload` へ欠損なく保存します。
    /// - Parameter byteCount: 実測で確認された応答バイト数。
    /// - Returns: 許可済み関数・変数のみを用いた暫定数式。
    private static func provisionalRawFormula(forByteCount byteCount: Int) -> String {
        switch byteCount {
        case 1:
            return "A"
        case 2:
            return "u16(A, B)"
        case 4, 6:
            return "u32(A, B, C, D)"
        default:
            return "A"
        }
    }

    /// ZD8専用定義を改訂後退なしで登録します。
    ///
    /// 責務: 現在バンドルするZD8専用PID定義を永続化します。
    /// - Parameter repository: 定義の保存先。
    /// - Throws: 定義を保存できない場合のリポジトリエラー。
    static func install(into repository: any OBDPIDDefinitionRepository) throws {
        try repository.upsertAll(definitions)
    }
}
