import XCTest
import ZD8Domain
@testable import ProjectZD8

/// 認証段階の変化で取得を終わらせる理由が、サインアウトの時だけ `accountSignedOut` になることを検証します。
///
/// 仕様: U8 R1(サインアウトによる停止は、どの経路の記録でも `accountSignedOut`)。
final class AuthenticationAcquisitionEndPolicyTests: XCTestCase {
    /// サインアウトへの変化では、`accountSignedOut` で終わらせます(ユーザー切断ではありません)。
    ///
    /// 責務: `.signedOut` の理由が `.accountSignedOut` であることを確認します。
    func testSignedOutEndsWithAccountSignedOut() {
        XCTAssertEqual(AuthenticationAcquisitionEndPolicy().endReason(forChangeTo: .signedOut), .accountSignedOut)
    }

    /// 確認中・サインイン中・サインイン済みへの変化では、取得を終わらせません。
    ///
    /// 責務: サインアウト以外の3段階で `nil` を返すことを確認します。
    func testOtherPhasesDoNotEndAcquisition() {
        let phases: [AuthenticationPhase] = [.checkingSession, .signingIn, .signedIn]
        for phase in phases {
            XCTAssertNil(AuthenticationAcquisitionEndPolicy().endReason(forChangeTo: phase), "\(phase)")
        }
    }

    /// アカウント削除の開始(`.deletingAccount`)では、`accountSignedOut` で取得を終わらせます。
    ///
    /// 責務: 削除中の段階が、サインアウトと同じ終了理由になることを確認します。
    func testDeletingAccountEndsWithAccountSignedOut() {
        XCTAssertEqual(AuthenticationAcquisitionEndPolicy().endReason(forChangeTo: .deletingAccount), .accountSignedOut)
    }

    /// 遠隔失効の開始(`.revokingSession`)では、`accountSignedOut` で取得を終わらせます。
    ///
    /// 責務: 遠隔失効中の段階が、サインアウトと同じ終了理由になることを確認します。
    func testRevokingSessionEndsWithAccountSignedOut() {
        XCTAssertEqual(AuthenticationAcquisitionEndPolicy().endReason(forChangeTo: .revokingSession), .accountSignedOut)
    }
}
