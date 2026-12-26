#!/usr/bin/env python3
"""ProjectZD8 Public DB のコミュニティ PID 投稿審査・検証・昇格管理 CLI。"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import re
import subprocess
import sys
import unicodedata
from dataclasses import dataclass, field
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any, Callable, Protocol, Sequence

DEFAULT_TEAM_ID = "Q6P6UR9XJG"
DEFAULT_CONTAINER_ID = "iCloud.Ryokugyoku.ProjectZD8"
DEFAULT_ENVIRONMENT = "development"
DEFAULT_TOKEN_PATH = Path.home() / ".config" / "projectzd8" / "cktool.token"
DEFAULT_VERIFIER_PATH = (
    Path(__file__).resolve().parent
    / "Verifier"
    / ".build"
    / "release"
    / "PIDMasterVerifier"
)

FUTURE_SKEW_TOLERANCE_SECONDS = 86_400
MAX_LOOKBACK_DAYS = 365
BURST_WINDOW_SECONDS = 3_600
SAME_REPORTER_BURST_THRESHOLD = 3
COORDINATED_WINDOW_SECONDS = 600
COORDINATED_REPORTER_THRESHOLD = 5

# NS-5: 単語境界・ドメイン正規表現（通常の車両技術用語への誤検知を回避）
PROHIBITED_EXTERNAL_PATTERNS: tuple[tuple[str, re.Pattern[str]], ...] = (
    ("github_obdb", re.compile(r"github\.com/obdb", re.IGNORECASE)),
    ("raw_github_obdb", re.compile(r"raw\.githubusercontent\.com/obdb", re.IGNORECASE)),
    ("obdb_org", re.compile(r"obdb\.org", re.IGNORECASE)),
    ("obdb_word", re.compile(r"\bobdb\b", re.IGNORECASE)),
)

# ELM327 / STN 生コマンドパターン（"AT車" や "at 3000rpm" の誤検知を回避）
RAW_COMMAND_PATTERNS: tuple[tuple[str, re.Pattern[str]], ...] = (
    ("stpx_command", re.compile(r"\bSTPX\b", re.IGNORECASE)),
    (
        "elm327_at_command",
        re.compile(
            r"\bAT\s*(?:Z|E[01]|L[01]|H[01]|S[01]|AL|BI|DP|RV|WS|MA|MR|BD|"
            r"SP[0-9A-F]{1,2}|SH\s*[0-9A-F]{3,8}|CRA\s*[0-9A-F]{3,8}|"
            r"CF\s*[0-9A-F]{3,8}|CM\s*[0-9A-F]{3,8}|ST\s*[0-9A-F]{2})\b",
            re.IGNORECASE,
        ),
    ),
)

FORMULA_RAW_COMMAND_PATTERN = re.compile(r"\b(?:AT|STPX)\b", re.IGNORECASE)
SAFE_FILTER_VALUE_PATTERN = re.compile(r"^[A-Za-z0-9_-]+$")


class AdminCLIError(Exception):
    """管理 CLI 実行中の検証・構成・外部ツール連携エラー。"""


@dataclass(frozen=True)
class InspectionViolation:
    """NS-5 禁止パターン・生コマンド・制御文字検査の違反詳細。"""

    field: str
    rule: str
    detail: str

    def to_dict(self) -> dict[str, str]:
        """辞書表現へ変換します。"""
        return {"field": self.field, "rule": self.rule, "detail": self.detail}


@dataclass(frozen=True)
class AnomalyWarning:
    """MF-2 / C-5 信頼性報告の異常検知警告。"""

    code: str
    severity: str
    message: str
    affected_reporters: tuple[str, ...] = ()
    affected_records: tuple[str, ...] = ()

    def to_dict(self) -> dict[str, Any]:
        """辞書表現へ変換します。"""
        return {
            "code": self.code,
            "severity": self.severity,
            "message": self.message,
            "affectedReporters": list(self.affected_reporters),
            "affectedRecords": list(self.affected_records),
        }


@dataclass(frozen=True)
class PromotionStepResult:
    """非原子 2 ステップ昇格の各ステップ実行結果。"""

    step: str
    status: str
    record_name: str
    detail: str

    def to_dict(self) -> dict[str, str]:
        """辞書表現へ変換します。"""
        return {
            "step": self.step,
            "status": self.status,
            "recordName": self.record_name,
            "detail": self.detail,
        }


@dataclass(frozen=True)
class PromotionResult:
    """2 ステップ昇格全体の実行結果。"""

    submission_record_name: str
    master_record_name: str
    promoted_revision: int
    approved_formula_digest: str
    steps: tuple[PromotionStepResult, ...]
    completed: bool
    recovery_hint: str | None = None

    def to_dict(self) -> dict[str, Any]:
        """辞書表現へ変換します。"""
        payload: dict[str, Any] = {
            "submissionRecordName": self.submission_record_name,
            "masterRecordName": self.master_record_name,
            "promotedRevision": self.promoted_revision,
            "approvedFormulaDigest": self.approved_formula_digest,
            "steps": [step.to_dict() for step in self.steps],
            "completed": self.completed,
        }
        if self.recovery_hint is not None:
            payload["recoveryHint"] = self.recovery_hint
        return payload


class CloudKitAdminBackend(Protocol):
    """CloudKit Public DB 操作バックエンドの抽象プロトコル。"""

    def query_records(
        self,
        record_type: str,
        *,
        filters: Sequence[str] = (),
        sort_by: Sequence[str] = (),
        limit: int = 200,
    ) -> list[dict[str, Any]]:
        """レコード種別をクエリして正規化済みレコード配列を返します。"""

    def upsert_pid_master_definition(
        self,
        record_name: str,
        fields: dict[str, Any],
    ) -> PromotionStepResult:
        """PIDMasterDefinition を決定論 recordName で冪等 upsert します。"""

    def update_submission_approved(
        self,
        record_name: str,
        *,
        promoted_revision: int,
        approved_formula_digest: str,
    ) -> PromotionStepResult:
        """CommunityPIDSubmission の審査状態を承認済みへ更新します。"""


class SwiftVerifierRunner(Protocol):
    """Swift 検証ランナー呼び出しプロトコル。"""

    def verify(self, payload: dict[str, Any]) -> dict[str, Any]:
        """検証用 JSON を Swift 検証ランナーへ渡し、判定 JSON を返します。"""


def parse_iso8601_utc(value: str) -> datetime:
    """ISO-8601 日時文字列を UTC aware datetime へ変換します。"""
    normalized = value.strip()
    if normalized.endswith("Z"):
        normalized = normalized[:-1] + "+00:00"
    parsed = datetime.fromisoformat(normalized)
    if parsed.tzinfo is None:
        return parsed.replace(tzinfo=timezone.utc)
    return parsed.astimezone(timezone.utc)


def format_iso8601_utc(value: datetime) -> str:
    """datetime を UTC ISO-8601（Z 終端）文字列へ整形します。"""
    utc_value = value.astimezone(timezone.utc) if value.tzinfo else value.replace(tzinfo=timezone.utc)
    return utc_value.strftime("%Y-%m-%dT%H:%M:%SZ")


def resolve_token(
    token_file: Path | None = None,
    *,
    env: dict[str, str] | None = None,
    default_token_path: Path = DEFAULT_TOKEN_PATH,
    require_token: bool = True,
) -> str | None:
    """管理者認証トークンをファイルまたは環境変数から非コミット前提で解決します。"""
    target_env = os.environ if env is None else env
    if token_file is not None:
        resolved = token_file.expanduser()
        if not resolved.is_file():
            raise AdminCLIError(f"トークンファイルが見つかりません: {resolved}")
        token = resolved.read_text(encoding="utf-8").strip()
        if not token:
            raise AdminCLIError(f"トークンファイルが空です: {resolved}")
        return token

    for env_key in ("CLOUDKIT_USER_TOKEN", "CLOUDKIT_MANAGEMENT_TOKEN"):
        candidate = target_env.get(env_key, "").strip()
        if candidate:
            return candidate

    expanded_default = default_token_path.expanduser()
    if expanded_default.is_file():
        token = expanded_default.read_text(encoding="utf-8").strip()
        if token:
            return token

    if require_token:
        raise AdminCLIError(
            "CloudKit トークンが未設定です。CLOUDKIT_USER_TOKEN 環境変数、"
            f"--token-file、または {DEFAULT_TOKEN_PATH} に配置してください。"
        )
    return None


def compute_definition_key(submission: dict[str, Any]) -> str:
    """OBDPIDDefinition.definitionKey と同一の 8 列正規化キーを生成します。"""
    service = int(submission["service"])
    pid = int(submission["pid"])
    header_raw = submission.get("header")
    header_key = int(header_raw) if header_raw is not None else -1
    model_code = str(submission.get("vehicleModelCode") or "").strip().upper()
    transmission = str(submission.get("transmissionType") or "ANY").strip()
    year_from_raw = submission.get("modelYearFrom")
    year_from = int(year_from_raw) if year_from_raw is not None else -1
    year_to_raw = submission.get("modelYearTo")
    year_to = int(year_to_raw) if year_to_raw is not None else -1
    vin_prefix = str(submission.get("vinPrefix") or "").strip().upper()
    return (
        f"s{service}-p{pid}-h{header_key}-m{model_code}"
        f"-t{transmission}-yf{year_from}-yt{year_to}-v{vin_prefix}"
    )


def compute_master_record_name(definition_key: str) -> str:
    """8 列正規化キーから CloudKitPublicPIDMasterStore 互換の pidm-<sha256> を導出します。"""
    digest = hashlib.sha256(definition_key.encode("utf-8")).hexdigest()
    return f"pidm-{digest}"


def compute_formula_digest(submission: dict[str, Any]) -> str:
    """数式・必要バイト数・単位・値域から正規化数式ダイジェストを生成します。"""
    raw_bytes = submission.get("requiredByteCount")
    required_byte_count = (
        raw_bytes
        if isinstance(raw_bytes, int) and not isinstance(raw_bytes, bool)
        else None
    )
    canonical_payload = {
        "requiredByteCount": required_byte_count,
        "formula": str(submission.get("formula") or "").strip(),
        "unit": str(submission.get("unit") or "").strip(),
        "minimumValue": _normalize_optional_float(submission.get("minimumValue")),
        "maximumValue": _normalize_optional_float(submission.get("maximumValue")),
    }
    encoded = json.dumps(canonical_payload, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(encoded.encode("utf-8")).hexdigest()


def _normalize_optional_float(value: Any) -> float | None:
    """数値（bool 除外）を Swift `Double` 互換の有限 float 表現へ正規化します。"""
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return None
    normalized = float(value)
    if not math.isfinite(normalized):
        return None
    return normalized


def validate_filter_value(value: str, field_name: str = "value") -> str:
    """cktool --filters へ埋め込む値に許可文字（英数字・_・-）のみが含まれることを検証します。"""
    if not isinstance(value, str) or not value or not SAFE_FILTER_VALUE_PATTERN.fullmatch(value):
        raise AdminCLIError(
            f"cktool フィルタ値 '{field_name}' に許可されない文字が含まれています: {value!r}"
        )
    return value


def _build_string_filter(field_name: str, value: str) -> str:
    """許可文字検証済みの cktool 文字列等価フィルタ式を構築します。"""
    validated = validate_filter_value(value, field_name=field_name)
    return f"{field_name} == '{validated}'"


def inspect_prohibited_content(submission: dict[str, Any]) -> list[InspectionViolation]:
    """NS-5 禁止外部 DB パターン・生コマンド・制御文字を検査します。"""
    violations: list[InspectionViolation] = []
    text_fields = ("sourceURI", "displayName", "notes", "nameKey", "formula")

    for field_name in text_fields:
        raw_value = submission.get(field_name)
        if raw_value is None:
            continue
        text = str(raw_value)

        if any(unicodedata.category(ch) == "Cc" for ch in text):
            violations.append(
                InspectionViolation(
                    field=field_name,
                    rule="control_character",
                    detail="制御文字が含まれています。",
                )
            )

        for rule_name, pattern in PROHIBITED_EXTERNAL_PATTERNS:
            if pattern.search(text):
                violations.append(
                    InspectionViolation(
                        field=field_name,
                        rule=rule_name,
                        detail=f"禁止パターン '{pattern.pattern}' に一致しました。",
                    )
                )

        if field_name == "formula":
            if FORMULA_RAW_COMMAND_PATTERN.search(text):
                violations.append(
                    InspectionViolation(
                        field=field_name,
                        rule="formula_raw_command",
                        detail="数式内に AT / STPX コマンド語句が含まれています。",
                    )
                )
            continue

        for rule_name, pattern in RAW_COMMAND_PATTERNS:
            if pattern.search(text):
                violations.append(
                    InspectionViolation(
                        field=field_name,
                        rule=rule_name,
                        detail=f"ELM327/STN 生コマンド疑い '{pattern.pattern}' が検出されました。",
                    )
                )

    return violations


def detect_reliability_anomalies(
    reports: Sequence[dict[str, Any]],
    *,
    reference_now: datetime | None = None,
    same_reporter_threshold: int = SAME_REPORTER_BURST_THRESHOLD,
    coordinated_threshold: int = COORDINATED_REPORTER_THRESHOLD,
) -> list[AnomalyWarning]:
    """MF-2 / C-5: 未来日時超過、同一指紋短時間バースト、複数指紋の異常集中を検知します。"""
    now = reference_now or datetime.now(timezone.utc)
    future_limit = now + timedelta(seconds=FUTURE_SKEW_TOLERANCE_SECONDS)
    warnings: list[AnomalyWarning] = []

    future_records: list[str] = []
    future_reporters: set[str] = set()
    by_reporter: dict[str, list[tuple[datetime, str]]] = {}
    valid_timeline: list[tuple[datetime, str, str]] = []
    ref_claim_mismatch: list[str] = []

    for index, report in enumerate(reports):
        record_id = str(report.get("recordName") or f"report-{index}")
        reporter = str(report.get("reporterFingerprint") or "").strip()
        outcome = str(report.get("reportOutcome") or report.get("outcome") or "")
        has_ref = bool(report.get("hasReferenceMeterVerification", False))
        reported_at_raw = report.get("reportedAt")

        if has_ref and outcome != "successValid":
            ref_claim_mismatch.append(record_id)

        if not reported_at_raw:
            continue
        reported_at = (
            reported_at_raw
            if isinstance(reported_at_raw, datetime)
            else parse_iso8601_utc(str(reported_at_raw))
        )

        if reported_at > future_limit:
            future_records.append(record_id)
            if reporter:
                future_reporters.add(reporter)
            continue

        if reporter:
            by_reporter.setdefault(reporter, []).append((reported_at, record_id))
            valid_timeline.append((reported_at, reporter, record_id))

    if future_records:
        warnings.append(
            AnomalyWarning(
                code="future_timestamp_skew",
                severity="high",
                message=(
                    f"未来日時上限 (+24h) を超過した報告が {len(future_records)} 件あります。"
                    "集計対象から除外済みです。"
                ),
                affected_reporters=tuple(sorted(future_reporters)),
                affected_records=tuple(future_records),
            )
        )

    burst_reporters: list[str] = []
    burst_records: list[str] = []
    for reporter, entries in sorted(by_reporter.items()):
        entries.sort(key=lambda item: item[0])
        if _has_sliding_window_burst([ts for ts, _ in entries], BURST_WINDOW_SECONDS, same_reporter_threshold):
            burst_reporters.append(reporter)
            burst_records.extend(rec for _, rec in entries)

    if burst_reporters:
        warnings.append(
            AnomalyWarning(
                code="same_reporter_burst",
                severity="medium",
                message=(
                    f"同一 reporterFingerprint による {BURST_WINDOW_SECONDS // 60} 分以内の"
                    f"連続投稿 ({same_reporter_threshold} 件以上) を検知しました。"
                ),
                affected_reporters=tuple(burst_reporters),
                affected_records=tuple(burst_records),
            )
        )

    coordinated_reporters = _detect_coordinated_cluster(
        valid_timeline,
        COORDINATED_WINDOW_SECONDS,
        coordinated_threshold,
    )
    if coordinated_reporters:
        warnings.append(
            AnomalyWarning(
                code="coordinated_fingerprint_burst",
                severity="high",
                message=(
                    f"{COORDINATED_WINDOW_SECONDS // 60} 分以内に {len(coordinated_reporters)} 個の"
                    "異なる指紋が異常集中しています (Sybil 疑い)。"
                ),
                affected_reporters=coordinated_reporters,
            )
        )

    if ref_claim_mismatch:
        warnings.append(
            AnomalyWarning(
                code="non_success_reference_meter_claim",
                severity="low",
                message="successValid 以外の報告に参照器確認フラグが付与されています。",
                affected_records=tuple(ref_claim_mismatch),
            )
        )

    return warnings


def _has_sliding_window_burst(timestamps: Sequence[datetime], window_seconds: int, threshold: int) -> bool:
    """ソート済み時刻列の中に指定秒数ウィンドウへ閾値件数以上入る区間があるか判定します。"""
    if len(timestamps) < threshold:
        return False
    left = 0
    window = timedelta(seconds=window_seconds)
    for right in range(len(timestamps)):
        while timestamps[right] - timestamps[left] > window:
            left += 1
        if right - left + 1 >= threshold:
            return True
    return False


def _detect_coordinated_cluster(
    timeline: Sequence[tuple[datetime, str, str]],
    window_seconds: int,
    threshold: int,
) -> tuple[str, ...]:
    """短時間ウィンドウに集中した独立 reporterFingerprint 群を検出します。"""
    if len(timeline) < threshold:
        return ()
    ordered = sorted(timeline, key=lambda item: item[0])
    window = timedelta(seconds=window_seconds)
    left = 0
    for right in range(len(ordered)):
        while ordered[right][0] - ordered[left][0] > window:
            left += 1
        distinct = sorted({item[1] for item in ordered[left : right + 1]})
        if len(distinct) >= threshold:
            return tuple(distinct)
    return ()


class SubprocessSwiftVerifier:
    """Swift 検証ランナー（ZD8Domain 準拠）を subprocess JSON I/O で呼び出すラッパー。"""

    def __init__(
        self,
        verifier_bin: Path | None = None,
        *,
        runner: Callable[..., subprocess.CompletedProcess[str]] = subprocess.run,
    ) -> None:
        self.verifier_bin = verifier_bin or DEFAULT_VERIFIER_PATH
        self._runner = runner

    def verify(self, payload: dict[str, Any]) -> dict[str, Any]:
        """検証ペイロードを JSON で渡し、Swift ランナーの判定 JSON を返します。"""
        if not self.verifier_bin.is_file():
            raise AdminCLIError(
                f"Swift 検証ランナーが見つかりません: {self.verifier_bin}。"
                "Tools/PIDMasterAdmin/Verifier をビルドするか --verifier-bin でパスを指定してください。"
            )
        completed = self._runner(
            [str(self.verifier_bin)],
            input=json.dumps(payload, ensure_ascii=False),
            capture_output=True,
            text=True,
            check=False,
        )
        if completed.returncode != 0:
            stderr = completed.stderr.strip() or "(no stderr)"
            raise AdminCLIError(
                f"Swift 検証ランナーが失敗しました (exit={completed.returncode}): {stderr}"
            )
        try:
            result = json.loads(completed.stdout)
        except json.JSONDecodeError as error:
            raise AdminCLIError(f"Swift 検証ランナーの JSON 出力解析に失敗しました: {error}") from error
        if not isinstance(result, dict):
            raise AdminCLIError("Swift 検証ランナーの出力ルートが JSON オブジェクトではありません。")
        return result


class CKToolBackend:
    """xcrun cktool をサブプロセス経由で呼び出す CloudKit Public DB バックエンド。"""

    def __init__(
        self,
        *,
        team_id: str = DEFAULT_TEAM_ID,
        container_id: str = DEFAULT_CONTAINER_ID,
        environment: str = DEFAULT_ENVIRONMENT,
        token: str | None = None,
        cktool_cmd: Sequence[str] = ("xcrun", "cktool"),
        runner: Callable[..., subprocess.CompletedProcess[str]] = subprocess.run,
        update_handler: Callable[[str, int, str], PromotionStepResult] | None = None,
    ) -> None:
        self.team_id = team_id
        self.container_id = container_id
        self.environment = environment
        self.token = token
        self.cktool_cmd = tuple(cktool_cmd)
        self._runner = runner
        self._update_handler = update_handler

    def query_records(
        self,
        record_type: str,
        *,
        filters: Sequence[str] = (),
        sort_by: Sequence[str] = (),
        limit: int = 200,
    ) -> list[dict[str, Any]]:
        """cktool query-records でレコードをページング取得し、平坦化辞書へ変換します。"""
        records: list[dict[str, Any]] = []
        continuation: str | None = None
        for _ in range(1_000):
            args = [
                *self.cktool_cmd,
                "query-records",
                "--team-id",
                self.team_id,
                "--container-id",
                self.container_id,
                "--environment",
                self.environment,
                "--database-type",
                "public",
                "--record-type",
                record_type,
                "--limit",
                str(limit),
            ]
            for expr in filters:
                args.extend(["--filters", expr])
            for descriptor in sort_by:
                args.extend(["--sort-by", descriptor])
            if continuation:
                args.extend(["--continuation-token", continuation])

            output = self._run_cktool(args)
            payload = json.loads(output) if output.strip() else {}
            raw_records = payload.get("records", [])
            records.extend(_normalize_cktool_record(item) for item in raw_records)
            continuation = payload.get("continuationToken")
            if not continuation:
                break
        return records

    def upsert_pid_master_definition(
        self,
        record_name: str,
        fields: dict[str, Any],
    ) -> PromotionStepResult:
        """既存マスタ照会後に PIDMasterDefinition を冪等に作成します。"""
        model_code = validate_filter_value(str(fields["vehicleModelCode"]), field_name="vehicleModelCode")
        revision = int(fields["revision"])
        digest = str(fields["approvedFormulaDigest"])
        existing = self.query_records(
            "PIDMasterDefinition",
            filters=[_build_string_filter("vehicleModelCode", model_code), f"revision == {revision}"],
            limit=50,
        )
        for record in existing:
            same_name = record.get("recordName") == record_name
            same_digest = record.get("approvedFormulaDigest") == digest
            if same_name and same_digest:
                return PromotionStepResult(
                    step="upsert_pid_master_definition",
                    status="skipped_existing",
                    record_name=record_name,
                    detail="同一 recordName・approvedFormulaDigest・revision の定義が既に存在します。",
                )
            if same_digest and not same_name:
                raise AdminCLIError(
                    f"同内容だが別 recordName ({record.get('recordName')}) の PIDMasterDefinition が存在します。"
                    f"期待値 {record_name} へ CloudKit Console で整理後に再実行してください。"
                )

        cktool_fields = _to_cktool_fields_payload(fields)
        args = [
            *self.cktool_cmd,
            "create-record",
            "--team-id",
            self.team_id,
            "--container-id",
            self.container_id,
            "--environment",
            self.environment,
            "--database-type",
            "public",
            "--record-type",
            "PIDMasterDefinition",
            "--fields-stdin",
        ]
        self._run_cktool(args, stdin_text=json.dumps(cktool_fields, ensure_ascii=False))
        return PromotionStepResult(
            step="upsert_pid_master_definition",
            status="created",
            record_name=record_name,
            detail=(
                "PIDMasterDefinition を作成しました。"
                "cktool create-record 仕様により recordName 固定が必要な場合は Console で確認してください。"
            ),
        )

    def update_submission_approved(
        self,
        record_name: str,
        *,
        promoted_revision: int,
        approved_formula_digest: str,
    ) -> PromotionStepResult:
        """CommunityPIDSubmission の現在値を確認し、未承認であれば承認更新を実行します。"""
        submission_id = validate_filter_value(record_name.removeprefix("csub-"), field_name="submissionID")
        candidates = self.query_records(
            "CommunityPIDSubmission",
            filters=[_build_string_filter("submissionID", submission_id)],
            limit=10,
        )
        for item in candidates:
            if (
                item.get("recordName") == record_name
                and item.get("reviewStatus") == "approved"
                and int(item.get("promotedRevision") or -1) == promoted_revision
                and item.get("approvedFormulaDigest") == approved_formula_digest
            ):
                return PromotionStepResult(
                    step="update_community_submission",
                    status="skipped_already_approved",
                    record_name=record_name,
                    detail="CommunityPIDSubmission は既に目標状態で承認済みです。",
                )

        if self._update_handler is not None:
            return self._update_handler(record_name, promoted_revision, approved_formula_digest)

        raise AdminCLIError(
            "xcrun cktool には既存レコードの update-record サブコマンドが無いため、"
            f"Step 2 (recordName={record_name}: reviewStatus='approved', "
            f"promotedRevision={promoted_revision}, approvedFormulaDigest='{approved_formula_digest}') "
            "を CloudKit Console で反映したあと、同じ promote コマンドを再実行して整合完了を確認してください。"
        )

    def _run_cktool(self, args: Sequence[str], *, stdin_text: str | None = None) -> str:
        """トークンを引数ではなく子プロセス環境変数で渡して cktool を実行します。"""
        env = dict(os.environ)
        if self.token:
            env["CLOUDKIT_USER_TOKEN"] = self.token
        completed = self._runner(
            list(args),
            input=stdin_text,
            capture_output=True,
            text=True,
            env=env,
            check=False,
        )
        if completed.returncode != 0:
            stderr = completed.stderr.strip() or "(no stderr)"
            raise AdminCLIError(f"cktool 実行が失敗しました (exit={completed.returncode}): {stderr}")
        return completed.stdout


def _normalize_cktool_record(raw: dict[str, Any]) -> dict[str, Any]:
    """cktool JSON の {recordName, fields: {k: {value}}} 形式を平坦化辞書へ変換します。"""
    if "fields" not in raw or not isinstance(raw["fields"], dict):
        return dict(raw)
    flat: dict[str, Any] = {}
    if "recordName" in raw:
        flat["recordName"] = raw["recordName"]
    for key, descriptor in raw["fields"].items():
        if isinstance(descriptor, dict) and "value" in descriptor:
            flat[key] = descriptor["value"]
        else:
            flat[key] = descriptor
    return flat


def _to_cktool_fields_payload(fields: dict[str, Any]) -> dict[str, dict[str, Any]]:
    """Python 辞書を cktool --fields-stdin 形式へ変換します。"""
    payload: dict[str, dict[str, Any]] = {}
    for key, value in fields.items():
        if value is None:
            continue
        if isinstance(value, bool):
            payload[key] = {"type": "int64Type", "value": 1 if value else 0}
        elif isinstance(value, int):
            payload[key] = {"type": "int64Type", "value": value}
        elif isinstance(value, float):
            payload[key] = {"type": "doubleType", "value": value}
        else:
            payload[key] = {"type": "stringType", "value": str(value)}
    return payload


def build_master_fields_from_submission(
    submission: dict[str, Any],
    *,
    promoted_revision: int,
    approved_formula_digest: str,
) -> dict[str, Any]:
    """昇格対象 Submission から PIDMasterDefinition の CloudKit フィールド辞書を構築します。"""
    raw_category = submission.get("category")
    category = str(raw_category).strip() if raw_category is not None else ""
    return {
        "vehicleModelCode": str(submission["vehicleModelCode"]).strip().upper(),
        "revision": promoted_revision,
        "service": int(submission["service"]),
        "pid": int(submission["pid"]),
        "header": int(submission["header"]),
        "responseHeader": submission.get("responseHeader"),
        "canonicalMetricKey": submission.get("canonicalMetricKey"),
        "category": category or None,
        "transmissionType": submission.get("transmissionType", "ANY"),
        "modelYearFrom": submission.get("modelYearFrom"),
        "modelYearTo": submission.get("modelYearTo"),
        "vinPrefix": submission.get("vinPrefix"),
        "nameKey": submission.get("nameKey") or "obd.pid.custom.local",
        "requiredByteCount": submission.get("requiredByteCount"),
        "formula": submission.get("formula"),
        "unit": submission.get("unit", ""),
        "minimumValue": submission.get("minimumValue"),
        "maximumValue": submission.get("maximumValue"),
        "priority": int(submission.get("priority", 1)),
        "pollingTier": submission.get("pollingTier", "normal"),
        "verificationStatus": "verified",
        "isDeprecated": 0,
        "originKind": "communityApproved",
        "approvedFormulaDigest": approved_formula_digest,
        "sourceURI": submission["sourceURI"],
        "summaryKey": submission.get("summaryKey", "obd.pid.help.unconfirmed.summary"),
        "highValueKey": submission.get("highValueKey", "obd.pid.help.unconfirmed.high"),
        "lowValueKey": submission.get("lowValueKey", "obd.pid.help.unconfirmed.low"),
        "correlationKey": submission.get("correlationKey", "obd.pid.help.unconfirmed.correlation"),
    }


def review_pending_submissions(
    backend: CloudKitAdminBackend,
    *,
    status: str = "pending",
    limit: int = 200,
    verifier: SwiftVerifierRunner | None = None,
    reference_now: datetime | None = None,
) -> dict[str, Any]:
    """審査対象投稿と関連報告を取得し、NS-5 検査・MF-2/C-5 異常検知・任意検証を実行します。"""
    now = reference_now or datetime.now(timezone.utc)
    submissions = backend.query_records(
        "CommunityPIDSubmission",
        filters=[_build_string_filter("reviewStatus", status)],
        sort_by=["submittedAt DESC"],
        limit=limit,
    )
    items: list[dict[str, Any]] = []
    for submission in submissions:
        definition_key = validate_filter_value(
            str(submission.get("definitionKey") or compute_definition_key(submission)),
            field_name="definitionKey",
        )
        reports = backend.query_records(
            "PIDReliabilityReport",
            filters=[_build_string_filter("definitionKey", definition_key)],
            sort_by=["reportedAt DESC"],
            limit=1_000,
        )
        violations = inspect_prohibited_content(submission)
        anomalies = detect_reliability_anomalies(reports, reference_now=now)
        verifier_result = (
            verifier.verify(
                {
                    "submission": submission,
                    "reports": reports,
                    "isAdminApproved": True,
                    "referenceNow": format_iso8601_utc(now),
                }
            )
            if verifier is not None
            else None
        )
        items.append(
            {
                "recordName": submission.get("recordName"),
                "definitionKey": definition_key,
                "vehicleModelCode": submission.get("vehicleModelCode"),
                "displayName": submission.get("displayName"),
                "reportCount": len(reports),
                "prohibitedViolations": [item.to_dict() for item in violations],
                "anomalyWarnings": [item.to_dict() for item in anomalies],
                "verifierResult": verifier_result,
            }
        )
    return {
        "reviewedAt": format_iso8601_utc(now),
        "statusFilter": status,
        "count": len(items),
        "submissions": items,
    }


def verify_submission_candidate(
    submission: dict[str, Any],
    reports: Sequence[dict[str, Any]],
    verifier: SwiftVerifierRunner,
    *,
    is_admin_approved: bool = True,
    reference_now: datetime | None = None,
) -> dict[str, Any]:
    """NS-5 禁止検査、MF-2/C-5 異常検知、および Swift Verifier の昇格適格性判定を実行します。"""
    now = reference_now or datetime.now(timezone.utc)
    violations = inspect_prohibited_content(submission)
    anomalies = detect_reliability_anomalies(reports, reference_now=now)
    verifier_output = verifier.verify(
        {
            "submission": submission,
            "reports": list(reports),
            "isAdminApproved": is_admin_approved,
            "referenceNow": format_iso8601_utc(now),
        }
    )
    eligible = bool(verifier_output.get("eligible", False)) and not violations
    return {
        "eligible": eligible,
        "prohibitedViolations": [item.to_dict() for item in violations],
        "anomalyWarnings": [item.to_dict() for item in anomalies],
        "verifierResult": verifier_output,
    }


def promote_submission_idempotent(
    backend: CloudKitAdminBackend,
    verifier: SwiftVerifierRunner,
    *,
    submission: dict[str, Any],
    reports: Sequence[dict[str, Any]],
    promoted_revision: int,
    acknowledge_warnings: bool = False,
    reference_now: datetime | None = None,
) -> PromotionResult:
    """SF-1 非原子 2 ステップ昇格（① PIDMasterDefinition upsert → ② Submission 承認更新）を冪等実行します。"""
    if promoted_revision < 1:
        raise AdminCLIError(f"promoted_revision は 1 以上である必要があります: {promoted_revision}")

    verification = verify_submission_candidate(
        submission,
        reports,
        verifier,
        is_admin_approved=True,
        reference_now=reference_now,
    )
    if verification["prohibitedViolations"]:
        raise AdminCLIError("NS-5 禁止パターンまたは制御文字が検出されたため昇格を中止しました。")
    if verification["anomalyWarnings"] and not acknowledge_warnings:
        raise AdminCLIError(
            "異常検知警告が存在するため昇格を保留しました。"
            "精査後に続行する場合は --acknowledge-warnings を指定してください。"
        )
    if not verification["eligible"]:
        raise AdminCLIError(
            f"Swift 検証ランナーにより昇格不可と判定されました: {verification['verifierResult']}"
        )

    submission_record_name = str(submission["recordName"])
    definition_key = compute_definition_key(submission)
    verifier_promoted = verification["verifierResult"].get("promotedDefinition") or {}
    master_record_name = str(
        verifier_promoted.get("recordName") or compute_master_record_name(definition_key)
    )
    approved_formula_digest = str(
        verifier_promoted.get("approvedFormulaDigest") or compute_formula_digest(submission)
    )
    master_fields = dict(
        verifier_promoted.get("fields")
        or build_master_fields_from_submission(
            submission,
            promoted_revision=promoted_revision,
            approved_formula_digest=approved_formula_digest,
        )
    )

    steps: list[PromotionStepResult] = []
    step1 = backend.upsert_pid_master_definition(master_record_name, master_fields)
    steps.append(step1)

    try:
        step2 = backend.update_submission_approved(
            submission_record_name,
            promoted_revision=promoted_revision,
            approved_formula_digest=approved_formula_digest,
        )
        steps.append(step2)
    except AdminCLIError as error:
        return PromotionResult(
            submission_record_name=submission_record_name,
            master_record_name=master_record_name,
            promoted_revision=promoted_revision,
            approved_formula_digest=approved_formula_digest,
            steps=tuple(steps),
            completed=False,
            recovery_hint=(
                f"Step 1 ({master_record_name}) は完了済みです。原因解消後に同一コマンドを再実行してください: {error}"
            ),
        )

    return PromotionResult(
        submission_record_name=submission_record_name,
        master_record_name=master_record_name,
        promoted_revision=promoted_revision,
        approved_formula_digest=approved_formula_digest,
        steps=tuple(steps),
        completed=True,
    )


def _load_submission_and_reports(
    args: argparse.Namespace,
    backend: CloudKitAdminBackend | None,
) -> tuple[dict[str, Any], list[dict[str, Any]]]:
    """ローカル JSON または CloudKit から対象 Submission と Reports を読み込みます。"""
    if getattr(args, "submission_file", None) is not None:
        submission = json.loads(Path(args.submission_file).read_text(encoding="utf-8"))
        reports: list[dict[str, Any]] = []
        if getattr(args, "reports_file", None) is not None:
            loaded = json.loads(Path(args.reports_file).read_text(encoding="utf-8"))
            if not isinstance(loaded, list):
                raise AdminCLIError("--reports-file は JSON 配列である必要があります。")
            reports = loaded
        return submission, reports

    if backend is None:
        raise AdminCLIError("CloudKit バックエンドが初期化されていません。")
    record_name = getattr(args, "submission_record_name", None)
    if not record_name:
        raise AdminCLIError("--submission-record-name または --submission-file の指定が必要です。")

    submission_id = validate_filter_value(record_name.removeprefix("csub-"), field_name="submissionID")
    found = backend.query_records(
        "CommunityPIDSubmission",
        filters=[_build_string_filter("submissionID", submission_id)],
        limit=10,
    )
    matched = [item for item in found if item.get("recordName") == record_name]
    if not matched:
        raise AdminCLIError(f"CommunityPIDSubmission が見つかりません: {record_name}")
    submission = matched[0]
    definition_key = validate_filter_value(
        str(submission.get("definitionKey") or compute_definition_key(submission)),
        field_name="definitionKey",
    )
    reports = backend.query_records(
        "PIDReliabilityReport",
        filters=[_build_string_filter("definitionKey", definition_key)],
        sort_by=["reportedAt DESC"],
        limit=1_000,
    )
    return submission, reports


def build_parser() -> argparse.ArgumentParser:
    """CLI 引数パーサーを構築します。"""
    parser = argparse.ArgumentParser(
        description="ProjectZD8 / RevTorque Insight Public PID Master Admin CLI"
    )
    parser.add_argument("--team-id", default=DEFAULT_TEAM_ID)
    parser.add_argument("--container-id", default=DEFAULT_CONTAINER_ID)
    parser.add_argument("--environment", choices=("development", "production"), default=DEFAULT_ENVIRONMENT)
    parser.add_argument(
        "--token-file",
        type=Path,
        default=None,
        help="非コミットの CloudKit トークンファイルパス（未指定時は環境変数または ~/.config/projectzd8/cktool.token）。",
    )
    parser.add_argument(
        "--verifier-bin",
        type=Path,
        default=None,
        help="Swift 検証ランナー（PIDMasterVerifier）実行ファイルパス。",
    )

    subparsers = parser.add_subparsers(dest="command", required=True)

    review_parser = subparsers.add_parser("review", help="審査待ち投稿の一覧・禁止検査・異常検知を実行します。")
    review_parser.add_argument("--status", default="pending", choices=("pending", "approved", "rejected"))
    review_parser.add_argument("--limit", type=int, default=200)
    review_parser.add_argument("--with-verifier", action="store_true")

    verify_parser = subparsers.add_parser("verify", help="単一投稿を Swift 検証ランナーと異常検知で審査します。")
    verify_parser.add_argument("--submission-record-name")
    verify_parser.add_argument("--submission-file", type=Path)
    verify_parser.add_argument("--reports-file", type=Path)

    promote_parser = subparsers.add_parser("promote", help="適格投稿を 2 ステップ冪等手順で公式マスタへ昇格します。")
    promote_parser.add_argument("--submission-record-name")
    promote_parser.add_argument("--submission-file", type=Path)
    promote_parser.add_argument("--reports-file", type=Path)
    promote_parser.add_argument("--revision", required=True, type=int)
    promote_parser.add_argument("--acknowledge-warnings", action="store_true")

    return parser


def main(
    argv: Sequence[str] | None = None,
    *,
    backend: CloudKitAdminBackend | None = None,
    verifier: SwiftVerifierRunner | None = None,
) -> int:
    """CLI エントリポイント。"""
    parser = build_parser()
    args = parser.parse_args(list(argv) if argv is not None else None)

    verifier_runner = verifier or SubprocessSwiftVerifier(args.verifier_bin)
    needs_cloudkit = backend is None and getattr(args, "submission_file", None) is None

    resolved_backend = backend
    if needs_cloudkit:
        token = resolve_token(args.token_file)
        resolved_backend = CKToolBackend(
            team_id=args.team_id,
            container_id=args.container_id,
            environment=args.environment,
            token=token,
        )

    try:
        if args.command == "review":
            assert resolved_backend is not None
            output = review_pending_submissions(
                resolved_backend,
                status=args.status,
                limit=args.limit,
                verifier=verifier_runner if args.with_verifier else None,
            )
            print(json.dumps(output, ensure_ascii=False, indent=2))
            return 0

        if args.command == "verify":
            submission, reports = _load_submission_and_reports(args, resolved_backend)
            output = verify_submission_candidate(submission, reports, verifier_runner)
            print(json.dumps(output, ensure_ascii=False, indent=2))
            return 0 if output["eligible"] else 2

        if args.command == "promote":
            assert resolved_backend is not None
            submission, reports = _load_submission_and_reports(args, resolved_backend)
            result = promote_submission_idempotent(
                resolved_backend,
                verifier_runner,
                submission=submission,
                reports=reports,
                promoted_revision=args.revision,
                acknowledge_warnings=args.acknowledge_warnings,
            )
            print(json.dumps(result.to_dict(), ensure_ascii=False, indent=2))
            return 0 if result.completed else 3
    except AdminCLIError as error:
        print(json.dumps({"error": str(error)}, ensure_ascii=False), file=sys.stderr)
        return 1

    return 1


if __name__ == "__main__":
    raise SystemExit(main())
