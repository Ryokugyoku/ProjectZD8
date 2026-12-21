import Foundation
import ZD8Domain

/// 車両確認中の進行状況です。確認窓の終了時刻と実行済みの確認回数で再確認の上限を決めます。
nonisolated struct AdapterLinkVehicleConfirmation: Equatable, Sendable {
    /// 初期化時に判定したアダプターのチップ種別とATMA判定結果です。
    let adapterProbeEvidence: AcquisitionAdapterProbeEvidence

    /// 再確認を続けてよい確認窓の終了時刻です。
    let windowEndsAt: Date

    /// この確認窓の中で要求した車両確認の回数です(最初の確認を含む)。
    let attemptCount: Int

    /// 低頻度確認中か休止中かです。
    let phase: AdapterLinkVehicleConfirmationPhase

    /// `0100` 応答期限切れによる境界破綻のため、次回確認前にアダプターの `ATZ` 再初期化を待機中かどうかです。
    let needsAdapterReinitialization: Bool

    /// 車両確認の進行状況を固定して生成します。
    ///
    /// 責務: 確認窓・確認回数・段階・再初期化要否を1件の不変値へまとめます。
    /// - Parameters:
    ///   - adapterProbeEvidence: 初期化時のアダプター判定結果。
    ///   - windowEndsAt: 確認窓の終了時刻。
    ///   - attemptCount: 確認窓の中で要求した確認回数。
    ///   - phase: 低頻度確認中か休止中か。
    ///   - needsAdapterReinitialization: 次回確認前にアダプター再初期化が必要かどうか。既定は `false`。
    init(
        adapterProbeEvidence: AcquisitionAdapterProbeEvidence,
        windowEndsAt: Date,
        attemptCount: Int,
        phase: AdapterLinkVehicleConfirmationPhase,
        needsAdapterReinitialization: Bool = false
    ) {
        self.adapterProbeEvidence = adapterProbeEvidence
        self.windowEndsAt = windowEndsAt
        self.attemptCount = attemptCount
        self.phase = phase
        self.needsAdapterReinitialization = needsAdapterReinitialization
    }
}
