import CryptoKit
import Foundation
import ZD8Domain

/// 全体解析ハブおよび単一セッション解析の永続キャッシュ再利用可否と無効化キーを判定する純粋ポリシーです。
nonisolated enum AnalysisCacheReusePolicy {
    /// 永続キャッシュペイロードの現在のスキーマバージョンです。
    static let currentSchemaVersion: Int = 1

    /// 全体解析ハブのキャッシュ済み指紋が現在のセッション指紋に対して再利用可能かを判定します。
    ///
    /// 責務: 完全一致に加えて、3 日自動退避後（`.removed`）に `rawLocalState` 以外の全 12 指紋項目が一致する場合の安全な再利用を許可し、
    /// `.empty` 未記録キャッシュや未終了・定義変更・設定変更時の誤再利用を拒否します。
    /// - Parameters:
    ///   - cachedFingerprint: メモリまたは永続キャッシュに保持されている指紋。
    ///   - currentFingerprint: 最新セッションおよび補助データから算出した指紋。
    /// - Returns: キャッシュを再利用可能な場合は `true`。
    static func canReuseWorkspaceCache(
        cachedFingerprint: AnalysisSessionFingerprint,
        currentFingerprint: AnalysisSessionFingerprint
    ) -> Bool {
        if cachedFingerprint == currentFingerprint {
            return true
        }
        guard currentFingerprint.endedAt != nil,
              currentFingerprint.rawLocalState == .removed,
              cachedFingerprint.rawLocalState != .empty else {
            return false
        }
        return matchesIgnoringRawLocalState(cachedFingerprint, currentFingerprint)
    }

    /// 全体解析ハブの永続キャッシュへ保存対象とするセッションかを判定します。
    ///
    /// 責務: 進行中セッション（`endedAt == nil`）および未保持・退避済みセッションを除外し、
    /// デコード済みの終了済み `.available` セッションのみを永続化対象とします。
    /// - Parameter session: 判定対象の接続セッション。
    /// - Returns: 永続キャッシュ保存対象の場合は `true`。
    static func canPersistWorkspaceCache(session: ConnectionSession) -> Bool {
        session.endedAt != nil && session.rawLogSummary.localState == .available
    }

    /// 単一セッション解析の永続キャッシュへ保存対象とするセッションかを判定します。
    ///
    /// 責務: 進行中セッション（`endedAt == nil`）の永続キャッシュ保存を拒否します。
    /// - Parameter session: 判定対象の接続セッション。
    /// - Returns: 終了済みセッションであれば `true`。
    static func canPersistSingleSessionAnalysis(session: ConnectionSession?) -> Bool {
        guard let session else { return false }
        return session.endedAt != nil
    }

    /// 単一セッション解析キャッシュの無効化判定用 SHA-256 ダイジェスト（64 文字小文字 Hex）を生成します。
    ///
    /// 責務: セッション属性・走行距離・マニフェスト・車両コンテキスト・全適合定義・採用元設定・走行環境のいずれかが
    /// 変化した際に確実に不一致となる決定論的キーを構築します。
    static func singleSessionCacheKeyDigest(
        session: ConnectionSession,
        vehicleContext: AnalysisWorkspaceDefinitionResolver.VehicleContext,
        definitionDigest: UInt64,
        metricPreferencesDigest: UInt64,
        environmentSnapshot: DrivingEnvironmentSnapshot?
    ) -> String {
        var hasher = SHA256()
        feedString("single-session-cache-key-v1", into: &hasher)
        feedSessionFields(session, into: &hasher)
        feedVehicleContext(vehicleContext, into: &hasher)
        feedUInt64(definitionDigest, into: &hasher)
        feedUInt64(metricPreferencesDigest, into: &hasher)
        feedEnvironment(environmentSnapshot, into: &hasher)
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// `rawLocalState` を除く全 12 指紋項目が完全一致するかを検証します。
    ///
    /// 責務: セッション基本属性と環境・標高・定義ダイジェストの両グループが一致するかを判定します。
    private static func matchesIgnoringRawLocalState(
        _ lhs: AnalysisSessionFingerprint,
        _ rhs: AnalysisSessionFingerprint
    ) -> Bool {
        matchesSessionFingerprintMetadata(lhs, rhs)
            && matchesDerivedFingerprintDigests(lhs, rhs)
    }

    /// セッション識別子・終了状態・車両更新・走行距離・Raw 件数の一致を検証します。
    ///
    /// 責務: セッション本体の変更有無を判定します。
    private static func matchesSessionFingerprintMetadata(
        _ lhs: AnalysisSessionFingerprint,
        _ rhs: AnalysisSessionFingerprint
    ) -> Bool {
        lhs.sessionID == rhs.sessionID
            && lhs.endedAt == rhs.endedAt
            && lhs.endReason == rhs.endReason
            && lhs.stopReviewDecision == rhs.stopReviewDecision
            && lhs.vehicleUpdatedAt == rhs.vehicleUpdatedAt
            && lhs.recordedDistanceKilometers == rhs.recordedDistanceKilometers
            && lhs.rawRecordCount == rhs.rawRecordCount
    }

    /// 走行環境・標高サンプル数・定義ダイジェスト・採用元ダイジェストの一致を検証します。
    ///
    /// 責務: 外部補助データや解析定義・設定の変更有無を判定します。
    private static func matchesDerivedFingerprintDigests(
        _ lhs: AnalysisSessionFingerprint,
        _ rhs: AnalysisSessionFingerprint
    ) -> Bool {
        lhs.environmentFetchedAt == rhs.environmentFetchedAt
            && lhs.environmentSampleCount == rhs.environmentSampleCount
            && lhs.elevationSampleCount == rhs.elevationSampleCount
            && lhs.definitionDigest == rhs.definitionDigest
            && lhs.metricPreferencesDigest == rhs.metricPreferencesDigest
    }

    /// セッション由来の識別・終了・距離・Raw メタデータ項目をハッシュへ投入します。
    ///
    /// 責務: セッション状態または Raw 件数・マニフェスト変化を漏れなくダイジェストへ反映します。
    private static func feedSessionFields(_ session: ConnectionSession, into hasher: inout SHA256) {
        feedString(session.id.rawValue.uuidString.lowercased(), into: &hasher)
        feedOptionalDate(session.endedAt, into: &hasher)
        feedOptionalString(session.endReason?.rawValue, into: &hasher)
        feedOptionalString(session.stopReviewDecision?.rawValue, into: &hasher)
        feedOptionalDate(session.vehicleUpdatedAt, into: &hasher)
        feedOptionalDouble(session.recordedDistanceKilometers, into: &hasher)
        feedInt64(session.rawLogSummary.recordCount, into: &hasher)
        feedOptionalString(session.rawLogSummary.manifestDigest, into: &hasher)
    }

    /// 車両属性コンテキスト（型式・年式・VIN・変速機区分）をハッシュへ投入します。
    ///
    /// 責務: 車両属性変化による定義適合変化をキーへ反映します。
    private static func feedVehicleContext(
        _ context: AnalysisWorkspaceDefinitionResolver.VehicleContext,
        into hasher: inout SHA256
    ) {
        feedOptionalString(context.vehicleModelCode, into: &hasher)
        feedOptionalInt64(context.modelYear.map(Int64.init), into: &hasher)
        feedOptionalString(context.vinPrefix, into: &hasher)
        feedOptionalString(context.transmissionType?.rawValue, into: &hasher)
    }

    /// 走行環境スナップショットの有無・取得日時・サンプル件数をハッシュへ投入します。
    ///
    /// 責務: 走行環境の後付け取得や更新時にキャッシュを無効化します。
    private static func feedEnvironment(
        _ snapshot: DrivingEnvironmentSnapshot?,
        into hasher: inout SHA256
    ) {
        feedOptionalDate(snapshot?.fetchedAt, into: &hasher)
        feedOptionalInt64(snapshot.map { Int64($0.samples.count) }, into: &hasher)
    }

    /// 長さ境界付きで任意文字列をハッシュへ投入します。
    ///
    /// 責務: 欠損（`nil`）と空文字を区別して境界衝突を防止します。
    private static func feedOptionalString(_ value: String?, into hasher: inout SHA256) {
        guard let value else {
            feedUInt8(0, into: &hasher)
            return
        }
        feedUInt8(1, into: &hasher)
        feedString(value, into: &hasher)
    }

    /// 長さ境界付きで任意日時をナノ秒相当の倍精度ビット表現としてハッシュへ投入します。
    ///
    /// 責務: サブ秒単位の日時変化も欠落なくダイジェストへ反映します。
    private static func feedOptionalDate(_ value: Date?, into hasher: inout SHA256) {
        guard let value else {
            feedUInt8(0, into: &hasher)
            return
        }
        feedUInt8(1, into: &hasher)
        feedUInt64(value.timeIntervalSinceReferenceDate.bitPattern, into: &hasher)
    }

    /// 長さ境界付きで任意浮動小数点数を正規化ビット表現としてハッシュへ投入します。
    ///
    /// 責務: 非有限値や `-0.0` 差異を吸収しつつ数値変化を確実に検知します。
    private static func feedOptionalDouble(_ value: Double?, into hasher: inout SHA256) {
        guard let value, value.isFinite else {
            feedUInt8(0, into: &hasher)
            return
        }
        feedUInt8(1, into: &hasher)
        let normalized = value == 0 ? 0.0 : value
        feedUInt64(normalized.bitPattern, into: &hasher)
    }

    /// 長さ境界付きで任意 64bit 整数をハッシュへ投入します。
    ///
    /// 責務: `nil` と整数値 0 を明確に区別します。
    private static func feedOptionalInt64(_ value: Int64?, into hasher: inout SHA256) {
        guard let value else {
            feedUInt8(0, into: &hasher)
            return
        }
        feedUInt8(1, into: &hasher)
        feedInt64(value, into: &hasher)
    }

    /// 文字列長（8 バイト little-endian）と UTF-8 バイト列を順にハッシュへ投入します。
    ///
    /// 責務: 要素連結によるハッシュ衝突を防ぎます。
    private static func feedString(_ value: String, into hasher: inout SHA256) {
        let data = Data(value.utf8)
        feedUInt64(UInt64(data.count), into: &hasher)
        hasher.update(data: data)
    }

    /// 64bit 符号なし整数を little-endian バイト列としてハッシュへ投入します。
    ///
    /// 責務: プラットフォーム非依存のバイト表現でハッシュを更新します。
    private static func feedUInt64(_ value: UInt64, into hasher: inout SHA256) {
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { hasher.update(bufferPointer: $0) }
    }

    /// 64bit 符号付き整数を little-endian バイト列としてハッシュへ投入します。
    ///
    /// 責務: プラットフォーム非依存のバイト表現でハッシュを更新します。
    private static func feedInt64(_ value: Int64, into hasher: inout SHA256) {
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { hasher.update(bufferPointer: $0) }
    }

    /// 1 バイトタグをハッシュへ投入します。
    ///
    /// 責務: `Optional` フィールドの存在フラグを境界付けします。
    private static func feedUInt8(_ value: UInt8, into hasher: inout SHA256) {
        var byte = value
        withUnsafeBytes(of: &byte) { hasher.update(bufferPointer: $0) }
    }
}
