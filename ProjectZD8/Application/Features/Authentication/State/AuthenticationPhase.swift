/// アプリの認証入口が取り得る進行段階です。
enum AuthenticationPhase: Equatable {
    /// 保存済みセッションの資格状態を確認しています。
    case checkingSession

    /// Appleアカウントでのログイン操作を待っています。
    case signedOut

    /// Appleの認証結果を待っています。
    case signingIn

    /// 有効なAppleアカウントセッションが確認されています。
    case signedIn

    /// アカウント削除の実行中です。同期・保存・記録・自動アップロードは止まり、削除の進み具合を示す画面を表示し続けます。
    case deletingAccount

    /// 他端末からのセッション失効または削除済みの印を受け、取得の停止完了を待ってから端末内データを消去しています。
    case revokingSession
}

extension AuthenticationPhase {
    /// 認証済みアカウント用の画面(進行中の削除の進み具合を含む)を表示すべき段階かどうかです。
    ///
    /// 責務: 削除中にログイン画面へ切り替わって進み具合の画面が消えないよう、画面の出し分けを段階から決めます。
    /// 遠隔失効処理中(`.revokingSession`)は空の認証済み画面を出さずにログイン画面側の進捗表示へ移すため `false` を返します。
    var showsAuthenticatedShell: Bool {
        switch self {
        case .signedIn, .deletingAccount: true
        case .checkingSession, .signedOut, .signingIn, .revokingSession: false
        }
    }
}
