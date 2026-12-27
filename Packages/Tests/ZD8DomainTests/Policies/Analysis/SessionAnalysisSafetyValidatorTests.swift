import Foundation
import XCTest
@testable import ZD8Domain

/// `SessionAnalysisSafetyValidator` の禁止表現検出と安全表現許可を検証します。
final class SessionAnalysisSafetyValidatorTests: XCTestCase {
    private let validator = SessionAnalysisSafetyValidator()

    /// 空文字列・空白のみ、および安全な観察表現が許可されることを検証します。
    ///
    /// 責務: 中央値・傾向・乖離・確認推奨などの観察事実表現が誤って拒否されないことを確認します。
    func testAllowsEmptyAndSafeObservationStatements() {
        XCTAssertEqual(validator.validate(""), .valid)
        XCTAssertEqual(validator.validate("   \n\t  "), .valid)
        XCTAssertTrue(validator.validate("   ").isValid)
        XCTAssertTrue(validator.isSafe("冷却水温の中央値は88°Cで、過去セッション中央値86°Cと比較して+0.4IQRの軽微な乖離です。"))
        XCTAssertTrue(validator.isSafe("Observed coolant median 88°C; high-load peak occurred at 12:34. Verification recommended."))
        XCTAssertTrue(validator.isSafe("連続2セッションで同一方向の傾向差が観測されたため、運用記録の確認を推奨します。"))

        let batchResult = validator.validateAll([
            "吸気・燃焼系統のp95は過去参照と概ね同水準です。",
            "No notable deviation beyond 1.5 IQR was observed in drivetrain telemetry."
        ])
        XCTAssertEqual(batchResult, .valid)
    }

    /// 日英のヘルス割合表現（固定語句・数値%正規表現）を検出することを検証します。
    ///
    /// 責務: 禁止カテゴリ `.healthPercentage` が日英表現および数値%パターンで確実に拒否されることを確認します。
    func testDetectsHealthPercentageInJapaneseAndEnglish() {
        let samples = [
            "エンジンのヘルススコアは82です。",
            "車両の健康度は良好です。",
            "92% 健康と推定されます。",
            "ヘルス: 78%",
            "Overall Health Score is high.",
            "85 % health observed",
            "health: 90%"
        ]
        for text in samples {
            assertRejected(text, expectedCategory: .healthPercentage)
        }
    }

    /// 日英の残存寿命表現を検出することを検証します。
    ///
    /// 責務: 禁止カテゴリ `.remainingLife` が日英の寿命・残走行距離断定表現で拒否されることを確認します。
    func testDetectsRemainingLifeClaims() {
        let samples = [
            "バッテリーの残存寿命は短い可能性があります。",
            "部品の余命を推定します。",
            "あと何km走れるかを表示します。",
            "Estimated remaining useful life is 12 months.",
            "Check component life expectancy."
        ]
        for text in samples {
            assertRejected(text, expectedCategory: .remainingLife)
        }
    }

    /// 日英の故障断定・無異常断定表現を検出することを検証します。
    ///
    /// 責務: 禁止カテゴリ `.faultDiagnosis` が「故障確定」だけでなく「異常なし / no fault」等の断定も拒否することを確認します。
    func testDetectsFaultDiagnosisClaims() {
        let samples = [
            "O2センサーが故障しています。",
            "点検の結果、異常なしと判断されました。",
            "Confirmed fault in ignition coil.",
            "There is no anomaly detected in this vehicle.",
            "Vehicle is healthy based on logs."
        ]
        for text in samples {
            assertRejected(text, expectedCategory: .faultDiagnosis)
        }
    }

    /// 日英の修理・交換処方表現を検出することを検証します。
    ///
    /// 責務: 禁止カテゴリ `.repairPrescription` が交換や修理の処方・指示表現を拒否することを確認します。
    func testDetectsRepairPrescriptionClaims() {
        let samples = [
            "サーモスタットの交換が必要です。",
            "速やかに修理してください。",
            "Spark plugs must be replaced immediately.",
            "Cooling fan needs replacement."
        ]
        for text in samples {
            assertRejected(text, expectedCategory: .repairPrescription)
        }
    }

    /// 日英の健全ベースライン断定表現を検出することを検証します。
    ///
    /// 責務: 禁止カテゴリ `.healthyBaselineClaim` が「健全なベースライン / healthy baseline」等の断定を拒否することを確認します。
    func testDetectsHealthyBaselineClaims() {
        let samples = [
            "過去3回を健全なベースラインとして比較しました。",
            "正常ベースラインから逸脱しています。",
            "Compared against a healthy baseline.",
            "This session sets a normal baseline."
        ]
        for text in samples {
            assertRejected(text, expectedCategory: .healthyBaselineClaim)
        }
    }

    /// 全角半角・大文字小文字・連続空白の正規化によりすり抜けを防ぎ、`validateAll` で全違反を集約することを検証します。
    ///
    /// 責務: 表記揺れテキストおよび複数テキスト一括検査の拒否挙動と違反集約を確認します。
    func testNormalizesFullwidthWhitespaceCaseAndAggregatesBatchViolations() {
        let fullwidthSample = "　Ｈｅａｌｔｈ　　Ｓｃｏｒｅ：９５％　"
        assertRejected(fullwidthSample, expectedCategory: .healthPercentage)

        let fullwidthRegex = "９０　％　ヘルス"
        assertRejected(fullwidthRegex, expectedCategory: .healthPercentage)

        let halfwidthKatakana = "９０％ﾍﾙｽ"
        assertRejected(halfwidthKatakana, expectedCategory: .healthPercentage)

        let voicedHalfwidthBaseline = "健全なﾍﾞｰｽﾗｲﾝです。"
        assertRejected(voicedHalfwidthBaseline, expectedCategory: .healthyBaselineClaim)

        let voicedHalfwidthNormalBaseline = "正常ﾍﾞｰｽﾗｲﾝから逸脱しています"
        assertRejected(voicedHalfwidthNormalBaseline, expectedCategory: .healthyBaselineClaim)

        let voicedHalfwidthRepair = "ｻｰﾓｽﾀｯﾄの交換が必要と判断"
        assertRejected(voicedHalfwidthRepair, expectedCategory: .repairPrescription)

        let mixedCaseBatch = [
            "",
            "   \n ",
            "中央値とp95を観察しました。",
            "ＮＯ　ＦＡＵＬＴ confirmed",
            "ＲＥＰＡＩＲ　ＲＥＱＵＩＲＥＤ now",
            "健全なﾍﾞｰｽﾗｲﾝとみなせます"
        ]
        let result = validator.validateAll(mixedCaseBatch)
        XCTAssertFalse(result.isValid)
        guard case let .rejected(violations) = result else {
            return XCTFail("Expected rejected result for batch containing prohibited terms.")
        }
        let categories = Set(violations.map(\.category))
        XCTAssertEqual(categories, [.faultDiagnosis, .repairPrescription, .healthyBaselineClaim])
    }

    /// Issue #57 で追加されたバッテリー劣化率・修理必須・Exchange needed・SOH 等の新規禁止表現を検証します。
    ///
    /// 責務: 拡張 PID や動的指標表示向けに追加された禁止フレーズおよび正規表現パターンが確実に拒否されることを確認します。
    func testDetectsExtendedProhibitedTermsAndSOHPatterns() {
        let healthPercentageSamples = [
            "現在のバッテリー劣化率は8%です。",
            "電池劣化率の推定値を表示します。",
            "劣化率: 12.5% と算出されました。",
            "部品の損耗率および摩耗率を確認してください。",
            "Battery degradation is noticeable.",
            "Estimated degradation rate: 6%.",
            "Component wear rate exceeds reference.",
            "SOH is 94%.",
            "現在の ＳＯＨ：９２％",
            "Estimate state of health from voltage."
        ]
        for text in healthPercentageSamples {
            assertRejected(text, expectedCategory: .healthPercentage)
        }

        let repairPrescriptionSamples = [
            "この状態は修理必須です。",
            "速やかな交換必須項目です。",
            "至急の整備必須と判定しました。",
            "Exchange needed for the valve.",
            "Exchange required immediately.",
            "Replacement needed on next service.",
            "Repair needed for transmission."
        ]
        for text in repairPrescriptionSamples {
            assertRejected(text, expectedCategory: .repairPrescription)
        }
    }

    /// 拡張 PID・動的指標まわりの正当な観察表現が誤検知されないことを検証します。
    ///
    /// 責務: 実測中央サンプリング間隔・トルコン速度比・失火カウンタ増分等の安全表現および単語境界非該当語が通過することを確認します。
    func testAllowsLegitimateExtendedAndDynamicMetricStatements() {
        let legitimateSamples = [
            "実測中央サンプリング間隔は 120 ms で安定して記録されました。",
            "トルコン速度比の中央値は 0.96 で、定常巡航区間と一致しています。",
            "失火カウンタ増分は全シリンダで 0 回でした。",
            "CVT プライマリ・セカンダリ回転比の p95 は 2.18 です。",
            "冷却水温とエンジン油温の実測中央差は +4.2 °C です。",
            "Observed torque converter speed ratio median 0.95; misfire counter increment 0.",
            "Actual median sampling interval was 115 ms across the Soho urban segment."
        ]
        for text in legitimateSamples {
            XCTAssertTrue(validator.isSafe(text), "Expected safe text without false positive: \(text)")
        }
        XCTAssertEqual(validator.validateAll(legitimateSamples), .valid)
    }

    /// 指定テキストが拒否され、期待違反カテゴリを含むことを検証します。
    ///
    /// 責務: 禁止表現検証の共通アサーションを提供します。
    /// - Parameters:
    ///   - text: 検査対象テキスト。
    ///   - expectedCategory: 検出を期待する違反カテゴリ。
    ///   - file: 呼び出し元ファイル。
    ///   - line: 呼び出し元行番号。
    private func assertRejected(
        _ text: String,
        expectedCategory: SessionAnalysisSafetyValidator.ViolationCategory,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertFalse(validator.isSafe(text), "Expected unsafe text: \(text)", file: file, line: line)
        let result = validator.validate(text)
        guard case let .rejected(violations) = result else {
            return XCTFail("Expected rejection for: \(text)", file: file, line: line)
        }
        XCTAssertTrue(
            violations.contains { $0.category == expectedCategory },
            "Expected category \(expectedCategory) for '\(text)', got \(violations)",
            file: file,
            line: line
        )
    }
}
