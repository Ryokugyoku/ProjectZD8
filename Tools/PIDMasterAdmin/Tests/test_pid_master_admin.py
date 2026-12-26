"""Tools/PIDMasterAdmin/pid_master_admin.py の単体テスト。"""

from __future__ import annotations

import contextlib
import hashlib
import io
import json
import os
import stat
import subprocess
import sys
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any, Sequence

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import pid_master_admin as admin  # noqa: E402


def make_valid_submission(**overrides: Any) -> dict[str, Any]:
    """検証に通過する最小限の CommunityPIDSubmission 辞書を生成します。"""
    base: dict[str, Any] = {
        "recordName": "csub-11111111-1111-4111-8111-111111111111",
        "submissionID": "11111111-1111-4111-8111-111111111111",
        "submissionDigest": "digest-sub-001",
        "reporterFingerprint": "rep-alpha",
        "vehicleModelCode": "ZD8",
        "service": 0x22,
        "pid": 0x1001,
        "header": 0x7E0,
        "responseHeader": 0x7E8,
        "canonicalMetricKey": "oil_temperature",
        "category": "thermalManagement",
        "transmissionType": "MT",
        "modelYearFrom": 2022,
        "modelYearTo": 2026,
        "vinPrefix": "ZD8",
        "nameKey": "obd.pid.custom.local",
        "displayName": "Engine Oil Temp (MT)",
        "notes": "Verified at 3000rpm steady cruise on ZD8 MT vehicle.",
        "requiredByteCount": 1,
        "formula": "A - 40",
        "unit": "C",
        "minimumValue": -40.0,
        "maximumValue": 215.0,
        "priority": 1,
        "pollingTier": "normal",
        "sourceURI": "https://example.org/zd8-custom-note",
        "revision": 1,
        "licenseAttestationVersion": "v1",
        "licenseAttestedAt": "2026-12-20T10:00:00Z",
        "reviewStatus": "pending",
        "submittedAt": "2026-12-20T10:00:00Z",
    }
    base.update(overrides)
    return base


class FakeCloudKitBackend:
    """2 ステップ昇格・冪等リトライ・審査取得を再現するインメモリバックエンド。"""

    def __init__(
        self,
        *,
        submissions: list[dict[str, Any]] | None = None,
        reports: list[dict[str, Any]] | None = None,
        fail_step2_once: bool = False,
    ) -> None:
        self.submissions: dict[str, dict[str, Any]] = {
            item["recordName"]: dict(item) for item in (submissions or [])
        }
        self.reports: list[dict[str, Any]] = [dict(item) for item in (reports or [])]
        self.masters: dict[str, dict[str, Any]] = {}
        self.fail_step2_once = fail_step2_once
        self.step1_calls = 0
        self.step2_calls = 0

    def query_records(
        self,
        record_type: str,
        *,
        filters: Sequence[str] = (),
        sort_by: Sequence[str] = (),
        limit: int = 200,
    ) -> list[dict[str, Any]]:
        """レコード種別に応じた簡易フィルタでテスト用レコードを返します。"""
        _ = (sort_by, limit)
        if record_type == "CommunityPIDSubmission":
            items = list(self.submissions.values())
            for expr in filters:
                if expr.startswith("reviewStatus == "):
                    expected = expr.split("'")[1]
                    items = [row for row in items if row.get("reviewStatus") == expected]
                elif expr.startswith("submissionID == "):
                    expected = expr.split("'")[1]
                    items = [row for row in items if row.get("submissionID") == expected]
            return items
        if record_type == "PIDReliabilityReport":
            return list(self.reports)
        if record_type == "PIDMasterDefinition":
            return list(self.masters.values())
        return []

    def upsert_pid_master_definition(
        self,
        record_name: str,
        fields: dict[str, Any],
    ) -> admin.PromotionStepResult:
        """既に同一内容があれば skipped_existing、なければ created を返します。"""
        self.step1_calls += 1
        existing = self.masters.get(record_name)
        if (
            existing is not None
            and existing.get("approvedFormulaDigest") == fields.get("approvedFormulaDigest")
            and existing.get("revision") == fields.get("revision")
        ):
            return admin.PromotionStepResult(
                step="upsert_pid_master_definition",
                status="skipped_existing",
                record_name=record_name,
                detail="already present",
            )
        stored = dict(fields)
        stored["recordName"] = record_name
        self.masters[record_name] = stored
        return admin.PromotionStepResult(
            step="upsert_pid_master_definition",
            status="created",
            record_name=record_name,
            detail="upserted",
        )

    def update_submission_approved(
        self,
        record_name: str,
        *,
        promoted_revision: int,
        approved_formula_digest: str,
    ) -> admin.PromotionStepResult:
        """初回失敗注入（fail_step2_once）と冪等スキップを再現します。"""
        self.step2_calls += 1
        if self.fail_step2_once:
            self.fail_step2_once = False
            raise admin.AdminCLIError("simulated network interruption on step 2")

        current = self.submissions.get(record_name)
        if (
            current is not None
            and current.get("reviewStatus") == "approved"
            and current.get("promotedRevision") == promoted_revision
            and current.get("approvedFormulaDigest") == approved_formula_digest
        ):
            return admin.PromotionStepResult(
                step="update_community_submission",
                status="skipped_already_approved",
                record_name=record_name,
                detail="already approved",
            )

        if current is None:
            current = {"recordName": record_name}
            self.submissions[record_name] = current
        current["reviewStatus"] = "approved"
        current["promotedRevision"] = promoted_revision
        current["approvedFormulaDigest"] = approved_formula_digest
        return admin.PromotionStepResult(
            step="update_community_submission",
            status="updated",
            record_name=record_name,
            detail="approved",
        )


class FakeSwiftVerifier:
    """テスト用の注入可能 Swift Verifier スタブ。"""

    def __init__(self, *, eligible: bool = True) -> None:
        self.eligible = eligible
        self.received_payloads: list[dict[str, Any]] = []

    def verify(self, payload: dict[str, Any]) -> dict[str, Any]:
        """呼び出しペイロードを記録して決定論的レスポンスを返します。"""
        self.received_payloads.append(payload)
        submission = payload["submission"]
        def_key = admin.compute_definition_key(submission)
        return {
            "eligible": self.eligible,
            "errors": [] if self.eligible else ["insufficientReliabilityGrade"],
            "reliabilityScore": {"grade": "high" if self.eligible else "low"},
            "promotedDefinition": {
                "recordName": admin.compute_master_record_name(def_key),
                "definitionKey": def_key,
                "approvedFormulaDigest": admin.compute_formula_digest(submission),
            },
        }


class PIDMasterAdminTests(unittest.TestCase):
    """管理 CLI の検証・異常検知・Verifier 連携・冪等昇格テスト。"""

    def test_resolve_token_precedence_and_errors(self) -> None:
        """トークンファイル・環境変数・既定パス・エラー境界を検証します。"""
        with tempfile.TemporaryDirectory() as tmpdir:
            root = Path(tmpdir)
            explicit_file = root / "explicit.token"
            explicit_file.write_text("dummy-explicit-value\n", encoding="utf-8")
            default_file = root / "default.token"
            default_file.write_text("dummy-default-value\n", encoding="utf-8")
            empty_file = root / "empty.token"
            empty_file.write_text("   \n", encoding="utf-8")

            self.assertEqual(
                admin.resolve_token(explicit_file, env={"CLOUDKIT_USER_TOKEN": "dummy-env"}, default_token_path=default_file),
                "dummy-explicit-value",
            )
            self.assertEqual(
                admin.resolve_token(None, env={"CLOUDKIT_USER_TOKEN": "dummy-env"}, default_token_path=default_file),
                "dummy-env",
            )
            self.assertEqual(
                admin.resolve_token(None, env={}, default_token_path=default_file),
                "dummy-default-value",
            )
            self.assertIsNone(
                admin.resolve_token(None, env={}, default_token_path=root / "missing.token", require_token=False)
            )
            with self.assertRaises(admin.AdminCLIError):
                admin.resolve_token(root / "missing.token")
            with self.assertRaises(admin.AdminCLIError):
                admin.resolve_token(empty_file)
            with self.assertRaises(admin.AdminCLIError):
                admin.resolve_token(None, env={}, default_token_path=root / "missing.token", require_token=True)

    def test_ns5_prohibited_patterns_and_false_positive_avoidance(self) -> None:
        """NS-5 禁止ドメイン・単語境界・生コマンド・制御文字検出と誤検知回避を検証します。"""
        clean = make_valid_submission(
            displayName="Toyota GR86 AT Oil Temp (OBD2)",
            notes="Logged at 3000rpm using autobody sensor; bobdb-like typo ok; obdii ok.",
            sourceURI="https://example.org/obd2/gr86-at-temp",
        )
        self.assertEqual(admin.inspect_prohibited_content(clean), [])

        # 禁止ドメイン・単語境界 \bobdb\b
        for uri in (
            "https://github.com/obdb/Subaru-BRZ",
            "https://raw.githubusercontent.com/obdb/foo/main/pid.json",
            "https://obdb.org/models/zd8",
        ):
            violations = admin.inspect_prohibited_content(make_valid_submission(sourceURI=uri))
            self.assertTrue(violations, msg=f"expected violation for {uri}")

        word_violation = admin.inspect_prohibited_content(
            make_valid_submission(notes="Copied from OBDb reference table")
        )
        self.assertEqual([v.rule for v in word_violation], ["obdb_word"])

        # 生コマンド AT / STPX 検出
        for cmd_text in ("ATZ", "ATSH7E0", "ATCRA 7E8", "ATSP6", "ATE0", "STPX h:7E0, d:221001"):
            cmd_violations = admin.inspect_prohibited_content(
                make_valid_submission(notes=f"Send {cmd_text} first")
            )
            self.assertTrue(cmd_violations, msg=f"expected raw command violation for {cmd_text}")

        formula_cmd = admin.inspect_prohibited_content(make_valid_submission(formula="AT + A"))
        self.assertEqual([v.rule for v in formula_cmd], ["formula_raw_command"])

        # 制御文字検出
        ctrl_violation = admin.inspect_prohibited_content(
            make_valid_submission(notes="line1\nline2")
        )
        self.assertEqual([v.rule for v in ctrl_violation], ["control_character"])

    def test_mf2_c5_anomaly_detection_bursts_and_future_skew(self) -> None:
        """C-5 未来日時 (+24h 境界) と MF-2 短時間バースト・複数指紋集中を検証します。"""
        now = datetime(2026, 12, 26, 12, 0, 0, tzinfo=timezone.utc)

        # +24h ちょうどは許容、+24h + 1s は未来日時警告
        boundary_reports = [
            {
                "recordName": "prep-boundary-ok",
                "reporterFingerprint": "fp-1",
                "reportOutcome": "successValid",
                "hasReferenceMeterVerification": True,
                "reportedAt": admin.format_iso8601_utc(now + timedelta(hours=24)),
            },
            {
                "recordName": "prep-future-bad",
                "reporterFingerprint": "fp-2",
                "reportOutcome": "successValid",
                "hasReferenceMeterVerification": False,
                "reportedAt": admin.format_iso8601_utc(now + timedelta(hours=24, seconds=1)),
            },
        ]
        future_warnings = admin.detect_reliability_anomalies(boundary_reports, reference_now=now)
        self.assertEqual([w.code for w in future_warnings], ["future_timestamp_skew"])
        self.assertEqual(future_warnings[0].affected_records, ("prep-future-bad",))

        # 同一 reporterFingerprint の 60 分以内 3 件バースト
        burst_reports = [
            {
                "recordName": f"prep-b{idx}",
                "reporterFingerprint": "fp-burst",
                "reportOutcome": "successValid",
                "reportedAt": admin.format_iso8601_utc(now - timedelta(minutes=idx * 10)),
            }
            for idx in range(3)
        ]
        burst_warnings = admin.detect_reliability_anomalies(burst_reports, reference_now=now)
        self.assertEqual([w.code for w in burst_warnings], ["same_reporter_burst"])
        self.assertEqual(burst_warnings[0].affected_reporters, ("fp-burst",))

        # 10 分以内に 5 独立指紋の集中 (Sybil 疑い) + 非成功時の参照器フラグ警告
        coordinated_reports = [
            {
                "recordName": f"prep-c{idx}",
                "reporterFingerprint": f"fp-c-{idx}",
                "reportOutcome": "timeout" if idx == 0 else "successValid",
                "hasReferenceMeterVerification": idx == 0,
                "reportedAt": admin.format_iso8601_utc(now - timedelta(minutes=idx * 2)),
            }
            for idx in range(5)
        ]
        coord_warnings = admin.detect_reliability_anomalies(coordinated_reports, reference_now=now)
        codes = {w.code for w in coord_warnings}
        self.assertEqual(codes, {"coordinated_fingerprint_burst", "non_success_reference_meter_claim"})

    def test_subprocess_swift_verifier_json_io(self) -> None:
        """Swift Verifier サブプロセスの JSON stdin/stdout 契約とエラー処理を検証します。"""
        with tempfile.TemporaryDirectory() as tmpdir:
            script = Path(tmpdir) / "mock_verifier.py"
            script.write_text(
                "#!/usr/bin/env python3\n"
                "import json, sys\n"
                "data = json.load(sys.stdin)\n"
                "sub = data['submission']\n"
                "print(json.dumps({'eligible': sub['service'] == 0x22, 'errors': []}))\n",
                encoding="utf-8",
            )
            script.chmod(script.stat().st_mode | stat.S_IEXEC)

            verifier = admin.SubprocessSwiftVerifier(script)
            result = verifier.verify({"submission": make_valid_submission(), "reports": []})
            self.assertTrue(result["eligible"])

            bad_script = Path(tmpdir) / "bad_verifier.py"
            bad_script.write_text("#!/usr/bin/env python3\nimport sys; sys.exit(2)\n", encoding="utf-8")
            bad_script.chmod(bad_script.stat().st_mode | stat.S_IEXEC)
            with self.assertRaises(admin.AdminCLIError):
                admin.SubprocessSwiftVerifier(bad_script).verify({"submission": {}})

            with self.assertRaises(admin.AdminCLIError):
                admin.SubprocessSwiftVerifier(Path(tmpdir) / "nonexistent").verify({})

    def test_two_step_promotion_idempotent_retry_on_step2_failure(self) -> None:
        """SF-1 Step 1 成功→Step 2 失敗→再実行での冪等リカバリを検証します。"""
        submission = make_valid_submission()
        reports = [
            {
                "recordName": f"prep-{idx}",
                "reporterFingerprint": f"fp-{idx}",
                "reportOutcome": "successValid",
                "hasReferenceMeterVerification": idx == 0,
                "observedSampleCount": 20,
                "reportedFormulaDigest": admin.compute_formula_digest(submission),
                "reportedAt": "2026-12-25T12:00:00Z",
            }
            for idx in range(3)
        ]
        backend = FakeCloudKitBackend(submissions=[submission], reports=reports, fail_step2_once=True)
        verifier = FakeSwiftVerifier(eligible=True)
        now = datetime(2026, 12, 26, 12, 0, 0, tzinfo=timezone.utc)

        # 1 回目: Step 1 作成成功、Step 2 失敗で途中状態返却
        first = admin.promote_submission_idempotent(
            backend,
            verifier,
            submission=submission,
            reports=reports,
            promoted_revision=12,
            reference_now=now,
        )
        self.assertFalse(first.completed)
        self.assertEqual([s.status for s in first.steps], ["created"])
        self.assertIsNotNone(first.recovery_hint)
        self.assertIn(first.master_record_name, backend.masters)

        # 2 回目（リトライ）: Step 1 は重複スキップ、Step 2 が完了
        second = admin.promote_submission_idempotent(
            backend,
            verifier,
            submission=submission,
            reports=reports,
            promoted_revision=12,
            reference_now=now,
        )
        self.assertTrue(second.completed)
        self.assertEqual([s.status for s in second.steps], ["skipped_existing", "updated"])
        self.assertEqual(backend.submissions[submission["recordName"]]["reviewStatus"], "approved")
        self.assertEqual(backend.submissions[submission["recordName"]]["promotedRevision"], 12)

        # 3 回目（冪等確認）: Step 1 / Step 2 ともスキップで正常終了
        third = admin.promote_submission_idempotent(
            backend,
            verifier,
            submission=backend.submissions[submission["recordName"]],
            reports=reports,
            promoted_revision=12,
            reference_now=now,
        )
        self.assertTrue(third.completed)
        self.assertEqual([s.status for s in third.steps], ["skipped_existing", "skipped_already_approved"])

    def test_promotion_blocks_violations_and_unacknowledged_warnings(self) -> None:
        """NS-5 違反・未確認警告・Swift Verifier 不適格時に昇格が阻止されることを検証します。"""
        now = datetime(2026, 12, 26, 12, 0, 0, tzinfo=timezone.utc)
        verifier = FakeSwiftVerifier(eligible=True)
        backend = FakeCloudKitBackend()

        # NS-5 違反
        bad_sub = make_valid_submission(sourceURI="https://github.com/obdb/BRZ")
        with self.assertRaises(admin.AdminCLIError):
            admin.promote_submission_idempotent(
                backend, verifier, submission=bad_sub, reports=[], promoted_revision=1, reference_now=now
            )

        # 未来日時警告ありで acknowledge なし → 保留、あり → 昇格実行
        warn_reports = [
            {
                "recordName": "prep-skew",
                "reporterFingerprint": "fp-skew",
                "reportOutcome": "successValid",
                "reportedAt": admin.format_iso8601_utc(now + timedelta(hours=30)),
            }
        ]
        good_sub = make_valid_submission()
        with self.assertRaises(admin.AdminCLIError):
            admin.promote_submission_idempotent(
                backend, verifier, submission=good_sub, reports=warn_reports, promoted_revision=2, reference_now=now
            )

        allowed = admin.promote_submission_idempotent(
            backend,
            verifier,
            submission=good_sub,
            reports=warn_reports,
            promoted_revision=2,
            acknowledge_warnings=True,
            reference_now=now,
        )
        self.assertTrue(allowed.completed)

        # Verifier 不適格
        with self.assertRaises(admin.AdminCLIError):
            admin.promote_submission_idempotent(
                backend,
                FakeSwiftVerifier(eligible=False),
                submission=good_sub,
                reports=[],
                promoted_revision=3,
                reference_now=now,
            )

    def test_cktool_backend_uses_env_token_and_handles_pagination(self) -> None:
        """CKToolBackend が引数へトークンを出さず環境変数渡し・ページネーションすることを検証します。"""
        recorded_calls: list[tuple[list[str], dict[str, str], str | None]] = []

        def fake_runner(
            args: list[str],
            *,
            input: str | None = None,
            env: dict[str, str] | None = None,
            **_: Any,
        ) -> subprocess.CompletedProcess[str]:
            recorded_calls.append((args, dict(env or {}), input))
            if "query-records" in args:
                if "--continuation-token" not in args:
                    body = {
                        "records": [{"recordName": "csub-1", "fields": {"vehicleModelCode": {"value": "ZD8"}}}],
                        "continuationToken": "page-2",
                    }
                else:
                    body = {
                        "records": [{"recordName": "csub-2", "fields": {"vehicleModelCode": {"value": "ZN8"}}}],
                    }
                return subprocess.CompletedProcess(args=args, returncode=0, stdout=json.dumps(body), stderr="")
            return subprocess.CompletedProcess(args=args, returncode=0, stdout="{}", stderr="")

        backend = admin.CKToolBackend(
            environment="development",
            token="dummy-env-token",
            runner=fake_runner,
        )
        rows = backend.query_records("CommunityPIDSubmission", filters=["reviewStatus == 'pending'"])
        self.assertEqual([row["recordName"] for row in rows], ["csub-1", "csub-2"])
        self.assertEqual([row["vehicleModelCode"] for row in rows], ["ZD8", "ZN8"])
        for args, env, _ in recorded_calls:
            self.assertNotIn("--token", args)
            self.assertEqual(env.get("CLOUDKIT_USER_TOKEN"), "dummy-env-token")

        # upsert_pid_master_definition: 新規作成 → 既存スキップ → recordName 衝突エラー
        sub = make_valid_submission()
        digest = admin.compute_formula_digest(sub)
        master_fields = admin.build_master_fields_from_submission(
            sub, promoted_revision=7, approved_formula_digest=digest
        )
        master_name = admin.compute_master_record_name(admin.compute_definition_key(sub))

        def upsert_runner(
            args: list[str],
            *,
            input: str | None = None,
            env: dict[str, str] | None = None,
            **_: Any,
        ) -> subprocess.CompletedProcess[str]:
            recorded_calls.append((args, dict(env or {}), input))
            if "query-records" in args:
                return subprocess.CompletedProcess(args=args, returncode=0, stdout=json.dumps({"records": []}), stderr="")
            return subprocess.CompletedProcess(args=args, returncode=0, stdout="{}", stderr="")

        create_backend = admin.CKToolBackend(token="dummy-env-token", runner=upsert_runner)
        created = create_backend.upsert_pid_master_definition(master_name, master_fields)
        self.assertEqual(created.status, "created")
        stdin_payload = json.loads(recorded_calls[-1][2] or "{}")
        self.assertEqual(stdin_payload["originKind"], {"type": "stringType", "value": "communityApproved"})
        self.assertEqual(stdin_payload["approvedFormulaDigest"], {"type": "stringType", "value": digest})

        def existing_runner(args: list[str], **_: Any) -> subprocess.CompletedProcess[str]:
            body = {
                "records": [
                    {
                        "recordName": master_name,
                        "fields": {
                            "approvedFormulaDigest": {"value": digest},
                            "revision": {"value": 7},
                        },
                    }
                ]
            }
            return subprocess.CompletedProcess(args=args, returncode=0, stdout=json.dumps(body), stderr="")

        skip_backend = admin.CKToolBackend(token="dummy-env-token", runner=existing_runner)
        skipped = skip_backend.upsert_pid_master_definition(master_name, master_fields)
        self.assertEqual(skipped.status, "skipped_existing")

        with self.assertRaises(admin.AdminCLIError):
            skip_backend.upsert_pid_master_definition("pidm-other-name", master_fields)

        # update_submission_approved: 既に承認済みならスキップ、未承認かつ handler なしはガイド付きエラー
        def approved_sub_runner(args: list[str], **_: Any) -> subprocess.CompletedProcess[str]:
            body = {
                "records": [
                    {
                        "recordName": sub["recordName"],
                        "fields": {
                            "reviewStatus": {"value": "approved"},
                            "promotedRevision": {"value": 7},
                            "approvedFormulaDigest": {"value": digest},
                        },
                    }
                ]
            }
            return subprocess.CompletedProcess(args=args, returncode=0, stdout=json.dumps(body), stderr="")

        approved_backend = admin.CKToolBackend(token="dummy-env-token", runner=approved_sub_runner)
        step2_skip = approved_backend.update_submission_approved(
            sub["recordName"], promoted_revision=7, approved_formula_digest=digest
        )
        self.assertEqual(step2_skip.status, "skipped_already_approved")

        with self.assertRaises(admin.AdminCLIError):
            create_backend.update_submission_approved(
                sub["recordName"], promoted_revision=7, approved_formula_digest=digest
            )

        def fail_runner(args: list[str], **_: Any) -> subprocess.CompletedProcess[str]:
            return subprocess.CompletedProcess(args=args, returncode=1, stdout="", stderr="auth failed")

        with self.assertRaises(admin.AdminCLIError):
            admin.CKToolBackend(token="dummy-env-token", runner=fail_runner).query_records("CommunityPIDSubmission")

    def test_cli_main_subcommands_review_verify_promote(self) -> None:
        """review / verify / promote サブコマンドの終了コードと JSON 出力を検証します。"""
        sub = make_valid_submission()
        backend = FakeCloudKitBackend(submissions=[sub], reports=[])
        verifier = FakeSwiftVerifier(eligible=True)

        stdout_buf = io.StringIO()
        with contextlib.redirect_stdout(stdout_buf):
            code = admin.main(["review", "--with-verifier"], backend=backend, verifier=verifier)
        self.assertEqual(code, 0)
        review_json = json.loads(stdout_buf.getvalue())
        self.assertEqual(review_json["count"], 1)

        with tempfile.TemporaryDirectory() as tmpdir:
            sub_path = Path(tmpdir) / "sub.json"
            rep_path = Path(tmpdir) / "rep.json"
            sub_path.write_text(json.dumps(sub), encoding="utf-8")
            rep_path.write_text("[]", encoding="utf-8")

            stdout_buf = io.StringIO()
            with contextlib.redirect_stdout(stdout_buf):
                code = admin.main(
                    ["verify", "--submission-file", str(sub_path), "--reports-file", str(rep_path)],
                    backend=backend,
                    verifier=verifier,
                )
            self.assertEqual(code, 0)
            self.assertTrue(json.loads(stdout_buf.getvalue())["eligible"])

            stdout_buf = io.StringIO()
            with contextlib.redirect_stdout(stdout_buf):
                code = admin.main(
                    ["verify", "--submission-file", str(sub_path)],
                    backend=backend,
                    verifier=FakeSwiftVerifier(eligible=False),
                )
            self.assertEqual(code, 2)
            self.assertFalse(json.loads(stdout_buf.getvalue())["eligible"])

        stdout_buf = io.StringIO()
        with contextlib.redirect_stdout(stdout_buf):
            code = admin.main(
                ["promote", "--submission-record-name", sub["recordName"], "--revision", "5"],
                backend=backend,
                verifier=verifier,
            )
        self.assertEqual(code, 0)
        promote_json = json.loads(stdout_buf.getvalue())
        self.assertTrue(promote_json["completed"])

        # Step 2 失敗時は exit code 3
        failing_backend = FakeCloudKitBackend(submissions=[make_valid_submission()], reports=[], fail_step2_once=True)
        stdout_buf = io.StringIO()
        with contextlib.redirect_stdout(stdout_buf):
            code = admin.main(
                ["promote", "--submission-record-name", sub["recordName"], "--revision", "6"],
                backend=failing_backend,
                verifier=verifier,
            )
        self.assertEqual(code, 3)
        self.assertFalse(json.loads(stdout_buf.getvalue())["completed"])

        # 未存在レコードは AdminCLIError -> exit code 1
        stderr_buf = io.StringIO()
        with contextlib.redirect_stderr(stderr_buf):
            code = admin.main(
                ["verify", "--submission-record-name", "csub-missing"],
                backend=backend,
                verifier=verifier,
            )
        self.assertEqual(code, 1)
        self.assertIn("error", json.loads(stderr_buf.getvalue()))

    def test_filter_injection_rejection(self) -> None:
        """cktool --filters へ渡す definition_key / model_code / submission_id の不正文字拒否を検証します。"""
        self.assertEqual(admin.validate_filter_value("ZD8", "vehicleModelCode"), "ZD8")
        self.assertEqual(
            admin.validate_filter_value("s34-p4137-h2016-mZD8-tMT-yf2022-yt2026-vZD8", "definitionKey"),
            "s34-p4137-h2016-mZD8-tMT-yf2022-yt2026-vZD8",
        )

        for malicious in ("", "ZD8' OR '1'=='1", "ZD8 ", "ZD8\n", "ZD8==1", "ZD8!=1", "ZD8;drop"):
            with self.assertRaises(admin.AdminCLIError, msg=f"should reject {malicious!r}"):
                admin.validate_filter_value(malicious, "testField")

        # CKToolBackend.upsert_pid_master_definition は不正 model_code で cktool 呼び出し前に拒否する
        called = False

        def fail_if_called(*_: Any, **__: Any) -> subprocess.CompletedProcess[str]:
            nonlocal called
            called = True
            return subprocess.CompletedProcess(args=[], returncode=0, stdout="{}", stderr="")

        backend = admin.CKToolBackend(token="dummy-token", runner=fail_if_called)
        bad_fields = admin.build_master_fields_from_submission(
            make_valid_submission(vehicleModelCode="ZD8' OR '1"),
            promoted_revision=1,
            approved_formula_digest="abc",
        )
        with self.assertRaises(admin.AdminCLIError):
            backend.upsert_pid_master_definition("pidm-bad", bad_fields)
        self.assertFalse(called)

        # review_pending_submissions は不正 definitionKey で信頼性報告クエリ前に拒否する
        injected_sub = make_valid_submission(definitionKey="s34-p1' OR reviewStatus != 'x")
        review_backend = FakeCloudKitBackend(submissions=[injected_sub], reports=[])
        with self.assertRaises(admin.AdminCLIError):
            admin.review_pending_submissions(review_backend)

        # _load_submission_and_reports も不正 submission_record_name を拒否する
        stderr_buf = io.StringIO()
        with contextlib.redirect_stderr(stderr_buf):
            code = admin.main(
                ["verify", "--submission-record-name", "csub-bad' OR '1"],
                backend=review_backend,
                verifier=FakeSwiftVerifier(eligible=True),
            )
        self.assertEqual(code, 1)
        self.assertIn("error", json.loads(stderr_buf.getvalue()))

    def test_formula_digest_float_normalization_and_verifier_parity(self) -> None:
        """minimumValue / maximumValue の整数・小数正規化と Swift Verifier のダイジェスト一致を検証します。"""
        int_sub = make_valid_submission(
            canonicalMetricKey="engine_oil_temperature",
            minimumValue=0,
            maximumValue=100,
            requiredByteCount=1,
            formula="A - 40",
            unit="°C",
        )
        float_sub = make_valid_submission(
            canonicalMetricKey="engine_oil_temperature",
            minimumValue=0.0,
            maximumValue=100.0,
            requiredByteCount=1,
            formula="A - 40",
            unit="°C",
        )

        int_digest = admin.compute_formula_digest(int_sub)
        float_digest = admin.compute_formula_digest(float_sub)
        self.assertEqual(int_digest, float_digest)

        expected_canonical = (
            '{"formula":"A - 40","maximumValue":100.0,"minimumValue":0.0,"requiredByteCount":1,"unit":"°C"}'
        )
        self.assertEqual(int_digest, hashlib.sha256(expected_canonical.encode("utf-8")).hexdigest())

        # 非有限値・bool・None は null 扱い
        null_sub = make_valid_submission(minimumValue=float("inf"), maximumValue=True, requiredByteCount=1, formula="A", unit="")
        expected_null = '{"formula":"A","maximumValue":null,"minimumValue":null,"requiredByteCount":1,"unit":""}'
        self.assertEqual(admin.compute_formula_digest(null_sub), hashlib.sha256(expected_null.encode("utf-8")).hexdigest())

        # Swift Verifier ビルド済みバイナリが存在する場合は整数境界値の完全一致を突合
        verifier_root = Path(__file__).resolve().parents[1] / "Verifier" / ".build"
        candidate_bins = [
            verifier_root / "debug" / "PIDMasterVerifier",
            verifier_root / "release" / "PIDMasterVerifier",
        ]
        built_bin = next((path for path in candidate_bins if path.is_file()), None)
        if built_bin is not None:
            verifier = admin.SubprocessSwiftVerifier(built_bin)
            reports = [
                {
                    "recordName": f"prep-{idx}",
                    "reporterFingerprint": f"fp-{idx}",
                    "reportOutcome": "successValid",
                    "hasReferenceMeterVerification": idx == 0,
                    "observedSampleCount": 10,
                    "reportedFormulaDigest": int_digest,
                    "reportedAt": "2026-12-25T12:00:00Z",
                }
                for idx in range(3)
            ]
            result = verifier.verify(
                {
                    "submission": int_sub,
                    "reports": reports,
                    "isAdminApproved": True,
                    "referenceNow": "2026-12-26T12:00:00Z",
                }
            )
            self.assertTrue(result["eligible"], msg=result)
            self.assertEqual(result["promotedDefinition"]["approvedFormulaDigest"], int_digest)

    def test_build_master_fields_propagates_category(self) -> None:
        """build_master_fields_from_submission が category を引き継ぎ空値は None 化することを検証します。"""
        with_category = make_valid_submission(category="thermalManagement")
        fields = admin.build_master_fields_from_submission(
            with_category, promoted_revision=3, approved_formula_digest="digest-1"
        )
        self.assertEqual(fields["category"], "thermalManagement")
        ck_payload = admin._to_cktool_fields_payload(fields)
        self.assertEqual(ck_payload["category"], {"type": "stringType", "value": "thermalManagement"})

        for empty_value in (None, "", "   "):
            without_category = make_valid_submission(category=empty_value)
            empty_fields = admin.build_master_fields_from_submission(
                without_category, promoted_revision=3, approved_formula_digest="digest-1"
            )
            self.assertIsNone(empty_fields["category"])
            self.assertNotIn("category", admin._to_cktool_fields_payload(empty_fields))


if __name__ == "__main__":
    unittest.main()
