import CloudKit
import Foundation
import ZD8Domain

/// CloudKit へ転送する走行環境スナップショットの JSON ペイロード表現および `CKRecord` 変換定義です。
///
/// 1 セッションの走行環境は 1 件の `ConnectionSessionDrivingEnvironment` レコードとして保存し、
/// JSON 本体（`CKAsset`）の SHA-256 ダイジェストを `manifestDigest` へ格納して取得時に検証します。
nonisolated struct DrivingEnvironmentSnapshotPayload: Codable, Equatable, Sendable {
    /// この版のアプリが書き出し、読み取れるペイロード形式の版です。
    static let currentFormatVersion: Int64 = 1
    /// CloudKit レコード種別名です。
    static let recordType = "ConnectionSessionDrivingEnvironment"
    /// 所有アカウントの SHA-256 fingerprint フィールド名です（Queryable）。
    static let accountFingerprintKey: CKRecord.FieldKey = "accountFingerprint"
    /// セッションの小文字 UUID フィールド名です。
    static let sessionIDKey: CKRecord.FieldKey = "sessionID"
    /// ペイロード形式版のフィールド名です。
    static let payloadFormatVersionKey: CKRecord.FieldKey = "payloadFormatVersion"
    /// `payloadAsset` バイト列の SHA-256 小文字 16 進ダイジェストフィールド名です。
    static let manifestDigestKey: CKRecord.FieldKey = "manifestDigest"
    /// 気象取得日時のフィールド名です。
    static let fetchedAtKey: CKRecord.FieldKey = "fetchedAt"
    /// JSON ペイロードの `CKAsset` フィールド名です。
    static let payloadAssetKey: CKRecord.FieldKey = "payloadAsset"

    /// 形式の版番号です。
    let formatVersion: Int64
    /// 所有セッションの小文字 UUID 文字列です。
    let sessionID: String
    /// 所有アカウントの SHA-256 fingerprint（小文字 16 進）です。
    let accountFingerprint: String
    /// 気象取得時刻（Unix epoch からのマイクロ秒）です。
    let fetchedAtMicroseconds: Int64
    /// 適用したサンプリング戦略の `rawValue` です。
    let samplingStrategy: String
    /// セッション総移動距離（m）です。
    let totalDistanceMeters: Double
    /// サンプリング地点ごとの気象観測サンプル一覧です。
    let samples: [Sample]

    /// JSON 符号化・復号キーです。
    private enum CodingKeys: String, CodingKey {
        case formatVersion
        case sessionID
        case accountFingerprint
        case fetchedAtMicroseconds
        case samplingStrategy
        case totalDistanceMeters
        case samples
    }

    /// ペイロード形式版のみを先に判定するための最小ヘッダです。
    private struct FormatHeader: Decodable {
        /// 形式の版番号です。
        let formatVersion: Int64
    }

    /// 1 サンプリング地点の気象・風向投影データの JSON 符号化表現です。
    struct Sample: Codable, Equatable, Sendable {
        /// 0 始まりのサンプリング連番です。
        let sequence: Int
        /// 緯度（度）です。
        let latitude: Double
        /// 経度（度）です。
        let longitude: Double
        /// 観測時刻（Unix epoch からのマイクロ秒）です。
        let observedAtMicroseconds: Int64
        /// 走行開始地点からの累積移動距離（m）です。
        let distanceFromStartMeters: Double
        /// 進行方位（度）です。
        let headingDegrees: Double?
        /// WeatherKit 外気温（°C）です。
        let temperatureCelsius: Double?
        /// 相対湿度（0...1）です。
        let humidityRatio: Double?
        /// 気圧（hPa）です。
        let pressureHectopascals: Double?
        /// 降水強度（mm/h）です。
        let precipitationIntensityMillimetersPerHour: Double?
        /// 風速（m/s）です。
        let windSpeedMetersPerSecond: Double?
        /// 風向（度）です。
        let windDirectionDegrees: Double?
        /// 天気状態識別子です。
        let conditionCode: String?
        /// SF Symbols 名です。
        let symbolName: String?
        /// 風向投影結果です。
        let windProjection: WindProjection?

        /// JSON 符号化・復号キーです。
        private enum CodingKeys: String, CodingKey {
            case sequence
            case latitude
            case longitude
            case observedAtMicroseconds
            case distanceFromStartMeters
            case headingDegrees
            case temperatureCelsius
            case humidityRatio
            case pressureHectopascals
            case precipitationIntensityMillimetersPerHour
            case windSpeedMetersPerSecond
            case windDirectionDegrees
            case conditionCode
            case symbolName
            case windProjection
        }
    }

    /// 風向投影結果の JSON 符号化表現です。
    struct WindProjection: Codable, Equatable, Sendable {
        /// 向かい風成分（m/s）です。
        let headwindMetersPerSecond: Double
        /// 符号付き横風成分（m/s）です。
        let crosswindMetersPerSecond: Double
        /// 進行方位と風向の絶対角度差（度）です。
        let relativeAngleDegrees: Double

        /// JSON 符号化・復号キーです。
        private enum CodingKeys: String, CodingKey {
            case headwindMetersPerSecond
            case crosswindMetersPerSecond
            case relativeAngleDegrees
        }
    }

    /// 検証済みのレコードから取り出した Asset 場所とダイジェストの組です。
    struct ValidatedAsset: Equatable, Sendable {
        /// レコードに記載された `payloadAsset` の SHA-256 ダイジェストです。
        let manifestDigest: String
        /// ローカルへダウンロードされた Asset ファイルの場所です。
        let assetURL: URL
    }

    /// セッション ID とアカウント fingerprint から決まる安定した CloudKit レコード ID を返します。
    ///
    /// 責務: `driving-environment-<fingerprint>-<小文字セッションUUID>` 形式の `CKRecord.ID` を生成します。
    /// - Parameters:
    ///   - sessionID: 対象の接続セッション識別子。
    ///   - accountFingerprint: 所有アカウントの SHA-256 fingerprint。
    /// - Returns: 再送時も同じ対象を指す一意なレコード ID。
    static func recordID(sessionID: ConnectionSessionID, accountFingerprint: String) -> CKRecord.ID {
        CKRecord.ID(recordName: "driving-environment-\(accountFingerprint)-\(sessionID.rawValue.uuidString.lowercased())")
    }

    /// 保存用の `CKRecord` を全フィールド付きで新規生成します。
    ///
    /// 責務: `ConnectionSessionDrivingEnvironment` の 6 フィールドをすべて設定した保存レコードを組み立てます。
    /// - Parameters:
    ///   - sessionID: 対象の接続セッション識別子。
    ///   - accountFingerprint: 所有アカウントの SHA-256 fingerprint。
    ///   - manifestDigest: `assetURL` の内容に対する SHA-256 小文字 16 進文字列。
    ///   - fetchedAt: 気象データ取得時刻。
    ///   - assetURL: JSON ペイロードを書き出した一時ファイルの場所。
    /// - Returns: 全フィールドが設定された新しい `CKRecord`。
    static func makeRecord(
        sessionID: ConnectionSessionID,
        accountFingerprint: String,
        manifestDigest: String,
        fetchedAt: Date,
        assetURL: URL
    ) -> CKRecord {
        let record = CKRecord(
            recordType: recordType,
            recordID: recordID(sessionID: sessionID, accountFingerprint: accountFingerprint)
        )
        record[accountFingerprintKey] = accountFingerprint as CKRecordValue
        record[sessionIDKey] = sessionID.rawValue.uuidString.lowercased() as CKRecordValue
        record[payloadFormatVersionKey] = NSNumber(value: currentFormatVersion)
        record[manifestDigestKey] = manifestDigest as CKRecordValue
        record[fetchedAtKey] = fetchedAt as CKRecordValue
        record[payloadAssetKey] = CKAsset(fileURL: assetURL)
        return record
    }

    /// レコードが本種別かつ指定アカウント所有のものであるかを判定します。
    ///
    /// 責務: レコードタイプと `accountFingerprint` フィールドの一致を検証します。
    /// - Parameters:
    ///   - record: 判定対象の `CKRecord`。
    ///   - accountFingerprint: 期待するアカウントの SHA-256 fingerprint。
    /// - Returns: 所有条件を満たす場合は `true`。
    static func isOwnedRecord(_ record: CKRecord, accountFingerprint: String) -> Bool {
        record.recordType == recordType
            && record[accountFingerprintKey] as? String == accountFingerprint
    }

    /// 取得した `CKRecord` のメタデータと Asset 参照を検証し、`manifestDigest` と `assetURL` を取り出します。
    ///
    /// 責務: レコード種別・所有権・セッション一致・形式版・ダイジェスト形式・取得時刻・Asset 参照の妥当性を検証します。
    /// - Parameters:
    ///   - record: CloudKit から取得したレコード。
    ///   - expectedSessionID: 取得を要求したセッション識別子。
    ///   - expectedAccountFingerprint: 所有アカウントの SHA-256 fingerprint。
    /// - Returns: 検証済みの `manifestDigest` と `assetURL`。
    /// - Throws: 必須フィールド欠落・型不整合・所有不一致・版不整合の場合は `DrivingEnvironmentError.integrityConflict`。
    static func validatedAsset(
        from record: CKRecord,
        expectedSessionID: ConnectionSessionID,
        expectedAccountFingerprint: String
    ) throws -> ValidatedAsset {
        guard isOwnedRecord(record, accountFingerprint: expectedAccountFingerprint),
              let sessionText = record[sessionIDKey] as? String,
              UUID(uuidString: sessionText) == expectedSessionID.rawValue else {
            throw DrivingEnvironmentError.integrityConflict
        }
        try validateFormatVersion(of: record)
        guard let digest = record[manifestDigestKey] as? String,
              isSHA256Hex(digest),
              record[fetchedAtKey] is Date,
              let asset = record[payloadAssetKey] as? CKAsset,
              let assetURL = asset.fileURL else {
            throw DrivingEnvironmentError.integrityConflict
        }
        return ValidatedAsset(manifestDigest: digest, assetURL: assetURL)
    }

    /// 走行環境スナップショットを決定論的な JSON バイト列へ符号化します。
    ///
    /// 責務: 平文アカウント識別子を SHA-256 fingerprint へ置換し、キー順固定 JSON バイト列を生成します。
    /// - Parameters:
    ///   - snapshot: 符号化する走行環境スナップショット。
    ///   - accountFingerprint: 所有アカウントの SHA-256 fingerprint。
    /// - Returns: SHA-256 ダイジェスト算出に適した決定論的 JSON バイト列。
    /// - Throws: 時刻変換不可・アカウント fingerprint 不一致・JSON 符号化失敗のエラー。
    static func encode(_ snapshot: DrivingEnvironmentSnapshot, accountFingerprint: String) throws -> Data {
        guard accountFingerprint == CloudKitRecordDigest.accountFingerprint(for: snapshot.accountIdentifier) else {
            throw DrivingEnvironmentError.integrityConflict
        }
        let payload = DrivingEnvironmentSnapshotPayload(
            formatVersion: currentFormatVersion,
            sessionID: snapshot.sessionID.rawValue.uuidString.lowercased(),
            accountFingerprint: accountFingerprint,
            fetchedAtMicroseconds: try microseconds(for: snapshot.fetchedAt),
            samplingStrategy: snapshot.samplingStrategy.rawValue,
            totalDistanceMeters: snapshot.totalDistanceMeters,
            samples: try snapshot.samples.map(makeSamplePayload)
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(payload)
    }

    /// JSON バイト列を復号・検証し、Domain の `DrivingEnvironmentSnapshot` へ復元します。
    ///
    /// 責務: 形式版・セッション ID・アカウント fingerprint・サンプリング戦略・サンプル配列の不変条件をすべて検証します。
    /// - Parameters:
    ///   - data: Asset から読み込んだ JSON バイト列。
    ///   - expectedSessionID: 期待するセッション識別子。
    ///   - expectedAccountIdentifier: 復元後のスナップショットへ設定するアカウント識別子。
    ///   - expectedAccountFingerprint: 期待するアカウントの SHA-256 fingerprint。
    /// - Returns: 検証済みの `DrivingEnvironmentSnapshot`。
    /// - Throws: 復号失敗・形式版不一致・所有不一致・不変条件違反の場合は `DrivingEnvironmentError.integrityConflict`。
    static func decode(
        _ data: Data,
        expectedSessionID: ConnectionSessionID,
        expectedAccountIdentifier: String,
        expectedAccountFingerprint: String
    ) throws -> DrivingEnvironmentSnapshot {
        let header = try decodeJSON(FormatHeader.self, from: data)
        guard header.formatVersion == currentFormatVersion else {
            throw DrivingEnvironmentError.integrityConflict
        }
        let payload = try decodeJSON(DrivingEnvironmentSnapshotPayload.self, from: data)
        guard UUID(uuidString: payload.sessionID) == expectedSessionID.rawValue,
              payload.accountFingerprint == expectedAccountFingerprint,
              let strategy = DrivingEnvironmentSamplingStrategy(rawValue: payload.samplingStrategy) else {
            throw DrivingEnvironmentError.integrityConflict
        }
        let samples = try payload.samples.map(makeSample)
        guard let snapshot = DrivingEnvironmentSnapshot(
            sessionID: expectedSessionID,
            accountIdentifier: expectedAccountIdentifier,
            fetchedAt: ConnectionSessionMicrosecondTimestamp.date(fromMicroseconds: payload.fetchedAtMicroseconds),
            samplingStrategy: strategy,
            totalDistanceMeters: payload.totalDistanceMeters,
            samples: samples
        ) else {
            throw DrivingEnvironmentError.integrityConflict
        }
        return snapshot
    }

    /// Domain サンプルを JSON ペイロード表現へ変換します。
    ///
    /// 責務: 観測時刻をマイクロ秒整数へ変換し、座標・気象値・風向投影をペイロード構造体へ写像します。
    /// - Parameter sample: 変換元の環境サンプル。
    /// - Returns: JSON 符号化可能なサンプル表現。
    /// - Throws: 時刻変換に失敗した場合は `DrivingEnvironmentError.integrityConflict`。
    private static func makeSamplePayload(_ sample: DrivingEnvironmentSample) throws -> Sample {
        Sample(
            sequence: sample.sequence,
            latitude: sample.coordinate.latitude,
            longitude: sample.coordinate.longitude,
            observedAtMicroseconds: try microseconds(for: sample.observedAt),
            distanceFromStartMeters: sample.distanceFromStartMeters,
            headingDegrees: sample.headingDegrees,
            temperatureCelsius: sample.temperatureCelsius,
            humidityRatio: sample.humidityRatio,
            pressureHectopascals: sample.pressureHectopascals,
            precipitationIntensityMillimetersPerHour: sample.precipitationIntensityMillimetersPerHour,
            windSpeedMetersPerSecond: sample.windSpeedMetersPerSecond,
            windDirectionDegrees: sample.windDirectionDegrees,
            conditionCode: sample.conditionCode,
            symbolName: sample.symbolName,
            windProjection: sample.windProjection.map {
                WindProjection(
                    headwindMetersPerSecond: $0.headwindMetersPerSecond,
                    crosswindMetersPerSecond: $0.crosswindMetersPerSecond,
                    relativeAngleDegrees: $0.relativeAngleDegrees
                )
            }
        )
    }

    /// JSON ペイロードのサンプル表現を Domain エンティティへ復元します。
    ///
    /// 責務: 座標範囲と距離の有限性を検証した上で `DrivingEnvironmentSample` を組み立てます。
    /// - Parameter payload: 復号したサンプルペイロード。
    /// - Returns: 検証済みの `DrivingEnvironmentSample`。
    /// - Throws: 座標が範囲外、または距離が不正な場合は `DrivingEnvironmentError.integrityConflict`。
    private static func makeSample(_ payload: Sample) throws -> DrivingEnvironmentSample {
        guard let coordinate = GeoCoordinate(latitude: payload.latitude, longitude: payload.longitude),
              payload.distanceFromStartMeters.isFinite,
              payload.distanceFromStartMeters >= 0 else {
            throw DrivingEnvironmentError.integrityConflict
        }
        return DrivingEnvironmentSample(
            sequence: payload.sequence,
            coordinate: coordinate,
            observedAt: ConnectionSessionMicrosecondTimestamp.date(fromMicroseconds: payload.observedAtMicroseconds),
            distanceFromStartMeters: payload.distanceFromStartMeters,
            headingDegrees: payload.headingDegrees,
            temperatureCelsius: payload.temperatureCelsius,
            humidityRatio: payload.humidityRatio,
            pressureHectopascals: payload.pressureHectopascals,
            precipitationIntensityMillimetersPerHour: payload.precipitationIntensityMillimetersPerHour,
            windSpeedMetersPerSecond: payload.windSpeedMetersPerSecond,
            windDirectionDegrees: payload.windDirectionDegrees,
            conditionCode: payload.conditionCode,
            symbolName: payload.symbolName,
            windProjection: payload.windProjection.map {
                DrivingEnvironmentWindProjection(
                    headwindMetersPerSecond: $0.headwindMetersPerSecond,
                    crosswindMetersPerSecond: $0.crosswindMetersPerSecond,
                    relativeAngleDegrees: $0.relativeAngleDegrees
                )
            }
        )
    }

    /// 日時をマイクロ秒整数へ変換し、失敗時は `DrivingEnvironmentError.integrityConflict` へ変換します。
    ///
    /// 責務: タイムスタンプ変換エラーを走行環境ドメインの整合性エラーへ統一します。
    /// - Parameter date: 変換対象の日時。
    /// - Returns: Unix epoch からのマイクロ秒整数。
    /// - Throws: 表現範囲外・非有限日時の場合は `DrivingEnvironmentError.integrityConflict`。
    private static func microseconds(for date: Date) throws -> Int64 {
        do {
            return try ConnectionSessionMicrosecondTimestamp.microseconds(for: date)
        } catch {
            throw DrivingEnvironmentError.integrityConflict
        }
    }

    /// JSON バイト列を指定型へ復号し、失敗時は整合性エラーとします。
    ///
    /// 責務: 破損 JSON や構造不一致を `DrivingEnvironmentError.integrityConflict` として扱います。
    /// - Parameters:
    ///   - type: 復号先の型。
    ///   - data: JSON バイト列。
    /// - Returns: 復号した値。
    /// - Throws: 復号できない場合は `DrivingEnvironmentError.integrityConflict`。
    private static func decodeJSON<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw DrivingEnvironmentError.integrityConflict
        }
    }

    /// レコードの形式版が現行バージョンと一致するか検証します。
    ///
    /// 責務: 版番号フィールドの欠落・型違い・不一致を `DrivingEnvironmentError.integrityConflict` として拒否します。
    /// - Parameter record: 検証対象の `CKRecord`。
    /// - Throws: 版番号が一致しない場合は `DrivingEnvironmentError.integrityConflict`。
    private static func validateFormatVersion(of record: CKRecord) throws {
        guard let version = (record[payloadFormatVersionKey] as? NSNumber)?.int64Value,
              version == currentFormatVersion else {
            throw DrivingEnvironmentError.integrityConflict
        }
    }

    /// 文字列が小文字 16 進 64 文字の SHA-256 表現かを判定します。
    ///
    /// 責務: `manifestDigest` の文字列長と文字種（`0-9`, `a-f`）を検証します。
    /// - Parameter text: 判定対象の文字列。
    /// - Returns: 形式どおりの SHA-256 文字列であれば `true`。
    private static func isSHA256Hex(_ text: String) -> Bool {
        text.utf8.count == 64 && text.utf8.allSatisfy { (0x30...0x39).contains($0) || (0x61...0x66).contains($0) }
    }
}
