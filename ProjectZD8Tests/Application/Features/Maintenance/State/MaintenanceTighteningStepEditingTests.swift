import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceTighteningStepEditing` の追加・削除・数値の変更・1行化を検証します。
final class MaintenanceTighteningStepEditingTests: XCTestCase {
    private typealias Editing = MaintenanceTighteningStepEditing

    /// 足した段階は末尾に入り、トルクは30、角度は90が既定です。
    ///
    /// 責務: 既定値と末尾追加、既存の段階の不変を確認します。
    func testAddingAppendsWithDefaults() {
        var steps = Editing.addingTorque(to: [])
        XCTAssertEqual(steps, [.torque(newtonMeters: 30)])

        steps = Editing.addingAngle(to: steps)
        steps = Editing.addingTorque(to: steps)

        XCTAssertEqual(steps, [.torque(newtonMeters: 30), .angle(degrees: 90), .torque(newtonMeters: 30)])
    }

    /// 指定位置の段階だけが消えます。
    ///
    /// 責務: 先頭・末尾を含む削除と、残りの順序を確認します。
    func testRemovingDeletesOnlyIndex() {
        let steps: [MaintenanceTighteningStep] = [.torque(newtonMeters: 20), .angle(degrees: 90), .torque(newtonMeters: 60)]

        XCTAssertEqual(Editing.removing(from: steps, at: 0), [.angle(degrees: 90), .torque(newtonMeters: 60)])
        XCTAssertEqual(Editing.removing(from: steps, at: 1), [.torque(newtonMeters: 20), .torque(newtonMeters: 60)])
        XCTAssertEqual(Editing.removing(from: steps, at: 2), [.torque(newtonMeters: 20), .angle(degrees: 90)])
    }

    /// 範囲外の位置の削除は、何も変えません。
    ///
    /// 責務: 負・長さちょうど・空の並びで変化しないことを確認します。
    func testRemovingOutOfRangeChangesNothing() {
        let steps: [MaintenanceTighteningStep] = [.angle(degrees: 45)]

        XCTAssertEqual(Editing.removing(from: steps, at: -1), steps)
        XCTAssertEqual(Editing.removing(from: steps, at: 1), steps)
        XCTAssertEqual(Editing.removing(from: [], at: 0), [])
    }

    /// 数値の変更は、段階の種類を保ったまま数値だけを入れ替えます。
    ///
    /// 責務: トルクと角度の両方、ほかの段階の不変を確認します。
    func testUpdatingKeepsKindAndChangesValue() {
        let steps: [MaintenanceTighteningStep] = [.torque(newtonMeters: 20), .angle(degrees: 90)]

        XCTAssertEqual(Editing.updating(steps, at: 0, value: 25.5), [.torque(newtonMeters: 25.5), .angle(degrees: 90)])
        XCTAssertEqual(Editing.updating(steps, at: 1, value: 180), [.torque(newtonMeters: 20), .angle(degrees: 180)])
    }

    /// 範囲外の位置の数値変更は、何も変えません。
    ///
    /// 責務: 負・長さちょうどで変化しないことを確認します。
    func testUpdatingOutOfRangeChangesNothing() {
        let steps: [MaintenanceTighteningStep] = [.torque(newtonMeters: 20)]

        XCTAssertEqual(Editing.updating(steps, at: -1, value: 1), steps)
        XCTAssertEqual(Editing.updating(steps, at: 1, value: 1), steps)
    }

    /// 1行化は、書式の `%@` へ数値を入れ、矢印でつなぎます。
    ///
    /// 責務: 各段階が引いたキーで書式を得て、順につながることを確認します。
    func testSummaryTextJoinsWithArrow() {
        let formats = ["maintenance.fastener.step.torque": "%@ N·m", "maintenance.fastener.step.angle": "%@°"]
        let steps: [MaintenanceTighteningStep] = [.torque(newtonMeters: 30), .angle(degrees: 90), .torque(newtonMeters: 65)]

        let text = Editing.summaryText(of: steps) { formats[$0] ?? "?" }

        XCTAssertEqual(text, "30 N·m → 90° → 65 N·m")
    }

    /// 段階が1つなら矢印は付かず、0なら空文字です。
    ///
    /// 責務: 境界(0件・1件)を確認します。
    func testSummaryTextBoundaries() {
        let localize: (String) -> String = { _ in "[%@]" }

        XCTAssertEqual(Editing.summaryText(of: [], localize: localize), "")
        XCTAssertEqual(Editing.summaryText(of: [.angle(degrees: 90)], localize: localize), "[90]")
    }
}
