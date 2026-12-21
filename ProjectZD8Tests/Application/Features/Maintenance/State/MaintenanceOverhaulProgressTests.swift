import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceOverhaulProgress` の入切・並び・要約と、表示用キーを検証します。
final class MaintenanceOverhaulProgressTests: XCTestCase {
    private let time = Date(timeIntervalSinceReferenceDate: 500)

    /// 指定した段階の完了チェックを作ります。
    private func checks(_ stages: [MaintenanceOverhaulStage]) -> [MaintenanceOverhaulStageCheck] {
        stages.map { MaintenanceOverhaulStageCheck(stage: $0, completedAt: Date(timeIntervalSinceReferenceDate: 1)) }
    }

    /// 無い段階を押すと、渡した時刻で足されます。
    ///
    /// 責務: 空の状態から追加され、時刻が引数の値になることを確認します。
    func testToggleAddsStageWithGivenTime() {
        let result = MaintenanceOverhaulProgress.toggled([], stage: .measurement, at: time)

        XCTAssertEqual(result, [MaintenanceOverhaulStageCheck(stage: .measurement, completedAt: time)])
    }

    /// ある段階を押すと外れ、ほかの段階は残ります。
    ///
    /// 責務: 入切の「切」と他の段階の不変を確認します。
    func testToggleRemovesExistingStage() {
        let existing = checks([.disassembly, .measurement, .assembly])

        let result = MaintenanceOverhaulProgress.toggled(existing, stage: .measurement, at: time)

        XCTAssertEqual(result.map(\.stage), [.disassembly, .assembly])
        XCTAssertEqual(result, existing.filter { $0.stage != .measurement })
    }

    /// 足した段階は、足した順ではなく段階の順に並びます。
    ///
    /// 責務: 後の段階を先に押しても結果が `allCases` の順になることを確認します。
    func testToggleKeepsStageOrder() {
        var result: [MaintenanceOverhaulStageCheck] = []
        result = MaintenanceOverhaulProgress.toggled(result, stage: .startupCheck, at: time)
        result = MaintenanceOverhaulProgress.toggled(result, stage: .disassembly, at: time)
        result = MaintenanceOverhaulProgress.toggled(result, stage: .partReplacement, at: time)

        XCTAssertEqual(result.map(\.stage), [.disassembly, .partReplacement, .startupCheck])
    }

    /// 既にある段階の時刻は、ほかの段階を足しても変わりません。
    ///
    /// 責務: 既存チェックの時刻が保たれることを確認します。
    func testToggleKeepsExistingTimes() {
        let existing = [MaintenanceOverhaulStageCheck(stage: .assembly, completedAt: Date(timeIntervalSinceReferenceDate: 77))]

        let result = MaintenanceOverhaulProgress.toggled(existing, stage: .disassembly, at: time)

        XCTAssertEqual(result.first(where: { $0.stage == .assembly })?.completedAt, Date(timeIntervalSinceReferenceDate: 77))
        XCTAssertEqual(result.first(where: { $0.stage == .disassembly })?.completedAt, time)
    }

    /// チェックが 0 件なら、完了 0・全体 5・次は最初の段階です。
    ///
    /// 責務: 空の要約を確認します。
    func testSummaryOfEmptyChecks() {
        let summary = MaintenanceOverhaulProgress.summary(of: [])

        XCTAssertEqual(summary.completedCount, 0)
        XCTAssertEqual(summary.totalCount, 5)
        XCTAssertEqual(summary.nextStage, .disassembly)
    }

    /// 途中に抜けがある時、次の段階は順に見て最初の未完了です。
    ///
    /// 責務: 完了済みの後ろに抜けがあっても、先頭側の未完了が選ばれることを確認します。
    func testSummaryNextStageIsFirstIncomplete() {
        let summary = MaintenanceOverhaulProgress.summary(of: checks([.disassembly, .partReplacement, .assembly]))

        XCTAssertEqual(summary.completedCount, 3)
        XCTAssertEqual(summary.nextStage, .measurement)
    }

    /// 先頭が未完了なら、後ろだけ済んでいても次は先頭です。
    ///
    /// 責務: 完了数と次の段階が独立に決まることを確認します。
    func testSummaryNextStageWhenOnlyLastIsDone() {
        let summary = MaintenanceOverhaulProgress.summary(of: checks([.startupCheck]))

        XCTAssertEqual(summary.completedCount, 1)
        XCTAssertEqual(summary.nextStage, .disassembly)
    }

    /// 全部済んでいれば、次の段階は nil です。
    ///
    /// 責務: 5段階すべてで完了数が 5 になり、`nextStage` が nil になることを確認します。
    func testSummaryWhenAllDone() {
        let summary = MaintenanceOverhaulProgress.summary(of: checks(MaintenanceOverhaulStage.allCases))

        XCTAssertEqual(summary.completedCount, 5)
        XCTAssertEqual(summary.totalCount, 5)
        XCTAssertNil(summary.nextStage)
    }

    /// 段階の表示用キーは `maintenance.overhaul.stage.<snake_case>` です。
    ///
    /// 責務: 5段階すべてのキーの形を確認します。
    func testStageLocalizationKeys() {
        XCTAssertEqual(
            MaintenanceOverhaulStage.allCases.map(\.localizationKey),
            [
                "maintenance.overhaul.stage.disassembly",
                "maintenance.overhaul.stage.measurement",
                "maintenance.overhaul.stage.part_replacement",
                "maintenance.overhaul.stage.assembly",
                "maintenance.overhaul.stage.startup_check"
            ]
        )
    }
}
