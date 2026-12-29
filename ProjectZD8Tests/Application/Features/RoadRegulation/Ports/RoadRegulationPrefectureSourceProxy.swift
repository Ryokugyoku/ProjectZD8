import Foundation
@testable import ProjectZD8
import ZD8Domain

/// `RoadRegulationSourceFake` に一覧の任意エラー注入と都道府県別のダウンロード失敗注入を追加するテスト用プロキシです。
nonisolated final class RoadRegulationPrefectureSourceProxy: RoadRegulationSourcePort, @unchecked Sendable {
    private let base: RoadRegulationSourceFake
    private let lock = NSLock()
    private var catalogOverrideError: (any Error)?
    private var downloadFailures: [JapanesePrefectureCode: RoadRegulationImportError] = [:]

    /// 委譲先の偽物を指定して生成します。
    ///
    /// 責務: 既存の `RoadRegulationSourceFake` の機能を保ったまま、特定県だけや一覧の任意失敗を注入できるようにします。
    init(base: RoadRegulationSourceFake) {
        self.base = base
    }

    /// 一覧取得時に投げる任意エラーを設定または解除します。
    ///
    /// 責務: 非標準エラーのフォールバック分類テスト用に一覧取得失敗を注入します。
    func setCatalogError(_ error: (any Error)?) {
        lock.withLock { catalogOverrideError = error }
    }

    /// 指定した都道府県のダウンロード失敗を設定または解除します。
    ///
    /// 責務: 部分失敗シナリオで特定県だけを失敗させます。
    func setDownloadFailure(_ error: RoadRegulationImportError?, for prefecture: JapanesePrefectureCode) {
        lock.withLock { downloadFailures[prefecture] = error }
    }

    /// 配布一覧を返します。
    ///
    /// 責務: 一覧エラーが設定されていればそれを投げ、無ければ委譲先へ転送します。
    func currentCatalog() async throws -> RoadRegulationCatalog {
        if let error = lock.withLock({ catalogOverrideError }) {
            throw error
        }
        return try await base.currentCatalog()
    }

    /// 指定県のアーカイブをダウンロードします。
    ///
    /// 責務: 対象県に失敗が設定されていればそれを投げ、無ければ委譲先へ転送します。
    func downloadArchive(
        for entry: RoadRegulationCatalogEntry,
        progress: @escaping @Sendable (RoadRegulationTransferProgress) -> Void
    ) async throws -> URL {
        if let error = lock.withLock({ downloadFailures[entry.prefecture] }) {
            throw error
        }
        return try await base.downloadArchive(for: entry, progress: progress)
    }

    /// ダウンロード済み一時ファイルを削除します。
    ///
    /// 責務: 委譲先の `removeDownloadedArchive(at:)` を呼びます。
    func removeDownloadedArchive(at url: URL) {
        base.removeDownloadedArchive(at: url)
    }

    /// 残存ダウンロードを掃除します。
    ///
    /// 責務: 委譲先の `removeLeftoverDownloads()` を呼びます。
    func removeLeftoverDownloads() {
        base.removeLeftoverDownloads()
    }
}
