import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// スレッドセーフに現在ロケールを差し替えできるテスト用ボックスです。
nonisolated final class LockedLocaleBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: Locale

    /// 指定された初期ロケールで初期化します。
    init(_ initial: Locale) {
        self.storage = initial
    }

    /// 現在のロケールを排他制御下で読み書きします。
    var current: Locale {
        get { lock.withLock { storage } }
        set { lock.withLock { storage = newValue } }
    }
}

/// 諸元検索ポートの非同期応答・遅延・キャンセルをテストから制御できる Fake です。
nonisolated final class ControllableVehicleSpecificationLookupPort: VehicleSpecificationLookupPort, @unchecked Sendable {
    private let lock = NSLock()
    private var _holds = false
    private var _nextResult: Result<[VehicleSpecificationSuggestion], Error> = .success([])
    private var _recordedQueries: [VehicleSpecificationQuery] = []
    private var _cancellationCount = 0
    private var continuations: [CheckedContinuation<[VehicleSpecificationSuggestion], Error>] = []

    var holds: Bool {
        get { lock.withLock { _holds } }
        set { lock.withLock { _holds = newValue } }
    }

    var nextResult: Result<[VehicleSpecificationSuggestion], Error> {
        get { lock.withLock { _nextResult } }
        set { lock.withLock { _nextResult = newValue } }
    }

    var recordedQueries: [VehicleSpecificationQuery] { lock.withLock { _recordedQueries } }
    var cancellationCount: Int { lock.withLock { _cancellationCount } }
    var pendingCount: Int { lock.withLock { continuations.count } }

    /// 保留中の最も古い辞書検索要求を指定結果で再開します。
    ///
    /// 責務: 遅着結果や失敗による世代破棄・ドラフト保持の検証を制御します。
    func resumeOldest(with result: Result<[VehicleSpecificationSuggestion], Error>) {
        let continuation = lock.withLock {
            continuations.isEmpty ? nil : continuations.removeFirst()
        }
        continuation?.resume(with: result)
    }

    func lookupSpecifications(matching query: VehicleSpecificationQuery) async throws -> [VehicleSpecificationSuggestion] {
        let shouldHold: Bool = lock.withLock {
            _recordedQueries.append(query)
            return _holds
        }
        if shouldHold {
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    lock.withLock { continuations.append(continuation) }
                }
            } onCancel: {
                self.lock.withLock { self._cancellationCount += 1 }
            }
        }
        try Task.checkCancellation()
        return try nextResult.get()
    }
}

/// 書類 OCR ポートの非同期応答・遅延・キャンセルをテストから制御できる Fake です。
nonisolated final class ControllableVehicleDocumentOCRPort: VehicleDocumentOCRPort, @unchecked Sendable {
    private let lock = NSLock()
    private var _holds = false
    private var _nextResult: Result<String, Error> = .success("SUBARU BRZ 3BA-ZD8 FA24")
    private var _recordedSources: [VehicleDocumentSource] = []
    private var _cancellationCount = 0
    private var continuations: [CheckedContinuation<String, Error>] = []

    var holds: Bool {
        get { lock.withLock { _holds } }
        set { lock.withLock { _holds = newValue } }
    }

    var nextResult: Result<String, Error> {
        get { lock.withLock { _nextResult } }
        set { lock.withLock { _nextResult = newValue } }
    }

    var recordedSources: [VehicleDocumentSource] { lock.withLock { _recordedSources } }
    var cancellationCount: Int { lock.withLock { _cancellationCount } }
    var pendingCount: Int { lock.withLock { continuations.count } }

    /// 保留中の最も古い OCR 要求を指定結果で再開します。
    ///
    /// 責務: OCR 実行中のキャンセル・世代交代・失敗ハンドリングを検証できるようにします。
    func resumeOldest(with result: Result<String, Error>) {
        let continuation = lock.withLock {
            continuations.isEmpty ? nil : continuations.removeFirst()
        }
        continuation?.resume(with: result)
    }

    func extractNonPIIText(from source: VehicleDocumentSource) async throws -> String {
        let shouldHold: Bool = lock.withLock {
            _recordedSources.append(source)
            return _holds
        }
        if shouldHold {
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    lock.withLock { continuations.append(continuation) }
                }
            } onCancel: {
                self.lock.withLock { self._cancellationCount += 1 }
            }
        }
        try Task.checkCancellation()
        return try nextResult.get()
    }
}

/// 諸元構造化抽出ポートの呼び出し引数・遅延・キャンセルをテストから制御できる Fake です。
nonisolated final class ControllableVehicleSpecificationExtractionPort: VehicleSpecificationExtractionPort, @unchecked Sendable {
    struct RecordedCall: Equatable, Sendable {
        let nonPIIText: String
        let sourceKind: VehicleSpecificationTextSourceKind
        let sourceURL: URL?
        let localeIdentifier: String
    }

    private let lock = NSLock()
    private var _holds = false
    private var _nextResult: Result<VehicleSpecificationSuggestion?, Error> = .success(nil)
    private var _recordedCalls: [RecordedCall] = []
    private var _cancellationCount = 0
    private var continuations: [CheckedContinuation<VehicleSpecificationSuggestion?, Error>] = []

    var holds: Bool {
        get { lock.withLock { _holds } }
        set { lock.withLock { _holds = newValue } }
    }

    var nextResult: Result<VehicleSpecificationSuggestion?, Error> {
        get { lock.withLock { _nextResult } }
        set { lock.withLock { _nextResult = newValue } }
    }

    var recordedCalls: [RecordedCall] { lock.withLock { _recordedCalls } }
    var cancellationCount: Int { lock.withLock { _cancellationCount } }
    var pendingCount: Int { lock.withLock { continuations.count } }

    /// 保留中の最も古い構造化抽出要求を指定結果で再開します。
    ///
    /// 責務: 抽出段階でのキャンセル・アカウント切替・遅延結果破棄を検証できるようにします。
    func resumeOldest(with result: Result<VehicleSpecificationSuggestion?, Error>) {
        let continuation = lock.withLock {
            continuations.isEmpty ? nil : continuations.removeFirst()
        }
        continuation?.resume(with: result)
    }

    func extractSpecification(
        from nonPIIText: String,
        sourceKind: VehicleSpecificationTextSourceKind,
        sourceURL: URL?,
        locale: Locale
    ) async throws -> VehicleSpecificationSuggestion? {
        let call = RecordedCall(
            nonPIIText: nonPIIText,
            sourceKind: sourceKind,
            sourceURL: sourceURL,
            localeIdentifier: locale.identifier
        )
        let shouldHold: Bool = lock.withLock {
            _recordedCalls.append(call)
            return _holds
        }
        if shouldHold {
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    lock.withLock { continuations.append(continuation) }
                }
            } onCancel: {
                self.lock.withLock { self._cancellationCount += 1 }
            }
        }
        try Task.checkCancellation()
        return try nextResult.get()
    }
}

/// Web ページテキスト取得ポートの呼び出し URL・遅延・キャンセルをテストから制御できる Fake です。
nonisolated final class ControllableVehicleWebPageTextFetchPort: VehicleWebPageTextFetchPort, @unchecked Sendable {
    private let lock = NSLock()
    private var _holds = false
    private var _nextResult: Result<VehicleWebPageTextFetchResult, Error> = .failure(VehicleWebPageTextFetchError.networkFailed)
    private var _recordedURLs: [URL] = []
    private var _cancellationCount = 0
    private var continuations: [CheckedContinuation<VehicleWebPageTextFetchResult, Error>] = []

    var holds: Bool {
        get { lock.withLock { _holds } }
        set { lock.withLock { _holds = newValue } }
    }

    var nextResult: Result<VehicleWebPageTextFetchResult, Error> {
        get { lock.withLock { _nextResult } }
        set { lock.withLock { _nextResult = newValue } }
    }

    var recordedURLs: [URL] { lock.withLock { _recordedURLs } }
    var cancellationCount: Int { lock.withLock { _cancellationCount } }
    var pendingCount: Int { lock.withLock { continuations.count } }

    /// 保留中の最も古い Web テキスト取得要求を指定結果で再開します。
    ///
    /// 責務: 取得中のキャンセル・セッション世代交代・エラー境界の検証を制御します。
    func resumeOldest(with result: Result<VehicleWebPageTextFetchResult, Error>) {
        let continuation = lock.withLock {
            continuations.isEmpty ? nil : continuations.removeFirst()
        }
        continuation?.resume(with: result)
    }

    func fetchVisibleText(from url: URL) async throws -> VehicleWebPageTextFetchResult {
        let shouldHold: Bool = lock.withLock {
            _recordedURLs.append(url)
            return _holds
        }
        if shouldHold {
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    lock.withLock { continuations.append(continuation) }
                }
            } onCancel: {
                self.lock.withLock { self._cancellationCount += 1 }
            }
        }
        try Task.checkCancellation()
        return try nextResult.get()
    }
}

/// `VehicleManagementModel` の諸元補完テスト向け依存生成と非同期待機補助を提供します。
@MainActor
enum VehicleSpecificationLookupTestSupport {
    private static let maximumYields = 2_000

    /// 指定テストダブルと動的ロケールクロージャを注入した `VehicleManagementModel` を構築します。
    ///
    /// 責務: 諸元検索・OCR・抽出・`localeProvider` の各境界を差し替え可能な最小構成モデルを返します。
    static func makeModel(
        repository: ControllableVehicleRepository? = nil,
        lookupPort: ControllableVehicleSpecificationLookupPort? = nil,
        ocrPort: ControllableVehicleDocumentOCRPort? = nil,
        extractionPort: ControllableVehicleSpecificationExtractionPort? = nil,
        webPageTextFetchPort: ControllableVehicleWebPageTextFetchPort? = nil,
        photoImporter: (any VehiclePhotoImportPort)? = nil,
        localeProvider: @escaping @Sendable () -> Locale = { Locale(identifier: "ja_JP") }
    ) -> VehicleManagementModel {
        VehicleManagementModel(
            state: VehicleManagementState(),
            repository: repository ?? ControllableVehicleRepository(),
            identifyForConnection: IdentifyVehicleForConnectionUseCase(
                identification: DemoVehicleIdentificationAdapter()
            ),
            photoImporter: photoImporter ?? ControllableVehiclePhotoImporter(),
            specificationLookupPort: lookupPort ?? ControllableVehicleSpecificationLookupPort(),
            documentOCRPort: ocrPort ?? ControllableVehicleDocumentOCRPort(),
            specificationExtractionPort: extractionPort ?? ControllableVehicleSpecificationExtractionPort(),
            webPageTextFetchPort: webPageTextFetchPort ?? ControllableVehicleWebPageTextFetchPort(),
            localeProvider: localeProvider
        )
    }

    /// MainActor 上で条件成立までループ待機します。
    ///
    /// 責務: 実時間スリープを使わず決定論的に非同期完了を観測します。
    static func assertWaitUntil(
        _ message: String = "条件待機がタイムアウトしました。",
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: () -> Bool
    ) async -> Bool {
        for _ in 0..<maximumYields {
            if condition() { return true }
            await Task.yield()
        }
        XCTFail(message, file: file, line: line)
        return false
    }

    /// 残留マイクロタスクを吐き切るため短い yield を繰り返します。
    ///
    /// 責務: 破棄されるべき遅延結果が反映されないことを確認する前の安定化を行います。
    static func settle() async {
        for _ in 0..<25 {
            await Task.yield()
        }
    }
}
