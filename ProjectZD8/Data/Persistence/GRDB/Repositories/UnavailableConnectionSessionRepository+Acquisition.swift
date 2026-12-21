import Foundation
import ZD8Domain

extension UnavailableConnectionSessionRepository {
    /// manifest開始保存を利用不能として失敗させます。
    ///
    /// 責務: 取得開始要求を明示的な保存先利用不能へ変換します。
    /// - Parameters:
    ///   - manifest: 保存できないmanifest。
    ///   - startedAt: 保存できない開始日時。
    ///   - sessionID: 保存できない親session。
    /// - Throws: 常に `.unavailable`。
    func saveStartOnce(
        manifest: ConnectionSessionAcquisitionManifest,
        startedAt: Date,
        for sessionID: ConnectionSessionID
    ) throws {
        throw ConnectionSessionAcquisitionRepositoryError.unavailable
    }

    /// 取得終了保存を利用不能として失敗させます。
    ///
    /// 責務: 取得終了要求を明示的な保存先利用不能へ変換します。
    /// - Parameters:
    ///   - endedAt: 保存できない終了日時。
    ///   - reason: 保存できない終了理由。
    ///   - sessionID: 保存できない親session。
    /// - Throws: 常に `.unavailable`。
    func appendEnd(at endedAt: Date, reason: ConnectionSessionEndReason, for sessionID: ConnectionSessionID) throws {
        throw ConnectionSessionAcquisitionRepositoryError.unavailable
    }

    /// manifest読取を利用不能として失敗させます。
    ///
    /// 責務: manifest照会を明示的な保存先利用不能へ変換します。
    /// - Parameter sessionID: 読み込めないsession。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `.unavailable`。
    func manifest(for sessionID: ConnectionSessionID) throws -> ConnectionSessionAcquisitionManifest {
        throw ConnectionSessionAcquisitionRepositoryError.unavailable
    }

    /// 取得境界読取を利用不能として失敗させます。
    ///
    /// 責務: 取得境界照会を明示的な保存先利用不能へ変換します。
    /// - Parameter sessionID: 読み込めないsession。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `.unavailable`。
    func boundaryEvidence(for sessionID: ConnectionSessionID) throws -> [AcquisitionRawBoundaryEvidence] {
        throw ConnectionSessionAcquisitionRepositoryError.unavailable
    }

    /// batch開始保存を利用不能として失敗させます。
    ///
    /// 責務: batch開始要求を明示的な保存先利用不能へ変換します。
    /// - Parameters:
    ///   - evidence: 保存できないbatch証拠。
    ///   - sessionID: 保存できない親session。
    /// - Throws: 常に `.unavailable`。
    func beginBatch(_ evidence: AcquisitionBatchEvidence, for sessionID: ConnectionSessionID) throws {
        throw ConnectionSessionAcquisitionRepositoryError.unavailable
    }

    /// dispatch開始保存を利用不能として失敗させます。
    ///
    /// 責務: dispatch開始要求を明示的な保存先利用不能へ変換します。
    /// - Parameters:
    ///   - requestOrdinal: 保存できない要求順。
    ///   - batchIdentity: 保存できないbatch identity。
    ///   - sessionID: 保存できない親session。
    /// - Throws: 常に `.unavailable`。
    func markRequestDispatchBegun(
        requestOrdinal: Int,
        in batchIdentity: AcquisitionBatchIdentity,
        for sessionID: ConnectionSessionID
    ) throws {
        throw ConnectionSessionAcquisitionRepositoryError.unavailable
    }

    /// responded保存を利用不能として失敗させます。
    ///
    /// 責務: responded Raw保存要求を明示的な保存先利用不能へ変換します。
    /// - Parameters:
    ///   - observation: 保存できないRaw観測。
    ///   - valueOutcome: 保存できない値評価結果。
    ///   - elapsedNanoseconds: 保存できない経過時間。
    ///   - reasonCode: 保存できない任意の理由code。
    ///   - requestOrdinal: 保存できない要求順。
    ///   - batchIdentity: 保存できないbatch identity。
    ///   - sessionID: 保存できない親session。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `.unavailable`。
    func saveRespondedRequest(
        observation: OBDRawResponseObservation,
        valueOutcome: PIDRequestValueOutcome,
        elapsedNanoseconds: UInt64,
        reasonCode: String?,
        requestOrdinal: Int,
        in batchIdentity: AcquisitionBatchIdentity,
        for sessionID: ConnectionSessionID
    ) throws -> PIDRequestEvidence {
        throw ConnectionSessionAcquisitionRepositoryError.unavailable
    }

    /// nonresponded保存を利用不能として失敗させます。
    ///
    /// 責務: nonresponded保存要求を明示的な保存先利用不能へ変換します。
    /// - Parameters:
    ///   - outcome: 保存できない非応答結果。
    ///   - elapsedNanoseconds: 保存できない任意の経過時間。
    ///   - reasonCode: 保存できない任意の理由code。
    ///   - requestOrdinal: 保存できない要求順。
    ///   - batchIdentity: 保存できないbatch identity。
    ///   - sessionID: 保存できない親session。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `.unavailable`。
    func saveNonRespondedRequest(
        outcome: PIDRequestTransportOutcome,
        elapsedNanoseconds: UInt64?,
        reasonCode: String?,
        requestOrdinal: Int,
        in batchIdentity: AcquisitionBatchIdentity,
        for sessionID: ConnectionSessionID
    ) throws -> PIDRequestEvidence {
        throw ConnectionSessionAcquisitionRepositoryError.unavailable
    }

    /// batch終端保存を利用不能として失敗させます。
    ///
    /// 責務: batch終端要求を明示的な保存先利用不能へ変換します。
    /// - Parameters:
    ///   - evidence: 保存できないterminal batch。
    ///   - sessionID: 保存できない親session。
    /// - Throws: 常に `.unavailable`。
    func finishBatch(_ evidence: AcquisitionBatchEvidence, for sessionID: ConnectionSessionID) throws {
        throw ConnectionSessionAcquisitionRepositoryError.unavailable
    }

    /// batch読取を利用不能として失敗させます。
    ///
    /// 責務: batch照会を明示的な保存先利用不能へ変換します。
    /// - Parameter sessionID: 読み込めないsession。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `.unavailable`。
    func batches(for sessionID: ConnectionSessionID) throws -> [AcquisitionBatchEvidence] {
        throw ConnectionSessionAcquisitionRepositoryError.unavailable
    }

    /// session取得終了を利用不能として失敗させます。
    ///
    /// 責務: 原子的なsession取得終了要求を明示的な保存先利用不能へ変換します。
    /// - Parameters:
    ///   - session: 終了保存できない親session。
    ///   - endedAt: 保存できない終了日時。
    ///   - reason: 保存できない終了理由。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `.unavailable`。
    func finishSessionAcquisition(
        _ session: ConnectionSession,
        endedAt: Date,
        reason: ConnectionSessionEndReason
    ) throws -> ConnectionSession {
        throw ConnectionSessionAcquisitionRepositoryError.unavailable
    }

    /// 中断session回復を利用不能として失敗させます。
    ///
    /// 責務: process終了回復要求を明示的な保存先利用不能へ変換します。
    /// - Parameters:
    ///   - accountIdentifier: 回復照会できないアカウント識別子。
    ///   - recoveredAt: 回復保存できない日時。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `.unavailable`。
    func recoverInterruptedSessionAcquisitions(
        for accountIdentifier: String,
        recoveredAt: Date
    ) throws -> [ConnectionSession] {
        throw ConnectionSessionAcquisitionRepositoryError.unavailable
    }

    /// 中断sessionのbatch回復を利用不能として失敗させます。
    ///
    /// 責務: 続行可能sessionのbatch回復要求を明示的な保存先利用不能へ変換します。
    /// - Parameters:
    ///   - sessionID: 回復できないsession。
    ///   - completedAt: 保存できない日時。
    /// - Throws: 常に `.unavailable`。
    func sealInterruptedBatches(for sessionID: ConnectionSessionID, completedAt: Date) throws {
        throw ConnectionSessionAcquisitionRepositoryError.unavailable
    }

    /// 中断sessionの終了を利用不能として失敗させます。
    ///
    /// 責務: 猶予切れsessionの終了要求を明示的な保存先利用不能へ変換します。
    /// - Parameters:
    ///   - session: 終了保存できないsession。
    ///   - endedAt: 保存できない終了日時。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `.unavailable`。
    func finishInterruptedSessionAcquisition(_ session: ConnectionSession, endedAt: Date) throws -> ConnectionSession {
        throw ConnectionSessionAcquisitionRepositoryError.unavailable
    }
}
