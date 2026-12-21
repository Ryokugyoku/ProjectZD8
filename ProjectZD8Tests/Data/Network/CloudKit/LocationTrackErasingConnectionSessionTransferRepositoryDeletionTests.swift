import CloudKit
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 軌跡の削除を足すデコレーターが、`deleteSession` と `deleteAll` を「base → 軌跡」の順に実行し、
/// どちらの失敗もエラーを包まずに伝えることを検証します。
@MainActor
final class LocationTrackErasingConnectionSessionTransferRepositoryDeletionTests: XCTestCase {
    /// テストで注入するエラーです。
    private enum InjectedError: Error, Equatable {
        /// base の失敗です。
        case base
        /// 軌跡側の失敗です。
        case locationTracks
        /// 運転環境側の失敗です。
        case drivingEnvironment
    }

    /// 呼び出すアカウントです。
    private static let account = "account-a"

    /// base の Spy です。
    private let base = RecordingConnectionSessionTransferRepositorySpy()
    /// 軌跡側の Fake です。
    private let locationTracks = ConnectionSessionLocationTrackCloudRepositoryFake()
    /// 運転環境側の Fake です。
    private let drivingEnvironment = ErasingDrivingEnvironmentRemoteStoreFake()
    /// 削除するセッションです。
    private let sessionID = ConnectionSessionID()
    /// base と軌跡側と運転環境側の呼び出しの順序です。
    private var order: [String] = []

    /// 責務: base・軌跡・運転環境の呼び出しを、1つの順序の記録へつなぎます。
    override func setUp() async throws {
        try await super.setUp()
        base.onCall = { [unowned self] _ in self.order.append("base") }
        locationTracks.onCall = { [unowned self] _ in self.order.append("locationTracks") }
        drivingEnvironment.onCall = { [unowned self] _ in self.order.append("drivingEnvironment") }
    }

    /// `deleteSession` は、同じ引数で base を呼んでから軌跡側の削除を呼びます。
    ///
    /// 責務: 順序が base → 軌跡で、どちらにも同じセッションとアカウントが渡ることを確認します。
    func testDeleteSessionCallsBaseThenLocationTracksWithSameArguments() async throws {
        try await makeRepository().deleteSession(sessionID, for: Self.account)

        XCTAssertEqual(order, ["base", "locationTracks"])
        XCTAssertEqual(base.calls, [.deleteSession(sessionID, accountIdentifier: Self.account)])
        XCTAssertEqual(locationTracks.calls, [.delete(sessionID: sessionID, accountIdentifier: Self.account)])
    }

    /// `deleteAll` は、同じアカウントで base を呼んでから軌跡側の全削除を呼びます。
    ///
    /// 責務: 順序が base → 軌跡で、どちらにも同じアカウントが渡ることを確認します。
    func testDeleteAllCallsBaseThenLocationTracksWithSameAccount() async throws {
        try await makeRepository().deleteAll(for: Self.account)

        XCTAssertEqual(order, ["base", "locationTracks"])
        XCTAssertEqual(base.calls, [.deleteAll(accountIdentifier: Self.account)])
        XCTAssertEqual(locationTracks.calls, [.deleteAll(accountIdentifier: Self.account)])
    }

    /// `deleteSession` で base が失敗したら、軌跡側を呼ばずに同じエラーを投げます。
    ///
    /// 責務: base のエラーが包まれずに伝わり、軌跡側の呼び出しが0件であることを確認します。
    func testDeleteSessionBaseFailureSkipsLocationTracksAndRethrows() async {
        base.error = InjectedError.base

        let error = await deleteSessionExpectingError()

        XCTAssertEqual(error as? InjectedError, .base)
        XCTAssertEqual(locationTracks.calls, [])
    }

    /// `deleteAll` で base が失敗したら、軌跡側を呼ばずに同じエラーを投げます。
    ///
    /// 責務: base のエラーが包まれずに伝わり、軌跡側の呼び出しが0件であることを確認します。
    func testDeleteAllBaseFailureSkipsLocationTracksAndRethrows() async {
        base.error = InjectedError.base

        let error = await deleteAllExpectingError()

        XCTAssertEqual(error as? InjectedError, .base)
        XCTAssertEqual(locationTracks.calls, [])
    }

    /// `deleteSession` で軌跡側が失敗したら、そのエラーを同じ型・同じ値のまま投げます。
    ///
    /// 責務: base の削除の後に起きた軌跡側のエラーが、包まれずに伝わることを確認します。
    func testDeleteSessionLocationTrackFailurePropagatesUnwrapped() async {
        locationTracks.setFailure(InjectedError.locationTracks, for: .delete)

        let error = await deleteSessionExpectingError()

        XCTAssertEqual(error as? InjectedError, .locationTracks)
        XCTAssertEqual(order, ["base", "locationTracks"])
    }

    /// `deleteSession` で軌跡側が CKError で失敗したら、CKError のまま投げます。
    ///
    /// 責務: アカウント削除の失敗の分類が使う CKError の code が保たれることを確認します。
    func testDeleteSessionLocationTrackCloudKitErrorKeepsCode() async {
        locationTracks.setFailure(CKError(.zoneBusy), for: .delete)

        let error = await deleteSessionExpectingError()

        XCTAssertEqual((error as? CKError)?.code, .zoneBusy)
        XCTAssertEqual(error.map { ($0 as NSError).domain }, CKErrorDomain)
    }

    /// `deleteAll` で軌跡側が CKError で失敗したら、CKError のまま投げます。
    ///
    /// 責務: base の全削除の後に起きた軌跡側の CKError が、型と code を保って伝わることを確認します。
    func testDeleteAllLocationTrackCloudKitErrorPropagatesUnwrapped() async {
        locationTracks.setFailure(CKError(.networkFailure), for: .deleteAll)

        let error = await deleteAllExpectingError()

        XCTAssertEqual((error as? CKError)?.code, .networkFailure)
        XCTAssertEqual(error.map { ($0 as NSError).domain }, CKErrorDomain)
        XCTAssertEqual(order, ["base", "locationTracks"])
    }

    /// `deleteAll` で軌跡側が失敗したら、そのエラーを同じ型・同じ値のまま投げます。
    ///
    /// 責務: 独自のエラー型でも包まれずに伝わることを確認します。
    func testDeleteAllLocationTrackFailurePropagatesUnwrapped() async {
        locationTracks.setFailure(InjectedError.locationTracks, for: .deleteAll)

        let error = await deleteAllExpectingError()

        XCTAssertEqual(error as? InjectedError, .locationTracks)
        XCTAssertEqual(base.calls, [.deleteAll(accountIdentifier: Self.account)])
    }

    /// `deleteSession` は、`drivingEnvironmentStore` 指定時に base → 軌跡 → 運転環境の順で削除します。
    ///
    /// 責務: 3 者の呼び出し順序と同一引数の転送、および上位失敗時のスキップを確認します。
    func testDeleteSessionCallsDrivingEnvironmentStoreAfterLocationTracks() async throws {
        try await makeRepository(withDrivingEnvironment: true).deleteSession(sessionID, for: Self.account)

        XCTAssertEqual(order, ["base", "locationTracks", "drivingEnvironment"])
        XCTAssertEqual(drivingEnvironment.calls, [.delete(sessionID: sessionID, accountIdentifier: Self.account)])

        order = []
        locationTracks.setFailure(InjectedError.locationTracks, for: .delete)
        _ = await deleteSessionExpectingError(withDrivingEnvironment: true)
        XCTAssertEqual(order, ["base", "locationTracks"])
        XCTAssertEqual(drivingEnvironment.calls.count, 1)
    }

    /// `deleteAll` は、`drivingEnvironmentStore` 指定時に base → 軌跡 → 運転環境の順で全削除します。
    ///
    /// 責務: 3 者の呼び出し順序とアカウント転送、および `base` 失敗時のスキップを確認します。
    func testDeleteAllCallsDrivingEnvironmentStoreAfterLocationTracks() async throws {
        try await makeRepository(withDrivingEnvironment: true).deleteAll(for: Self.account)

        XCTAssertEqual(order, ["base", "locationTracks", "drivingEnvironment"])
        XCTAssertEqual(drivingEnvironment.calls, [.deleteAll(accountIdentifier: Self.account)])

        order = []
        base.error = InjectedError.base
        _ = await deleteAllExpectingError(withDrivingEnvironment: true)
        XCTAssertEqual(order, ["base"])
        XCTAssertEqual(drivingEnvironment.calls.count, 1)
    }

    /// `drivingEnvironmentStore` の `delete` / `deleteAll` 失敗が包まれずに伝播することを検証します。
    ///
    /// 責務: 独自エラーと `CKError` の双方が `CloudKitAccountDeletionFailureClassifier` 用にそのまま返ることを確認します。
    func testDrivingEnvironmentStoreFailuresPropagateUnwrapped() async {
        drivingEnvironment.deleteError = InjectedError.drivingEnvironment
        let deleteErr = await deleteSessionExpectingError(withDrivingEnvironment: true)
        XCTAssertEqual(deleteErr as? InjectedError, .drivingEnvironment)
        XCTAssertEqual(order, ["base", "locationTracks", "drivingEnvironment"])

        order = []
        drivingEnvironment.deleteAllError = CKError(.zoneBusy)
        let deleteAllErr = await deleteAllExpectingError(withDrivingEnvironment: true)
        XCTAssertEqual((deleteAllErr as? CKError)?.code, .zoneBusy)
        XCTAssertEqual(order, ["base", "locationTracks", "drivingEnvironment"])
    }

    /// テスト対象のデコレーターを作ります。
    ///
    /// 責務: Spy の base と Fake の軌跡側（および任意で運転環境側）で包みます。
    /// - Parameter withDrivingEnvironment: `drivingEnvironmentStore` を注入する場合は `true`。
    /// - Returns: デコレーター。
    private func makeRepository(withDrivingEnvironment: Bool = false) -> LocationTrackErasingConnectionSessionTransferRepository {
        LocationTrackErasingConnectionSessionTransferRepository(
            base: base,
            locationTracks: locationTracks,
            drivingEnvironmentStore: withDrivingEnvironment ? drivingEnvironment : nil
        )
    }

    /// 失敗するはずの `deleteSession` を行い、投げられたエラーを返します。
    ///
    /// 責務: 成功した場合はテストを失敗させ、`nil` を返します。
    /// - Parameter withDrivingEnvironment: `drivingEnvironmentStore` を注入する場合は `true`。
    /// - Returns: 投げられたエラー。成功した場合は `nil`。
    private func deleteSessionExpectingError(withDrivingEnvironment: Bool = false) async -> (any Error)? {
        do {
            try await makeRepository(withDrivingEnvironment: withDrivingEnvironment)
                .deleteSession(sessionID, for: Self.account)
            XCTFail("deleteSession は失敗する必要があります")
            return nil
        } catch {
            return error
        }
    }

    /// 失敗するはずの `deleteAll` を行い、投げられたエラーを返します。
    ///
    /// 責務: 成功した場合はテストを失敗させ、`nil` を返します。
    /// - Parameter withDrivingEnvironment: `drivingEnvironmentStore` を注入する場合は `true`。
    /// - Returns: 投げられたエラー。成功した場合は `nil`。
    private func deleteAllExpectingError(withDrivingEnvironment: Bool = false) async -> (any Error)? {
        do {
            try await makeRepository(withDrivingEnvironment: withDrivingEnvironment)
                .deleteAll(for: Self.account)
            XCTFail("deleteAll は失敗する必要があります")
            return nil
        } catch {
            return error
        }
    }
}

/// 走行環境の遠隔ストア削除呼び出しとエラー注入を再現します。
@MainActor
private final class ErasingDrivingEnvironmentRemoteStoreFake: DrivingEnvironmentRemoteStorePort {
    /// 記録する削除呼び出しです。
    enum Call: Equatable {
        /// 単一セッションの削除です。
        case delete(sessionID: ConnectionSessionID, accountIdentifier: String)
        /// アカウント全体の削除です。
        case deleteAll(accountIdentifier: String)
    }

    /// 呼ばれた順の記録です。
    private(set) var calls: [Call] = []
    /// 呼び出し通知クロージャです。
    var onCall: (@MainActor (Call) -> Void)?
    /// `delete` で送出するエラーです。
    var deleteError: (any Error)?
    /// `deleteAll` で送出するエラーです。
    var deleteAllError: (any Error)?

    /// このテストでは使用しない保存境界です。
    ///
    /// 責務: プロトコル準拠を満たします。
    func save(_ snapshot: DrivingEnvironmentSnapshot) async throws {}

    /// このテストでは使用しない取得境界です。
    ///
    /// 責務: プロトコル準拠を満たします。
    func fetch(sessionID: ConnectionSessionID, accountIdentifier: String) async throws -> DrivingEnvironmentSnapshot? {
        nil
    }

    /// 1 セッションの削除を記録し、注入エラーがあれば投げます。
    ///
    /// 責務: `delete` の呼び出しを記録・通知します。
    func delete(sessionID: ConnectionSessionID, accountIdentifier: String) async throws {
        let call = Call.delete(sessionID: sessionID, accountIdentifier: accountIdentifier)
        calls.append(call)
        onCall?(call)
        if let deleteError { throw deleteError }
    }

    /// アカウントの全削除を記録し、注入エラーがあれば投げます。
    ///
    /// 責務: `deleteAll` の呼び出しを記録・通知します。
    func deleteAll(for accountIdentifier: String) async throws {
        let call = Call.deleteAll(accountIdentifier: accountIdentifier)
        calls.append(call)
        onCall?(call)
        if let deleteAllError { throw deleteAllError }
    }
}
