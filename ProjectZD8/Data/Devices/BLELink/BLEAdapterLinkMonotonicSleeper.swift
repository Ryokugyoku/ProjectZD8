import Foundation

/// バックグラウンドサスペンド中も進む `ContinuousClock` と単調時計の絶対期限で待機するスリーパーです。
nonisolated struct BLEAdapterLinkMonotonicSleeper: Sendable {
    /// 残り時間と期限到達の判定に使う単調時計です。
    private let clock: any MonotonicClockPort
    /// 1回あたりの実待機処理です。
    private let wait: @Sendable (Duration) async throws -> Void

    /// 単調時計と実待機処理を固定して生成します。
    ///
    /// 責務: サスペンド耐性のある待機境界を構築します。
    /// - Parameters:
    ///   - clock: 経過時間を測る単調時計。既定は `ContinuousMonotonicClock`。
    ///   - wait: 指定時間待機する処理。既定は `ContinuousClock` による `Task.sleep(for:clock:)`。
    init(
        clock: any MonotonicClockPort = ContinuousMonotonicClock(),
        wait: @escaping @Sendable (Duration) async throws -> Void = { duration in
            try await Task.sleep(for: duration, clock: .continuous)
        }
    ) {
        self.clock = clock
        self.wait = wait
    }

    /// 指定時間に対応する絶対期限まで単調時計を確認しながら待機します。
    ///
    /// 責務: サスペンド明けや早期復帰があっても絶対期限到達まで `ContinuousClock` で待ち切ります。
    /// - Parameter duration: 待機する時間。
    /// - Throws: 待機中にキャンセルされた場合は `CancellationError`。
    func sleep(for duration: Duration) async throws {
        guard duration > .zero else { return }
        let deadlineNanoseconds = Self.deadline(from: clock.nowNanoseconds(), adding: duration)
        while true {
            try Task.checkCancellation()
            let now = clock.nowNanoseconds()
            guard deadlineNanoseconds > now else { return }
            let remaining = Int64(clamping: deadlineNanoseconds - now)
            try await wait(.nanoseconds(remaining))
        }
    }

    /// 指定時間後に期限切れコールバックを1回呼ぶ監視タスクを生成します。
    ///
    /// 責務: サスペンド耐性待機をキャンセル可能なメインアクタータスクとして起動します。
    /// - Parameters:
    ///   - duration: 期限までの時間。
    ///   - onExpire: キャンセルされずに期限到達した時に呼ぶ処理。
    /// - Returns: 期限監視を行うタスク。
    func timeoutTask(
        after duration: Duration,
        onExpire: @escaping @MainActor () -> Void
    ) -> Task<Void, Never> {
        Task {
            do {
                try await sleep(for: duration)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            await onExpire()
        }
    }

    /// 開始ナノ秒に `Duration` を飽和加算した絶対期限ナノ秒を返します。
    ///
    /// 責務: オーバーフローを起こさずに単調時計上の終了期限を計算します。
    /// - Parameters:
    ///   - startNanoseconds: 基準となる単調時計のナノ秒。
    ///   - duration: 加算する待機時間。
    /// - Returns: 飽和加算後の期限ナノ秒。
    static func deadline(from startNanoseconds: UInt64, adding duration: Duration) -> UInt64 {
        let increment = nanosecondsClamped(duration)
        let sum = startNanoseconds.addingReportingOverflow(increment)
        return sum.overflow ? .max : sum.partialValue
    }

    /// `Duration` を負値ゼロ・オーバーフロー飽和でナノ秒へ変換します。
    ///
    /// 責務: 秒とアト秒から安全に単調時計比較用のナノ秒値を算出します。
    /// - Parameter duration: 変換対象の時間。
    /// - Returns: 0以上のナノ秒値。
    static func nanosecondsClamped(_ duration: Duration) -> UInt64 {
        guard duration > .zero else { return 0 }
        let (seconds, attoseconds) = duration.components
        let secNanos = UInt64(seconds).multipliedReportingOverflow(by: 1_000_000_000)
        if secNanos.overflow { return .max }
        let subNanos = UInt64(max(0, attoseconds) / 1_000_000_000)
        let sum = secNanos.partialValue.addingReportingOverflow(subNanos)
        return sum.overflow ? .max : sum.partialValue
    }
}
