import Foundation
import ZD8Domain

/// 常駐リンク上の初期化済みアダプター越しに、標準PID `0100` でECUの応答を確認します。
///
/// 送るコマンド列: `.standard` は `ATST32` → `0100`(待機上限10秒)、
/// `.adapterMaximum` は `ATSTFF` → `0100`(待機上限30秒)、
/// `.heldWatch`(抑止中の見張り)は `ATAT0` → `ATSTFF` → `0100`(待機上限30秒)。待機上限は `AdapterLinkELMCommandTimeouts` に定義します。
/// `ATAT0` は適応タイミングを切り、ECU が応答してもタイムアウト満了(約1秒)まで待たせるためのもので、実アダプターでは未検証です。
/// 受け付けないアダプターが `?` を返しても失敗にせず、そのまま `ATSTFF` と `0100` を送ります(空回りは監視の最短間隔の待ちで防ぎます)。
/// `0100` でホスト側の応答期限切れ(`responseTimedOut`)が起きた場合は、同一占有権の中で `ATI` を1回送ってプロンプト再同期を試し、
/// それでも戻らなければ軽量 `ATZ` と基本設定の復帰を試みてストリーム境界を自己修復します。
/// アダプター側のタイムアウトと適応タイミングは問い合わせのたびに設定し直し、問い合わせ後は戻しません。
/// 戻すのは次の利用者の初期化です: 監視の初期化(`AdapterLinkELMInitializer`)と記録開始時のテレメトリ初期化は、どちらも `ATZ` から始めます。
@MainActor
final class AdapterLinkVehicleResponseConfirmer: VehicleResponseConfirmationPort {
    /// 問い合わせる標準PID `0100` です(サービス01なので常に生成できます)。
    private static let supportedPIDsRequest = ELM327CurrentDataCommand(request: OBDPIDRequest(service: 0x01, pid: 0x00))
    /// `0100` の要求識別子です。
    private static let supportedPIDsRequestID = "0100"
    /// 軽量 `ATZ` 復帰で送る基本設定コマンドと待機上限です。
    private static let basicConfigurationCommands: [(ELM327Command, Duration)] = [
        (.reset, AdapterLinkELMCommandTimeouts.reset),
        (.echoOff, AdapterLinkELMCommandTimeouts.configuration),
        (.linefeedsOff, AdapterLinkELMCommandTimeouts.configuration),
        (.spacesOn, AdapterLinkELMCommandTimeouts.configuration),
        (.headersOff, AdapterLinkELMCommandTimeouts.configuration),
        (.automaticProtocol, AdapterLinkELMCommandTimeouts.configuration)
    ]

    /// 常駐リンクの受信を引き受けるバイトストリームです。
    private let stream: AdapterLinkByteStream
    /// 応答の有無を決める分類器です。
    private let classifier = ELM327VehicleResponseClassifier()

    /// バイトストリームを固定して生成します。
    ///
    /// 責務: 車両確認の送受信先を1本の常駐リンクへ結び付けます。
    /// - Parameter stream: 常駐リンクの受信を引き受けるバイトストリーム。
    init(stream: AdapterLinkByteStream) {
        self.stream = stream
    }

    /// 指定したタイムアウトでECUの応答を確認します。
    ///
    /// 責務: (見張りでは適応タイミングを切ってから)アダプター側タイムアウトを設定し、`0100` を1回問い合わせ、正応答の有無を返します。
    /// `0100` がホスト側の応答期限切れになった場合は、同一占有権内でプロンプト再同期または軽量 `ATZ` 復帰を試み、
    /// 境界を自己修復できた場合は `.noResponse` を、修復も失敗した場合は `VehicleResponseConfirmationError.needsReinitialization` を返します。
    /// - Parameter timeout: 通常のタイムアウトかアダプター側の最大タイムアウトか。
    /// - Returns: 正応答があれば `.responding`、無応答系の応答または境界自己修復成功時は `.noResponse`。
    /// - Throws: リンク喪失系の `AdapterLinkByteStreamError`、`ATST` の拒否、`VehicleResponseConfirmationError.needsReinitialization`、キャンセル。
    func confirmVehicleResponse(timeout: VehicleResponseTimeout) async throws -> VehicleResponseOutcome {
        let (adapterTimeout, hostTimeout) = Self.timeouts(for: timeout)
        guard let request = Self.supportedPIDsRequest else {
            throw AdapterLinkELMCommandError.commandRejected(requestID: Self.supportedPIDsRequestID)
        }
        return try await AdapterLinkELMCommandSession.perform(on: stream) { session in
            if timeout == .heldWatch {
                _ = try await session.execute(ELM327AdaptiveTimingCommand.off, timeout: AdapterLinkELMCommandTimeouts.configuration)
            }
            _ = try await session.executeAccepted(adapterTimeout, timeout: AdapterLinkELMCommandTimeouts.configuration)
            do {
                let response = try await session.execute(request, timeout: hostTimeout)
                return classifier.classify(response)
            } catch AdapterLinkByteStreamError.responseTimedOut {
                try await recoverStreamBoundary(using: session)
                return .noResponse
            }
        }
    }

    /// タイムアウト種別をアダプター側の設定とホスト側の待機上限へ変換します。
    ///
    /// 責務: 種別ごとに送る `ATST` と、それに見合う `0100` の待機上限を返します。
    /// - Parameter timeout: タイムアウト種別。
    /// - Returns: アダプター側の設定コマンドとホスト側の待機上限。
    static func timeouts(for timeout: VehicleResponseTimeout) -> (ELM327ResponseTimeoutCommand, Duration) {
        switch timeout {
        case .standard:
            (.standard, AdapterLinkELMCommandTimeouts.standardVehicleResponse)
        case .adapterMaximum, .heldWatch:
            (.maximum, AdapterLinkELMCommandTimeouts.adapterMaximumVehicleResponse)
        }
    }

    /// 再同期読取1回分の判定結果です。
    private enum PromptResyncReadOutcome {
        case identity
        case nonIdentity
        case timedOut
    }

    /// `0100` の期限切れ後に同一占有権内で応答境界を自己修復します。
    ///
    /// 責務: `ATI` によるプロンプト再同期を試し、失敗した場合は軽量 `ATZ` と基本設定復帰で回復します。
    /// それでも回復できなければ上位へ再初期化要求を投げ、リンク喪失とキャンセルはそのまま伝播します。
    /// - Parameter session: 占有中のコマンド手続き。
    /// - Throws: `VehicleResponseConfirmationError.needsReinitialization`、リンク喪失系の `AdapterLinkByteStreamError`、または `CancellationError`。
    private func recoverStreamBoundary(using session: AdapterLinkELMCommandSession) async throws {
        if try await resynchronizePrompt(using: session) { return }
        do {
            try await reinitializeBasicConfiguration(using: session)
        } catch let error where Self.shouldPropagateDirectly(error) {
            throw error
        } catch {
            throw VehicleResponseConfirmationError.needsReinitialization
        }
    }

    /// `ATI` 識別問い合わせでプロンプト境界の回復を試みます。
    ///
    /// 責務: 直前コマンド再実行を防ぐため `\r` は送らず `ATI` を1回だけ送り、遅れ応答や空プロンプトを読み捨てながら最大3回まで識別応答を待ちます。
    /// - Parameter session: 占有中のコマンド手続き。
    /// - Returns: 識別応答で境界を再同期できた場合は `true`、期限切れや非識別応答で戻せなければ `false`。
    /// - Throws: リンク喪失系の `AdapterLinkByteStreamError` または `CancellationError`。
    private func resynchronizePrompt(using session: AdapterLinkELMCommandSession) async throws -> Bool {
        try await session.write(ELM327Command.adapterIdentity)
        for _ in 0..<ELM327PromptResynchronizer.maximumReads {
            switch try await readPromptResyncStep(using: session) {
            case .identity:
                return true
            case .nonIdentity:
                continue
            case .timedOut:
                return false
            }
        }
        return false
    }

    /// 再同期中に1回分のプロンプト読取を実行し、識別応答・読み捨て・期限切れに分類します。
    ///
    /// 責務: 1つのプロンプト区切りを読み取り、文字化けのみ非識別として次読取へ進ませ、リンク喪失・占有喪失・キャンセルは上位へ即座に戻します。
    /// - Parameter session: 占有中のコマンド手続き。
    /// - Returns: 識別応答なら `.identity`、非識別や文字化けなら `.nonIdentity`、期限切れなら `.timedOut`。
    /// - Throws: リンク喪失系の `AdapterLinkByteStreamError` または `CancellationError`。
    private func readPromptResyncStep(using session: AdapterLinkELMCommandSession) async throws -> PromptResyncReadOutcome {
        do {
            let response = try await session.readUntilPrompt(
                requestID: ELM327Command.adapterIdentity.requestID,
                timeout: AdapterLinkELMCommandTimeouts.identity
            )
            return ELM327PromptResynchronizer.isIdentityResponse(response) ? .identity : .nonIdentity
        } catch AdapterLinkByteStreamError.responseTimedOut {
            return .timedOut
        } catch let error where Self.shouldPropagateDirectly(error) {
            throw error
        } catch {
            return .nonIdentity
        }
    }

    /// 軽量 `ATZ` と基本設定コマンド列を実行してアダプター状態を復帰します。
    ///
    /// 責務: `ATZ` 後に `ATE0`・`ATL0`・`ATS1`・`ATH0`・`ATSP0` を順に受け付けさせ、次の確認や読取ができる状態へ戻します。
    /// - Parameter session: 占有中のコマンド手続き。
    /// - Throws: 送受信エラー、コマンド拒否、または `CancellationError`。
    private func reinitializeBasicConfiguration(using session: AdapterLinkELMCommandSession) async throws {
        for (command, timeout) in Self.basicConfigurationCommands {
            _ = try await session.executeAccepted(command, timeout: timeout)
        }
    }

    /// 回復処理で吸収せずそのまま呼び出し元へ返すエラーかどうかを判定します。
    ///
    /// 責務: キャンセルと物理リンク・占有権の喪失は再初期化で解決できないため即座に伝播させます。
    /// - Parameter error: 捕捉したエラー。
    /// - Returns: そのまま再送出すべきなら `true`。
    private static func shouldPropagateDirectly(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        guard let streamError = error as? AdapterLinkByteStreamError else { return false }
        return streamError != .responseTimedOut
    }
}
