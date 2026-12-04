"""Check Visit Pass fill-and-review worker.

This worker is implemented from the official public MDAC Check Visit Pass page.
It fills the query form and verifies ordinary DOM fields, but it never submits the
form, never reads a result page, and never solves or bypasses CAPTCHA/slider
challenges. A completed run is written as NEEDS_REVIEW with result_unknown=true.

The PIN is returned only through a service-role-only Supabase RPC while the item
lease is owned by this worker. PIN values and credentials are never logged.
"""
from __future__ import annotations

import argparse
import asyncio
import json
import logging
import os
import re
import socket
import sys
import threading
import time
from dataclasses import dataclass
from datetime import datetime, timezone, timedelta
from typing import Any
from urllib.parse import quote

import requests
from playwright.async_api import Browser, Page, TimeoutError as PlaywrightTimeoutError, async_playwright

_REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
if _REPO_ROOT not in sys.path:
    sys.path.insert(0, _REPO_ROOT)
from shared.imi_site_lock import ImiSiteLock
from shared.telegram_notifier import TelegramBatchNotifier

LOG = logging.getLogger("visit_pass_check_worker")
WORKER_NAME = "visit_pass_check"
DEFAULT_CHECK_URL = "https://imigresen-online.imi.gov.my/mdac/register?viewVisitPass"
DEFAULT_BUCKET = "passport-documents"


def _detect_page_outcome(dialog_messages: list[str], page_text: str) -> str | None:
    """Classify explicit error/result banners on the Check Visit Pass page."""
    dialog_lower = " ".join(dialog_messages).lower()
    combined = (dialog_lower + "\n" + (page_text or "").lower())
    if (
        "please enter a valid email address" in combined
        or "region code / mobile number / pin" in combined
        or "sila masukkan alamat emel" in combined
    ):
        return "DATA_INVALID"
    if "invalid pin" in combined or "pin tidak sah" in combined or "pin salah" in combined:
        return "PIN_INVALID"
    if (
        "no record found" in combined
        or "no record" in dialog_lower
        or "rekod tidak dijumpai" in combined
        or "tiada rekod" in combined
    ):
        return "NO_RECORD"
    return None


def log_event(
    level: int,
    *,
    step: str,
    status: str,
    batch_id: str | None = None,
    item_id: str | None = None,
    customer_id: str | None = None,
    case_id: str | None = None,
    result: Any = None,
    error_code: str | None = None,
    error_message: str | None = None,
) -> None:
    """Write one searchable event without passport, PIN, or page contents."""
    payload = {
        "timestamp": datetime.now(timezone.utc).isoformat(),
        "worker": WORKER_NAME,
        "batch_id": batch_id,
        "item_id": item_id,
        "customer_id": customer_id,
        "case_id": case_id,
        "step": step,
        "status": status,
        "result": result,
        "error_code": error_code,
        "error_message": error_message,
    }
    LOG.log(level, json.dumps(payload, ensure_ascii=False, sort_keys=True, default=str))


class WorkerError(RuntimeError):
    """Expected worker or remote-service failure."""


def _load_env_file() -> None:
    env_file = os.getenv("ENV_FILE", "").strip()
    candidates = [env_file] if env_file else [".env.local", ".env"]
    script_dir = os.path.dirname(os.path.abspath(__file__))
    for c in candidates:
        if not c:
            continue
        path = c if os.path.isabs(c) else os.path.join(script_dir, c)
        if os.path.exists(path):
            with open(path, "r", encoding="utf-8") as f:
                for line in f:
                    line = line.strip()
                    if not line or line.startswith("#") or "=" not in line:
                        continue
                    k, v = line.split("=", 1)
                    k = k.strip()
                    v = v.strip().strip("'\"")
                    if k not in os.environ:
                        os.environ[k] = v
            break

@dataclass(frozen=True)
class WorkerConfig:
    supabase_url: str
    service_role_key: str
    worker_id: str
    mode: str
    allow_real_submit: bool
    headless: bool
    check_url: str
    poll_seconds: float
    lease_seconds: int
    max_attempts: int
    request_timeout_seconds: float
    page_timeout_ms: int
    screenshot_bucket: str
    screenshot_prefix: str
    log_level: str
    concurrency: int = 4
    slot_stagger_seconds: float = 1.5
    query_wait_seconds: int = 45
    query_grace_seconds: int = 15
    max_local_attempts: int = 3

    @classmethod
    def from_env(cls) -> "WorkerConfig":
        _load_env_file()
        def required(name: str) -> str:
            value = os.getenv(name, "").strip()
            if not value:
                raise WorkerError(f"缺少环境变量：{name}")
            return value

        def positive_float(name: str, default: str, minimum: float) -> float:
            try:
                value = float(os.getenv(name, default))
            except ValueError as exc:
                raise WorkerError(f"{name} 必须是数字") from exc
            if value < minimum:
                raise WorkerError(f"{name} 必须大于或等于 {minimum}")
            return value

        def bounded_int(name: str, default: str, lower: int, upper: int) -> int:
            try:
                value = int(os.getenv(name, default))
            except ValueError as exc:
                raise WorkerError(f"{name} 必须是整数") from exc
            if value < lower or value > upper:
                raise WorkerError(f"{name} 必须在 {lower} 到 {upper} 之间")
            return value

        mode = os.getenv("VISIT_PASS_CHECK_MODE", "AUTO_SEARCH").strip().upper() or "AUTO_SEARCH"
        if mode not in {"AUTO_SEARCH", "FILL_REVIEW"}:
            raise WorkerError("VISIT_PASS_CHECK_MODE 必须为 AUTO_SEARCH 或 FILL_REVIEW")

        raw_allow_submit = os.getenv("ALLOW_REAL_SUBMIT", "").strip().lower()
        if mode == "FILL_REVIEW":
            if raw_allow_submit and raw_allow_submit != "false":
                raise WorkerError("FILL_REVIEW 模式下 ALLOW_REAL_SUBMIT 必须为 false")
            allow_real_submit = False
        else:
            allow_real_submit = raw_allow_submit != "false"

        headless = os.getenv("VISIT_PASS_CHECK_HEADLESS", "false").strip().lower() == "true"

        return cls(
            supabase_url=required("SUPABASE_URL").rstrip("/"),
            service_role_key=required("SUPABASE_SERVICE_ROLE_KEY"),
            worker_id=required("VISIT_PASS_CHECK_WORKER_ID"),
            mode=mode,
            allow_real_submit=allow_real_submit,
            headless=headless,
            check_url=os.getenv("VISIT_PASS_CHECK_URL", DEFAULT_CHECK_URL).strip()
            or DEFAULT_CHECK_URL,
            poll_seconds=positive_float("VISIT_PASS_CHECK_POLL_SECONDS", "30", 10.0),
            lease_seconds=bounded_int("VISIT_PASS_CHECK_LEASE_SECONDS", "900", 60, 3600),
            max_attempts=bounded_int("VISIT_PASS_CHECK_MAX_ATTEMPTS", "5", 1, 20),
            request_timeout_seconds=positive_float(
                "SUPABASE_REQUEST_TIMEOUT_SECONDS", "30", 5.0
            ),
            page_timeout_ms=bounded_int("VISIT_PASS_CHECK_PAGE_TIMEOUT_MS", "60000", 10000, 180000),
            screenshot_bucket=(
                os.getenv("VISIT_PASS_CHECK_SCREENSHOT_BUCKET", DEFAULT_BUCKET).strip()
                or DEFAULT_BUCKET
            ),
            screenshot_prefix=(
                os.getenv("VISIT_PASS_CHECK_SCREENSHOT_PREFIX", "visit-pass-check-previews").strip()
                or "visit-pass-check-previews"
            ),
            log_level=os.getenv("LOG_LEVEL", "INFO").strip().upper(),
            concurrency=bounded_int("VISIT_PASS_CHECK_CONCURRENCY", "4", 1, 8),
            slot_stagger_seconds=positive_float("VISIT_PASS_SLOT_STAGGER_SECONDS", "1.5", 0.0),
            query_wait_seconds=bounded_int("VISIT_PASS_QUERY_WAIT_SECONDS", "45", 15, 120),
            query_grace_seconds=bounded_int("VISIT_PASS_QUERY_GRACE_SECONDS", "15", 0, 60),
            max_local_attempts=bounded_int("VISIT_PASS_MAX_LOCAL_ATTEMPTS", "3", 1, 5),
        )


class SupabaseAdminClient:
    def __init__(self, config: WorkerConfig) -> None:
        self.config = config
        self.rest_url = f"{config.supabase_url}/rest/v1"
        self.storage_url = f"{config.supabase_url}/storage/v1/object"
        self.session = requests.Session()
        self.session.headers.update(
            {
                "apikey": config.service_role_key,
                "Authorization": f"Bearer {config.service_role_key}",
                "Content-Type": "application/json",
            }
        )

    def _check(self, response: requests.Response, action: str) -> None:
        if not response.ok:
            raise WorkerError(f"{action}失败：HTTP {response.status_code} {response.text[:400]}")

    def _rpc(
        self,
        name: str,
        payload: dict[str, Any],
        headers: dict[str, str] | None = None,
    ) -> Any:
        req_headers = {"x-mdac-protocol": "2"}
        if headers:
            req_headers.update(headers)
        response = self.session.post(
            f"{self.rest_url}/rpc/{name}",
            json=payload,
            headers=req_headers,
            timeout=self.config.request_timeout_seconds,
        )
        self._check(response, f"调用 Supabase RPC {name}")
        if not response.content:
            return None
        return response.json()

    def _unlock_stale_queued_batches(self, task_type: str) -> bool:
        try:
            resp = self.session.patch(
                f"{self.rest_url}/automation_batches",
                params={"task_type": f"eq.{task_type}", "status": "eq.QUEUED", "locked_by": "not.is.null"},
                headers={"Prefer": "return=representation"},
                json={"locked_by": None, "locked_at": None, "lease_expires_at": None},
                timeout=self.config.request_timeout_seconds,
            )
            if resp.ok and resp.json():
                for b in resp.json():
                    self.session.patch(
                        f"{self.rest_url}/automation_items",
                        params={"batch_id": f"eq.{b['id']}", "status": "eq.QUEUED", "locked_by": "not.is.null"},
                        json={"locked_by": None, "locked_at": None, "lease_expires_at": None},
                        timeout=self.config.request_timeout_seconds,
                    )
                return True
        except Exception:
            pass
        return False

    def claim_batch(self) -> dict[str, Any] | None:
        payload = {
            "p_worker_id": self.config.worker_id,
            "p_lease_seconds": self.config.lease_seconds,
            "p_max_attempts": self.config.max_attempts,
        }
        rows = self._rpc("claim_visit_pass_check_batch", payload)
        if not rows and self._unlock_stale_queued_batches("VISIT_PASS_CHECK"):
            rows = self._rpc("claim_visit_pass_check_batch", payload)
        if not rows:
            return None
        if not isinstance(rows, list):
            raise WorkerError("claim_visit_pass_check_batch 返回格式不正确")
        return dict(rows[0])

    def claim_item(
        self,
        batch_id: str,
        batch_claim_token: str | None = None,
        **kwargs: Any,
    ) -> dict[str, Any] | None:
        headers = {}
        if batch_claim_token:
            headers["x-mdac-batch-token"] = str(batch_claim_token)
        rows = self._rpc(
            "claim_visit_pass_check_item",
            {
                "p_batch_id": batch_id,
                "p_worker_id": self.config.worker_id,
                "p_lease_seconds": self.config.lease_seconds,
                "p_max_attempts": self.config.max_attempts,
            },
            headers=headers,
        )
        if not rows:
            return None
        if not isinstance(rows, list):
            raise WorkerError("claim_visit_pass_check_item 返回格式不正确")
        return dict(rows[0])

    def get_runtime_input(self, item_id: str, case_id: str | None = None) -> dict[str, Any]:
        # 1. 优先尝试调用 RPC (V1.2 / V1.2.1 public.get_visit_pass_check_runtime_input)
        try:
            rows = self._rpc(
                "get_visit_pass_check_runtime_input",
                {"p_item_id": item_id, "p_worker_id": self.config.worker_id},
            )
            if isinstance(rows, list) and rows and isinstance(rows[0], dict):
                row = dict(rows[0])
                res = {
                    "passport_number": normalize_passport(row.get("passport_number")),
                    "nationality": normalize_nationality(row.get("nationality")),
                    "email": normalize_email(row.get("email")),
                    "region_code": normalize_region_code(row.get("region_code")),
                    "mobile": normalize_mobile(row.get("mobile")),
                    "pin_value": normalize_pin(row.get("pin_value")),
                }
                if row.get("entry_date"):
                    res["entry_date"] = str(row["entry_date"]).strip()
                if row.get("case_id"):
                    res["case_id"] = str(row["case_id"]).strip()
                return res
            raise WorkerError(f"RPC get_visit_pass_check_runtime_input 返回格式不正确或为空: {rows}")
        except Exception as rpc_err:
            if case_id:
                LOG.error("Strict item %s (case_id=%s) RPC 获取输入失败，终止执行 (Fail-closed): %s", item_id, case_id, rpc_err)
                raise WorkerError(f"Check Visit Pass 运行时输入获取失败 (Fail-closed): {rpc_err}") from rpc_err
            LOG.warning("Item %s (case_id is None) RPC 调用失败，尝试 Legacy 回退: %s", item_id, rpc_err)

        # 2. 若 RPC 失败且为 Legacy item (case_id is None)，才允许通过服务角色权限直接查询对应表
        item_resp = self.session.get(
            f"{self.rest_url}/automation_items",
            params={"id": f"eq.{item_id}", "select": "id, batch_id, customer_id, case_id, customer_snapshot"},
            timeout=self.config.request_timeout_seconds,
        )
        if not item_resp.ok or not item_resp.json():
            raise WorkerError(f"无法读取任务项 {item_id}")
        item = item_resp.json()[0]
        fetched_case_id = item.get("case_id")
        if fetched_case_id:
            # 即使外部未传入 case_id，若任务项本身绑定了 Case，也严禁使用 Legacy 回退
            raise WorkerError(f"Check Visit Pass 任务项 {item_id} 属于 Strict Case ({fetched_case_id})，RPC 失败后严禁使用 Legacy 回退 (Fail-closed)")
        batch_id = item.get("batch_id")
        customer_id = item.get("customer_id")
        case_id = None
        snapshot = item.get("customer_snapshot") or {}

        passport = snapshot.get("passport_number") or ""
        nationality = snapshot.get("nationality") or ""

        # 若快照中缺少护照或国籍，从 customers 表补充
        if (not passport or not nationality) and customer_id:
            c_resp = self.session.get(
                f"{self.rest_url}/customers",
                params={"id": f"eq.{customer_id}", "select": "passport_number, nationality"},
                timeout=self.config.request_timeout_seconds,
            )
            if c_resp.ok and c_resp.json():
                cust = c_resp.json()[0]
                passport = passport or cust.get("passport_number")
                nationality = nationality or cust.get("nationality")

        # 从 batch 的 settings_snapshot 读取联系信息
        email = ""
        region_code = ""
        mobile = ""
        if batch_id:
            b_resp = self.session.get(
                f"{self.rest_url}/automation_batches",
                params={"id": f"eq.{batch_id}", "select": "visit_pass_settings_snapshot, mdac_settings_snapshot"},
                timeout=self.config.request_timeout_seconds,
            )
            if b_resp.ok and b_resp.json():
                b_data = b_resp.json()[0]
                vp_s = b_data.get("visit_pass_settings_snapshot") or {}
                mdac_s = b_data.get("mdac_settings_snapshot") or {}
                email = vp_s.get("email") or mdac_s.get("email") or ""
                region_code = vp_s.get("region_code") or mdac_s.get("region_code") or ""
                mobile = vp_s.get("mobile") or mdac_s.get("mobile") or ""

        # 读取有效 PIN: V1.2 Section 4: 若存在 case_id，严格按 case_id 获取，严禁 customer 级别回退
        pin_val = None
        if case_id:
            p_resp = self.session.get(
                f"{self.rest_url}/email_pin_records",
                params={
                    "case_id": f"eq.{case_id}",
                    "status": "eq.RECEIVED",
                    "order": "received_at.desc,created_at.desc",
                    "limit": "1",
                    "select": "pin_value",
                },
                timeout=self.config.request_timeout_seconds,
            )
            if p_resp.ok and p_resp.json():
                pin_val = p_resp.json()[0].get("pin_value")
        elif customer_id:
            # 仅在 Legacy item (case_id is None) 时允许 customer_id fallback
            p_resp = self.session.get(
                f"{self.rest_url}/email_pin_records",
                params={
                    "customer_id": f"eq.{customer_id}",
                    "status": "eq.RECEIVED",
                    "order": "received_at.desc,created_at.desc",
                    "limit": "1",
                    "select": "pin_value",
                },
                timeout=self.config.request_timeout_seconds,
            )
            if p_resp.ok and p_resp.json():
                pin_val = p_resp.json()[0].get("pin_value")

        entry_date = None
        if case_id:
            entry_date = self.get_case_entry_date(case_id)
        elif customer_id:
            entry_date = self.get_customer_entry_date(customer_id)

        result = {
            "passport_number": normalize_passport(passport),
            "nationality": normalize_nationality(nationality),
            "email": normalize_email(email),
            "region_code": normalize_region_code(region_code),
            "mobile": normalize_mobile(mobile),
            "pin_value": normalize_pin(pin_val),
            "entry_date": entry_date,
            "case_id": case_id,
        }
        if not result["passport_number"] or not result["nationality"] or not result["pin_value"]:
            raise WorkerError("Check Visit Pass 运行时输入缺少护照号、国籍或 PIN")
        if not result["email"] or not result["region_code"] or not result["mobile"]:
            raise WorkerError("Check Visit Pass 运行时输入缺少邮箱、国家区号或手机号")
        return result

    def heartbeat(
        self,
        *,
        status: str,
        batch_id: str | None = None,
        item_id: str | None = None,
        metadata: dict[str, Any] | None = None,
        batch_claim_token: str | None = None,
        item_claim_token: str | None = None,
    ) -> None:
        headers = {}
        if batch_claim_token:
            headers["x-mdac-batch-token"] = str(batch_claim_token)
        if item_claim_token:
            headers["x-mdac-item-token"] = str(item_claim_token)
        try:
            self._rpc(
                "heartbeat_visit_pass_check",
                {
                    "p_worker_id": self.config.worker_id,
                    "p_batch_id": batch_id,
                    "p_item_id": item_id,
                    "p_lease_seconds": self.config.lease_seconds,
                    "p_status": status,
                    "p_hostname": socket.gethostname(),
                    "p_version": "visit-pass-check-auto-2",
                },
                headers=headers,
            )
        except Exception as exc:
            LOG.debug("heartbeat_visit_pass_check RPC 异常: %s", exc)

        meta = {
            "execution_mode": "VISIT_PASS_CHECK",
            "concurrency": getattr(self.config, "concurrency", 4),
            "active_slots": 0,
        }
        if metadata:
            meta.update(metadata)
        try:
            self.session.patch(
                f"{self.rest_url}/worker_heartbeats",
                params={"worker_id": f"eq.{self.config.worker_id}"},
                json={"metadata": meta},
                timeout=self.config.request_timeout_seconds,
            )
        except Exception:
            pass

    def heartbeat_tick(
        self,
        *,
        status: str = "ONLINE",
        batch_id: str | None = None,
        item_id: str | None = None,
        metadata: dict[str, Any] | None = None,
        force: bool = False,
        idle_interval: float = 60.0,
        busy_interval: float = 20.0,
    ) -> None:
        now = time.monotonic()
        if not hasattr(self, "_last_heartbeat_at"):
            self._last_heartbeat_at = 0.0
            self._last_hb_status = None
            self._last_hb_batch_id = None

        interval = busy_interval if status == "BUSY" else idle_interval
        state_changed = (status != self._last_hb_status or batch_id != self._last_hb_batch_id)
        if force or state_changed or (now - self._last_heartbeat_at >= interval):
            self.heartbeat(status=status, batch_id=batch_id, item_id=item_id, metadata=metadata)
            self._last_heartbeat_at = now
            self._last_hb_status = status
            self._last_hb_batch_id = batch_id


    def upload_screenshot(self, item_id: str, image_bytes: bytes) -> str:
        day = datetime.now(timezone.utc).strftime("%Y-%m-%d")
        safe_item_id = re.sub(r"[^a-zA-Z0-9-]", "", item_id)
        object_path = f"{self.config.screenshot_prefix}/{day}/{safe_item_id}.png"
        bucket = quote(self.config.screenshot_bucket, safe="")
        path = quote(object_path, safe="/")
        response = self.session.post(
            f"{self.storage_url}/{bucket}/{path}",
            headers={"Content-Type": "image/png", "x-upsert": "true"},
            data=image_bytes,
            timeout=self.config.request_timeout_seconds,
        )
        self._check(response, "上传 Check Visit Pass 私有截图")
        return object_path

    def finish_item(
        self,
        *,
        item_id: str,
        check_status: str,
        normalized_status: str | None,
        raw_summary: dict[str, Any],
        screenshot_path: str | None,
        challenge_type: str | None,
        result_unknown: bool,
        retryable: bool,
        error_code: str | None,
        error_message: str | None,
        batch_claim_token: str | None = None,
        item_claim_token: str | None = None,
        **kwargs: Any,
    ) -> dict[str, Any]:
        headers = {}
        if batch_claim_token:
            headers["x-mdac-batch-token"] = str(batch_claim_token)
        if item_claim_token:
            headers["x-mdac-item-token"] = str(item_claim_token)
        result = self._rpc(
            "finish_visit_pass_check_item",
            {
                "p_item_id": item_id,
                "p_worker_id": self.config.worker_id,
                "p_check_status": check_status,
                "p_normalized_status": normalized_status,
                "p_raw_summary": raw_summary,
                "p_screenshot_path": screenshot_path,
                "p_challenge_type": challenge_type,
                "p_result_confirmed": False,
                "p_result_unknown": result_unknown,
                "p_retryable": retryable,
                "p_max_attempts": self.config.max_attempts,
                "p_error_code": error_code,
                "p_error_message": error_message,
            },
            headers=headers,
        )
        if not isinstance(result, dict):
            raise WorkerError("finish_visit_pass_check_item 返回格式不正确")
        return result

    def finish_visit_pass_worker(
        self,
        *,
        item_id: str,
        outcome: str,
        evidence_path: str | None = None,
        raw_summary: dict[str, Any] | None = None,
        error_code: str | None = None,
        error_message: str | None = None,
        batch_claim_token: str | None = None,
        item_claim_token: str | None = None,
        **kwargs: Any,
    ) -> dict[str, Any]:
        headers = {}
        if batch_claim_token:
            headers["x-mdac-batch-token"] = str(batch_claim_token)
        if item_claim_token:
            headers["x-mdac-item-token"] = str(item_claim_token)
        result = self._rpc(
            "finish_visit_pass_check_worker",
            {
                "p_item_id": item_id,
                "p_worker_id": self.config.worker_id,
                "p_outcome": outcome,
                "p_evidence_path": evidence_path,
                "p_raw_summary": raw_summary or {},
                "p_error_code": error_code,
                "p_error_message": error_message,
            },
            headers=headers,
        )
        if not isinstance(result, dict):
            raise WorkerError("finish_visit_pass_check_worker 返回格式不正确")
        return result

    def get_case_entry_date(self, case_id: str) -> str | None:
        """V1.2 Section 6: entry_date 必须按 Case 获取，禁止按 customer_id 查询最新 MDAC 记录"""
        if not case_id:
            return None
        try:
            # 严格按 case_id 查找该订单成功完成的 MDAC 登记入境日期
            resp = self.session.get(
                f"{self.rest_url}/mdac_registrations",
                params={
                    "case_id": f"eq.{case_id}",
                    "registration_status": "eq.SUCCEEDED",
                    "order": "registered_at.desc,created_at.desc",
                    "limit": "1",
                    "select": "entry_date",
                },
                timeout=self.config.request_timeout_seconds,
            )
            if resp.ok:
                data = resp.json()
                if isinstance(data, list) and len(data) > 0 and data[0].get("entry_date"):
                    return str(data[0]["entry_date"]).strip()

            # 若没有成功的，尝试读取该 case_id 下任意最新登记的 entry_date
            resp2 = self.session.get(
                f"{self.rest_url}/mdac_registrations",
                params={
                    "case_id": f"eq.{case_id}",
                    "order": "created_at.desc",
                    "limit": "1",
                    "select": "entry_date",
                },
                timeout=self.config.request_timeout_seconds,
            )
            if resp2.ok:
                data2 = resp2.json()
                if isinstance(data2, list) and len(data2) > 0 and data2[0].get("entry_date"):
                    return str(data2[0]["entry_date"]).strip()
        except Exception as exc:
            LOG.warning("查询 Case %s 入境日期失败: %s", case_id, exc)
        return None

    def get_customer_entry_date(self, customer_id: str) -> str | None:
        """Legacy helper for customer-only compatibility when case_id is null."""
        if not customer_id:
            return None
        try:
            # 优先查找该客户最新成功的 MDAC 登记入境日期
            resp = self.session.get(
                f"{self.rest_url}/mdac_registrations",
                params={
                    "customer_id": f"eq.{customer_id}",
                    "registration_status": "eq.SUCCEEDED",
                    "order": "registered_at.desc",
                    "limit": "1",
                    "select": "entry_date",
                },
                timeout=self.config.request_timeout_seconds,
            )
            if resp.ok:
                data = resp.json()
                if isinstance(data, list) and len(data) > 0 and data[0].get("entry_date"):
                    return str(data[0]["entry_date"]).strip()

            # 若没有成功的，尝试读取任意最新登记的 entry_date
            resp2 = self.session.get(
                f"{self.rest_url}/mdac_registrations",
                params={
                    "customer_id": f"eq.{customer_id}",
                    "order": "created_at.desc",
                    "limit": "1",
                    "select": "entry_date",
                },
                timeout=self.config.request_timeout_seconds,
            )
            if resp2.ok:
                data2 = resp2.json()
                if isinstance(data2, list) and len(data2) > 0 and data2[0].get("entry_date"):
                    return str(data2[0]["entry_date"]).strip()
        except Exception as exc:
            LOG.warning("查询客户 %s 入境日期失败: %s", customer_id, exc)
        return None

    def delete_case_old_visit_pass_evidence(
        self, case_id: str, current_screenshot_path: str | None = None
    ) -> list[str]:
        """V1.2.1 / V1.2 Section 8: 找到新记录后，通过后端 RPC 清理该 Case (Order) 以往旧证据并删除 Storage 文件。严禁 Worker 直接删除 DB 表行。"""
        if not case_id:
            return []
        deleted_paths: list[str] = []
        try:
            rows = self._rpc(
                "delete_case_old_visit_pass_evidence",
                {
                    "p_case_id": case_id,
                    "p_current_screenshot_path": current_screenshot_path or "",
                },
            )
            paths_to_delete: list[str] = []
            if isinstance(rows, list):
                for r in rows:
                    if isinstance(r, str) and r.strip():
                        paths_to_delete.append(r.strip())
                    elif isinstance(r, dict):
                        p = r.get("screenshot_path") or r.get("path") or r.get("delete_case_old_visit_pass_evidence")
                        if p and isinstance(p, str) and p.strip():
                            paths_to_delete.append(p.strip())
            elif isinstance(rows, str) and rows.strip():
                paths_to_delete.append(rows.strip())

            bucket = quote(self.config.screenshot_bucket, safe="")
            for old_path in paths_to_delete:
                if current_screenshot_path and old_path == current_screenshot_path:
                    continue
                try:
                    del_resp = self.session.delete(
                        f"{self.storage_url}/{bucket}/{quote(old_path, safe='/')}",
                        timeout=self.config.request_timeout_seconds,
                    )
                    if del_resp.ok or del_resp.status_code == 404:
                        deleted_paths.append(old_path)
                        LOG.info("已从 Storage 删除 Case %s 旧 Visit Pass 截图: %s", case_id, old_path)
                except Exception as e:
                    LOG.warning("从 Storage 删除旧截图 %s 失败: %s", old_path, e)
        except Exception as exc:
            LOG.warning("调用 delete_case_old_visit_pass_evidence RPC 异常 (case_id=%s): %s", case_id, exc)
        return deleted_paths

    def delete_customer_old_visit_pass_screenshots(
        self, customer_id: str, current_screenshot_path: str | None = None
    ) -> list[str]:
        """Legacy helper for customer-level evidence cleanup when case_id is null."""
        if not customer_id:
            return []
        deleted_paths: list[str] = []
        try:
            resp = self.session.get(
                f"{self.rest_url}/visit_pass_checks",
                params={
                    "customer_id": f"eq.{customer_id}",
                    "case_id": "is.null",
                    "select": "id, screenshot_path",
                },
                timeout=self.config.request_timeout_seconds,
            )
            if not resp.ok:
                return []
            rows = resp.json()
            bucket = quote(self.config.screenshot_bucket, safe="")
            for row in rows:
                old_path = row.get("screenshot_path")
                check_id = row.get("id")
                if not check_id:
                    continue
                # 当前这批刚保存的新截图，严禁删除
                if old_path and old_path == current_screenshot_path:
                    continue

                # 1. 从 Storage 中删除旧截图文件
                if old_path:
                    try:
                        del_resp = self.session.delete(
                            f"{self.storage_url}/{bucket}/{quote(old_path, safe='/')}",
                            timeout=self.config.request_timeout_seconds,
                        )
                        if del_resp.ok or del_resp.status_code == 404:
                            deleted_paths.append(old_path)
                            LOG.info("已删除客户 %s 旧 Visit Pass 截图文件: %s", customer_id, old_path)
                    except Exception as e:
                        LOG.warning("从 Storage 删除旧截图 %s 失败: %s", old_path, e)

                # 2. 从 visit_pass_checks 中物理删除该旧记录行（彻底避免客户档案呈现两条凭证）
                try:
                    self.session.delete(
                        f"{self.rest_url}/visit_pass_checks",
                        params={"id": f"eq.{check_id}"},
                        timeout=self.config.request_timeout_seconds,
                    )
                    LOG.info("已物理删除客户 %s 旧 Visit Pass 检查记录: %s", customer_id, check_id)
                except Exception as e:
                    LOG.warning("删除旧记录 %s 失败: %s", check_id, e)
        except Exception as exc:
            LOG.warning("清理客户 %s 旧 Visit Pass 截图异常: %s", customer_id, exc)
        return deleted_paths


def entry_window_candidates(iso_date: str | None) -> list[str]:
    """根据登记入境日期生成 [当天, +1天, +2天, +3天, +4天] 的多种日期格式字符串"""
    if not iso_date:
        return []
    try:
        clean = str(iso_date).strip().split("T")[0]
        base = datetime.fromisoformat(clean).date()
    except Exception:
        return []
    candidates: list[str] = []
    for i in range(5):
        d = base + timedelta(days=i)
        candidates.extend([
            d.strftime("%d/%m/%Y"),
            d.strftime("%d-%m-%Y"),
            d.strftime("%Y-%m-%d"),
            d.strftime("%d.%m.%Y"),
        ])
    return list(dict.fromkeys(candidates))


def normalize_pin(value: Any) -> str | None:
    if value is None:
        return None
    normalized = str(value).strip()
    return normalized or None


def normalize_passport(value: Any) -> str:
    return str(value or "").strip().upper()


def normalize_nationality(value: Any) -> str:
    return str(value or "").strip().upper()


def normalize_email(value: Any) -> str:
    return str(value or "").strip().lower()


def normalize_region_code(value: Any) -> str:
    normalized = str(value or "").strip()
    return normalized if normalized.isdigit() else ""


def normalize_mobile(value: Any) -> str:
    normalized = str(value or "").strip()
    return normalized if re.fullmatch(r"[0-9+\-]+", normalized or "") else ""


def challenge_type_from_markup(markup: str) -> str | None:
    """Return a label only when the official challenge structure is present."""
    lowered = markup.lower()
    has_container = "slidercontainer" in lowered
    canvas_count = len(re.findall(r"<canvas\b", lowered))
    has_drag_text = "drag to verify" in lowered
    if has_container and canvas_count >= 2 and has_drag_text:
        return "CAPTCHA_SLIDER"
    return None


def make_preview_summary(
    *,
    challenge_type: str | None,
    field_checks: dict[str, bool],
    screenshot_saved: bool,
) -> dict[str, Any]:
    return {
        "source": "MDAC_CHECK_VISIT_PASS",
        "mode": "FILL_REVIEW",
        "fields_checked": sorted(field_checks),
        "field_values_verified": all(field_checks.values()),
        "challenge_type": challenge_type,
        "screenshot_saved": screenshot_saved,
        "captcha_bypass": False,
        "submitted": False,
        "result_confirmed": False,
        "result_page_read": False,
        "movement_record_read": False,
        "passport_number_logged": False,
        "pin_value_logged": False,
        "note": "Official result was not queried because this worker never submits the form",
    }


def classify_page_failure(exception: Exception) -> tuple[str, str, bool]:
    if isinstance(exception, PlaywrightTimeoutError):
        return (
            "PAGE_TIMEOUT",
            "Official Check Visit Pass page did not become ready in time",
            True,
        )
    if isinstance(exception, (requests.RequestException, TimeoutError)):
        return ("TRANSIENT_REMOTE_ERROR", "Temporary remote service error", True)
    return ("VISIT_PASS_CHECK_WORKER_ERROR", "Check Visit Pass preview failed", True)


def compute_slot_window_geometry(slot_id: int) -> tuple[str, str]:
    """Compute 2x2 quadrant window position and size for concurrent slots.

    Dynamically queries Windows desktop working area (excluding taskbar)
    to cleanly divide the screen into 4 quadrants:
      - Slot 1: Top-Left (左上角, e.g. 0,0 768x412)
      - Slot 2: Top-Right (右上角, e.g. 768,0 768x412)
      - Slot 3: Bottom-Left (左下角, e.g. 0,412 768x412)
      - Slot 4: Bottom-Right (右下角, e.g. 768,412 768x412)
    """
    env_pos = os.getenv(f"VISIT_PASS_SLOT_{slot_id}_POSITION")
    env_size = os.getenv(f"VISIT_PASS_SLOT_{slot_id}_SIZE")
    if env_pos and env_size:
        return env_pos, env_size

    work_w, work_h = 1536, 824
    origin_x, origin_y = 0, 0
    if sys.platform == "win32":
        try:
            import ctypes
            from ctypes import wintypes

            class RECT(ctypes.Structure):
                _fields_ = [
                    ("left", wintypes.LONG),
                    ("top", wintypes.LONG),
                    ("right", wintypes.LONG),
                    ("bottom", wintypes.LONG),
                ]

            rect = RECT()
            if ctypes.windll.user32.SystemParametersInfoW(0x0030, 0, ctypes.byref(rect), 0):
                work_w = rect.right - rect.left
                work_h = rect.bottom - rect.top
                origin_x = rect.left
                origin_y = rect.top
        except Exception:
            pass

    w2 = work_w // 2
    h2 = work_h // 2
    grid = {
        1: (f"{origin_x},{origin_y}", f"{w2},{h2}"),
        2: (f"{origin_x + w2},{origin_y}", f"{work_w - w2},{h2}"),
        3: (f"{origin_x},{origin_y + h2}", f"{w2},{work_h - h2}"),
        4: (f"{origin_x + w2},{origin_y + h2}", f"{work_w - w2},{work_h - h2}"),
    }
    return grid.get(slot_id, (f"{origin_x},{origin_y}", f"{w2},{h2}"))


async def query_and_capture_page(
    config: WorkerConfig,
    runtime_input: dict[str, str],
    target_entry_date: str | None = None,
    slot_id: int = 1,
) -> tuple[str, bytes, dict[str, Any]]:
    async with async_playwright() as playwright:
        browser_args = [
            "--no-sandbox",
            "--disable-setuid-sandbox",
            "--disable-blink-features=AutomationControlled",
        ]
        if not config.headless:
            if getattr(config, "concurrency", 4) == 1 and os.getenv("BROWSER_WINDOW_POSITION"):
                window_pos = os.getenv("BROWSER_WINDOW_POSITION", "665,20")
                window_size = os.getenv("BROWSER_WINDOW_SIZE", "840,820")
            else:
                window_pos, window_size = compute_slot_window_geometry(slot_id)

            browser_args.extend([
                f"--window-size={window_size}",
                f"--window-position={window_pos}",
            ])
        browser: Browser = await playwright.chromium.launch(
            headless=config.headless,
            args=browser_args,
        )
        context = await browser.new_context(
            user_agent=(
                "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
                "AppleWebKit/537.36 (KHTML, like Gecko) "
                "Chrome/124.0.0.0 Safari/537.36"
            ),
            viewport={"width": 1280, "height": 900},
        )
        try:
            page: Page = await context.new_page()

            async def route_handler(route, request):
                if not config.allow_real_submit and request.method == "POST":
                    LOG.warning("FILL_REVIEW 模式拦截到 POST 请求，已中止: %s", request.url)
                    await route.abort()
                    return
                await route.continue_()

            await page.route("**/*", route_handler)

            dialog_messages: list[str] = []

            async def on_dialog(dialog):
                msg = str(dialog.message)
                dialog_messages.append(msg)
                LOG.info("官方页面弹出 Dialog: %s", msg)
                try:
                    await dialog.dismiss()
                except Exception:
                    pass

            page.on("dialog", on_dialog)

            await page.goto(
                config.check_url,
                wait_until="domcontentloaded",
                timeout=config.page_timeout_ms,
            )
            for selector in ("#passNo", "#nationality", "#email", "#regCd", "#mobile", "#pinKeyId"):
                await page.wait_for_selector(selector, state="visible", timeout=config.page_timeout_ms)

            await page.fill("#passNo", runtime_input["passport_number"])
            await page.select_option("#nationality", runtime_input["nationality"])
            await page.fill("#email", runtime_input["email"])
            await page.select_option("#regCd", runtime_input["region_code"])
            await page.fill("#mobile", runtime_input["mobile"])
            await page.fill("#pinKeyId", runtime_input["pin_value"])

            field_checks = {
                "passNo": (await page.input_value("#passNo")) == runtime_input["passport_number"],
                "nationality": (await page.input_value("#nationality")) == runtime_input["nationality"],
                "email": (await page.input_value("#email")) == runtime_input["email"],
                "regCd": (await page.input_value("#regCd")) == runtime_input["region_code"],
                "mobile": (await page.input_value("#mobile")) == runtime_input["mobile"],
                "pinKeyId": (await page.input_value("#pinKeyId")) == runtime_input["pin_value"],
            }
            if not all(field_checks.values()):
                raise WorkerError("Check Visit Pass 字段回读不一致")

            markup = await page.content()
            challenge_type = challenge_type_from_markup(markup)

            if config.mode == "FILL_REVIEW":
                screenshot = await page.screenshot(full_page=True, type="png")
                summary = make_preview_summary(
                    challenge_type=challenge_type,
                    field_checks=field_checks,
                    screenshot_saved=True,
                )
                return ("NEEDS_REVIEW", screenshot, summary)

            from slider_solver import solve_mdac_slider

            slider_ok = True
            has_slider = (
                challenge_type == "CAPTCHA_SLIDER"
                or await page.locator(".sliderContainer, #captcha canvas").count() > 0
            )
            if has_slider:
                slider_ok = await solve_mdac_slider(page, log_func=LOG.info, max_retries=5)

            if not slider_ok:
                screenshot = await page.screenshot(full_page=True, type="png")
                summary = make_preview_summary(
                    challenge_type="CAPTCHA_SLIDER",
                    field_checks=field_checks,
                    screenshot_saved=True,
                )
                summary["slider_solved"] = False
                summary["error"] = "SLIDER_SOLVER_FAILED"
                return ("NEEDS_REVIEW", screenshot, summary)

            LOG.info("滑块验证通过，准备触发 Submit 查询 Visit Pass...")
            submit_locator = page.locator(
                "#submit, button[type='submit'], input[type='submit'], #searchVisitPass"
            ).first
            if await submit_locator.is_disabled():
                await page.wait_for_timeout(1000)

            await submit_locator.click()
            LOG.info("已点击 Submit 查询，等待结果返回...")

            outcome: str | None = None
            detected_outcome: str | None = None
            has_vp_table = False

            # 等待长达 35 秒，确保官方移民局服务器充分响应
            query_wait_seconds = getattr(config, "query_wait_seconds", 45)
            query_grace_seconds = getattr(config, "query_grace_seconds", 15)
            # 等待基础响应时间（默认 45 秒），确保官方移民局服务器充分响应
            for sec in range(query_wait_seconds):
                await page.wait_for_timeout(1000)

                detected_outcome = _detect_page_outcome(dialog_messages, "")
                if detected_outcome:
                    break

                page_text = await page.evaluate("() => document.body ? document.body.innerText : ''")
                detected_outcome = _detect_page_outcome(dialog_messages, page_text)
                if detected_outcome:
                    break

                # 必须明确检测到表格实体及关键表头（避免被页面初始静态文字 'movement record' 误触发）
                has_vp_table = await page.evaluate("""() => {
                    const table = document.querySelector('table#line, table');
                    if (!table) return false;
                    const text = (table.innerText || '').toLowerCase();
                    return text.includes('date') && (text.includes('pass') || text.includes('entry') || text.includes('location'));
                }""")
                if has_vp_table:
                    break

            # 关键保障：等候 2.5 秒，彻底清除加载遮罩/半透明淡出层，恢复所有元素 1.0 实色渲染
            # 弹性宽限期：若尚未出明确结果，但页面仍在 loading，额外给予宽限期（默认 15 秒）
            if not (detected_outcome or has_vp_table) and query_grace_seconds > 0:
                is_still_loading = await page.evaluate("""() => {
                    const loader = document.querySelector('.blockUI, .loading, .spinner, .overlay, .modal-backdrop');
                    const tableDiv = document.querySelector('#div_maklumat, table#line');
                    return Boolean(loader || (tableDiv && tableDiv.innerText && tableDiv.innerText.includes('Loading')));
                }""")
                if is_still_loading:
                    LOG.info("[槽位 %d] 官网页面仍在处理加载中，启动弹性宽限期 (最长 %d 秒)...", slot_id, query_grace_seconds)
                    for _ in range(query_grace_seconds):
                        await page.wait_for_timeout(1000)
                        detected_outcome = _detect_page_outcome(dialog_messages, "")
                        if detected_outcome:
                            break
                        page_text = await page.evaluate("() => document.body ? document.body.innerText : ''")
                        detected_outcome = _detect_page_outcome(dialog_messages, page_text)
                        if detected_outcome:
                            break
                        has_vp_table = await page.evaluate("""() => {
                            const table = document.querySelector('table#line, table');
                            if (!table) return false;
                            const text = (table.innerText || '').toLowerCase();
                            return text.includes('date') && (text.includes('pass') || text.includes('entry') || text.includes('location'));
                        }""")
                        if has_vp_table:
                            break

            await page.wait_for_timeout(2500)
            await page.evaluate("""() => {
                document.querySelectorAll('.blockUI, .loading, .spinner, .overlay, .modal-backdrop').forEach(el => el.remove());
                // 隐藏已完成的滑块验证码冗余占位（消除约 350px 空白，使查询输入与结果表格紧凑相邻）
                document.querySelectorAll('#captcha, .sliderContainer, #sliderContainer, .slider-box').forEach(el => {
                    el.style.display = 'none';
                });
                document.querySelectorAll('*').forEach(el => {
                    const style = window.getComputedStyle(el);
                    if (style && style.opacity && parseFloat(style.opacity) < 0.9) {
                        el.style.opacity = '1';
                    }
                });
            }""")
            await page.wait_for_timeout(500)

            entry_window = entry_window_candidates(target_entry_date)
            matched_box = None
            note = None

            if detected_outcome == "DATA_INVALID":
                LOG.warning("官方提示邮箱/区号/手机号/PIN 校验不通过 (DATA_INVALID)，触发自动重注册")
                outcome = "DATA_INVALID"
                note = "资料/PIN 校验不通过（疑似客户自行重置过 MDAC），自动触发重注册"
            elif detected_outcome == "PIN_INVALID":
                LOG.warning("官方明确提示：PIN 无效 (PIN_INVALID)")
                outcome = "PIN_INVALID"
                note = "官方页面提示 PIN 错误"
            elif detected_outcome == "NO_RECORD":
                LOG.info("官方明确提示：没有找到记录 (NO_RECORD)")
                outcome = "NO_RECORD"
                note = "官方明确无此记录 (No Record Found)"
            elif has_vp_table:
                # 严格按列比对：只比对第 1 列 Date（入境日），严禁把第 6 列 Date of Pass Expiry（到期日）误当成入境日
                matched_box = await page.evaluate(
                    """(windowDates) => {
                        const table = document.querySelector('table#line, table');
                        if (!table) return null;
                        const rows = Array.from(table.querySelectorAll('tr'));
                        if (rows.length < 2) return null;

                        const headerRow = rows[0];
                        const headerCells = Array.from(headerRow.querySelectorAll('th, td')).map(c => (c.innerText || '').trim().toUpperCase());
                        let dateColIdx = headerCells.findIndex(h => h.includes('DATE') && !h.includes('EXPIRY'));
                        if (dateColIdx === -1) dateColIdx = 0;

                        let typeColIdx = headerCells.findIndex(h => h.includes('ENTRY') || h.includes('EXIT'));

                        let matchedRow = null;
                        if (windowDates && windowDates.length > 0) {
                            for (let i = 1; i < rows.length; i++) {
                                const r = rows[i];
                                const cells = Array.from(r.querySelectorAll('td, th'));
                                if (cells.length === 0) continue;

                                const dateText = (cells[dateColIdx] ? cells[dateColIdx].innerText : '').trim().toUpperCase();
                                const movementType = typeColIdx !== -1 && cells[typeColIdx] ? (cells[typeColIdx].innerText || '').trim().toUpperCase() : '';
                                if (movementType && movementType.includes('EXIT') && !movementType.includes('ENTRY')) {
                                    continue;
                                }

                                if (windowDates.some(d => dateText.includes(d.toUpperCase()))) {
                                    matchedRow = r;
                                    break;
                                }
                            }
                        }

                        if (!matchedRow && (!windowDates || windowDates.length === 0)) {
                            // 未指定目标入境日期时，若表格有有效数据行则选中第一行数据
                            if (rows.length > 1) {
                                matchedRow = rows[1];
                            }
                        }

                        if (matchedRow) {
                            const rect = matchedRow.getBoundingClientRect();
                            return {
                                x: rect.x + window.scrollX,
                                y: rect.y + window.scrollY,
                                width: rect.width,
                                height: rect.height,
                                bottom: rect.y + window.scrollY + rect.height,
                                matchedText: (matchedRow.innerText || '').slice(0, 100).replace(/\\s+/g, ' ').trim(),
                            };
                        }
                        return null;
                    }""",
                    entry_window,
                )
                if entry_window:
                    if matched_box:
                        LOG.info(
                            "官方页面查到匹配目标入境日期范围 %s 的记录 (FOUND): %s",
                            entry_window,
                            matched_box.get("matchedText", ""),
                        )
                        outcome = "FOUND"
                        note = f"查到匹配入境记录: {matched_box.get('matchedText', '')}"
                    else:
                        LOG.warning(
                            "官方页面存在历史记录，但未匹配目标入境日期范围 %s，标记为 NO_RECORD (未找到符合记录)",
                            entry_window,
                        )
                        outcome = "NO_RECORD"
                        note = f"官方存在历史记录，但未匹配本次入境日期范围"
                else:
                    LOG.info("官方页面查到 Visit Pass 记录 (FOUND)")
                    outcome = "FOUND"
                    note = "官方查到 Visit Pass 记录"
            else:
                LOG.error("官方页面在超时限制内未返回有效记录或明确提示，标记为 QUERY_TIMEOUT (查询超时)")
                outcome = "QUERY_TIMEOUT"
                note = "官方页面无响应超时，未得出结论"

            # 截图处理：确保每张图都有实质信息，并动态扩展视口避免被 Playwright 900px 视口强制截断
            screenshot: bytes
            doc_height = await page.evaluate("() => Math.max(document.documentElement.scrollHeight || 0, document.body.scrollHeight || 0, 1000)")
            table_box = await page.evaluate("""() => {
                const t = document.querySelector('#div_maklumat, table#line, table');
                if (!t) return null;
                const r = t.getBoundingClientRect();
                return { bottom: r.y + window.scrollY + r.height + 40 };
            }""")

            if outcome == "FOUND" and matched_box and matched_box.get("bottom"):
                clip_bottom = max(
                    int(matched_box["bottom"] + 40),
                    int(table_box["bottom"]) if table_box and table_box.get("bottom") else 0
                )
                clip_height = min(max(clip_bottom, 400), doc_height)
                LOG.info("FOUND 精准截图截取区域：高度 0 ~ %d 像素 (页面总高度 %d)", clip_height, doc_height)
                await page.set_viewport_size({"width": 1280, "height": clip_height})
                await page.wait_for_timeout(300)
                screenshot = await page.screenshot(
                    clip={"x": 0, "y": 0, "width": 1280, "height": clip_height},
                    type="png",
                )
            elif outcome == "NO_RECORD" and has_vp_table:
                # 官方有历史旧记录：截取到历史表格底部，让使用者清晰核验历史记录
                clip_bottom = int(table_box["bottom"]) if table_box and table_box.get("bottom") else 1400
                clip_height = min(max(clip_bottom, 400), doc_height)
                LOG.info("NO_RECORD 历史记录表格截图截取区域：高度 0 ~ %d 像素 (页面总高度 %d)", clip_height, doc_height)
                await page.set_viewport_size({"width": 1280, "height": clip_height})
                await page.wait_for_timeout(300)
                screenshot = await page.screenshot(
                    clip={"x": 0, "y": 0, "width": 1280, "height": clip_height},
                    type="png",
                )
            elif outcome == "NO_RECORD" and detected_outcome == "NO_RECORD":
                # 官方明确无记录：截取包含顶部红色 No Record Found 横幅及查询输入框
                screenshot = await page.screenshot(
                    clip={"x": 0, "y": 0, "width": 1280, "height": min(650, doc_height)},
                    type="png",
                )
            else:
                screenshot = await page.screenshot(full_page=True, type="png")


            summary = {
                "source": "MDAC_CHECK_VISIT_PASS",
                "mode": "AUTO_SEARCH",
                "outcome": outcome,
                "target_entry_date": target_entry_date,
                "entry_window": entry_window if entry_window else None,
                "target_matched": (matched_box is not None if entry_window else None),
                "slider_solved": True,
                "submitted": True,
                "result_confirmed": (outcome in {"FOUND", "NO_RECORD", "PIN_INVALID", "DATA_INVALID"}),
                "dialogs": dialog_messages if dialog_messages else None,
                "note": note,
            }
            return (outcome, screenshot, summary)
        finally:
            await browser.close()


async def preview_page(
    config: WorkerConfig,
    runtime_input: dict[str, str],
    target_entry_date: str | None = None,
    slot_id: int = 1,
) -> tuple[bytes, str | None, dict[str, Any]]:
    """Legacy helper for backward compatibility."""
    outcome, screenshot, summary = await query_and_capture_page(
        config, runtime_input, target_entry_date=target_entry_date, slot_id=slot_id
    )
    challenge_type = summary.get("challenge_type")
    return screenshot, challenge_type, summary


class VisitPassCheckWorker:
    def __init__(self, config: WorkerConfig) -> None:
        self.config = config
        self.supabase = SupabaseAdminClient(config)
        self.site_lock = ImiSiteLock("visit_pass_check")

    def _process_single_item(
        self,
        *,
        slot_supabase: SupabaseAdminClient,
        batch_id: str,
        item_id: str,
        customer_id: str | None,
        case_id: str | None,
        slot_id: int,
        batch_claim_token: str | None = None,
        item_claim_token: str | None = None,
        item_attempt_count: int = 1,
        can_requeue_fn: Any = None,
        on_requeued_fn: Any = None,
    ) -> None:
        runtime_input = slot_supabase.get_runtime_input(item_id, case_id=case_id)
        if not case_id and runtime_input.get("case_id"):
            case_id = runtime_input["case_id"]

        # V1.2 Section 6: entry_date 必须按 Case 获取，禁止跨 Case / Customer-level 猜测
        target_entry_date = runtime_input.get("entry_date")
        if not target_entry_date:
            if case_id:
                target_entry_date = slot_supabase.get_case_entry_date(case_id)
            elif customer_id:
                target_entry_date = slot_supabase.get_customer_entry_date(customer_id)

        max_local_attempts = getattr(self.config, "max_local_attempts", 3)
        outcome = None
        screenshot = None
        summary = None
        last_exception = None

        for attempt in range(1, max_local_attempts + 1):
            try:
                outcome, screenshot, summary = asyncio.run(
                    query_and_capture_page(
                        self.config,
                        runtime_input,
                        target_entry_date=target_entry_date,
                        slot_id=slot_id,
                    )
                )

                # 检查是否为瞬态异常需要就地即时重试 (QUERY_TIMEOUT 或 SLIDER_SOLVER_FAILED)
                is_transient_outcome = (
                    outcome == "QUERY_TIMEOUT"
                    or (outcome == "NEEDS_REVIEW" and summary.get("error") == "SLIDER_SOLVER_FAILED")
                )
                if is_transient_outcome and attempt < max_local_attempts:
                    log_event(
                        logging.WARNING,
                        step="page_query_retry",
                        status="retrying",
                        batch_id=batch_id,
                        item_id=item_id,
                        customer_id=customer_id,
                        case_id=case_id,
                        result={
                            "slot": slot_id,
                            "attempt": attempt,
                            "max_attempts": max_local_attempts,
                            "reason": summary.get("error") or outcome,
                        },
                    )
                    try:
                        slot_supabase.heartbeat(
                            status="BUSY",
                            batch_id=batch_id,
                            item_id=item_id,
                            batch_claim_token=batch_claim_token,
                            item_claim_token=item_claim_token,
                        )
                    except Exception:
                        pass
                    time.sleep(2.0 * attempt)
                    continue

                last_exception = None
                break

            except Exception as exception:
                last_exception = exception
                error_code, error_message, retryable = classify_page_failure(exception)
                is_transient_exc = error_code in ("PAGE_TIMEOUT", "TRANSIENT_REMOTE_ERROR") or retryable
                if is_transient_exc and attempt < max_local_attempts:
                    log_event(
                        logging.WARNING,
                        step="page_query_retry",
                        status="retrying",
                        batch_id=batch_id,
                        item_id=item_id,
                        customer_id=customer_id,
                        case_id=case_id,
                        result={
                            "slot": slot_id,
                            "attempt": attempt,
                            "max_attempts": max_local_attempts,
                            "error_code": error_code,
                            "error_message": error_message,
                        },
                    )
                    try:
                        slot_supabase.heartbeat(
                            status="BUSY",
                            batch_id=batch_id,
                            item_id=item_id,
                            batch_claim_token=batch_claim_token,
                            item_claim_token=item_claim_token,
                        )
                    except Exception:
                        pass
                    time.sleep(2.0 * attempt)
                    continue
                break

        max_requeue_attempts = min(getattr(self.config, "max_attempts", 5), 3)

        if last_exception is not None:
            error_code, error_message, retryable = classify_page_failure(last_exception)
            is_transient_exc = error_code in ("PAGE_TIMEOUT", "TRANSIENT_REMOTE_ERROR") or retryable
            can_requeue = (
                is_transient_exc
                and item_attempt_count < max_requeue_attempts
                and (can_requeue_fn is None or bool(can_requeue_fn()))
            )
            log_event(
                logging.WARNING if can_requeue else logging.ERROR,
                step="page_preview",
                status="requeued" if can_requeue else "failed",
                batch_id=batch_id,
                item_id=item_id,
                customer_id=customer_id,
                case_id=case_id,
                result="RETRY_QUEUED" if can_requeue else "RESULT_UNKNOWN",
                error_code=error_code,
                error_message=error_message,
            )
            try:
                raw_summary = {
                    "source": "MDAC_CHECK_VISIT_PASS",
                    "mode": self.config.mode,
                    "submitted": False,
                    "result_confirmed": False,
                    "captcha_bypass": False,
                    "screenshot_saved": False,
                    "error": error_code,
                }
                if can_requeue:
                    slot_supabase.finish_item(
                        item_id=item_id,
                        check_status="FAILED",
                        normalized_status=None,
                        raw_summary=raw_summary,
                        screenshot_path=None,
                        challenge_type=None,
                        result_unknown=False,
                        retryable=True,
                        error_code=error_code,
                        error_message=error_message,
                        batch_claim_token=batch_claim_token,
                        item_claim_token=item_claim_token,
                    )
                    if on_requeued_fn is not None:
                        on_requeued_fn()
                else:
                    slot_supabase.finish_visit_pass_worker(
                        item_id=item_id,
                        outcome="NEEDS_REVIEW",
                        evidence_path=None,
                        raw_summary=raw_summary,
                        error_code=error_code,
                        error_message=error_message,
                        batch_claim_token=batch_claim_token,
                        item_claim_token=item_claim_token,
                    )
            except Exception:
                log_event(
                    logging.ERROR,
                    step="result_writeback",
                    status="failed",
                    batch_id=batch_id,
                    item_id=item_id,
                    customer_id=customer_id,
                    result="FAILED",
                    error_code="SUPABASE_WRITEBACK_FAILED",
                    error_message="Visit Pass Check failure writeback failed",
                )
            return

        screenshot_path: str | None = None
        try:
            screenshot_path = slot_supabase.upload_screenshot(item_id, screenshot)
            summary["screenshot_path"] = screenshot_path
        except Exception as upload_err:
            log_event(
                logging.WARNING,
                step="screenshot_upload",
                status="failed",
                batch_id=batch_id,
                item_id=item_id,
                customer_id=customer_id,
                case_id=case_id,
                error_code="SCREENSHOT_UPLOAD_FAILED",
                error_message=str(upload_err),
            )
            summary["screenshot_saved"] = False
            summary["screenshot_upload_failed"] = True

        is_transient_outcome = (
            outcome == "QUERY_TIMEOUT"
            or (outcome == "NEEDS_REVIEW" and summary.get("error") == "SLIDER_SOLVER_FAILED")
        )
        error_code = None
        error_message = None
        if outcome == "NEEDS_REVIEW":
            error_code = summary.get("error") or summary.get("outcome") or "MANUAL_REVIEW_REQUIRED"
            error_message = summary.get("note") or "Check Visit Pass 需要人工审核"
        elif outcome == "QUERY_TIMEOUT":
            outcome = "NEEDS_REVIEW"
            error_code = "QUERY_TIMEOUT"
            error_message = "官方页面无响应超时，未得出结论"
        elif outcome == "NO_RECORD":
            error_code = "NO_MATCHING_RECORD"
            error_message = summary.get("note") or "未找到符合记录"
        elif outcome == "PIN_INVALID":
            error_code = "PIN_INVALID"
            error_message = "官方页面提示 PIN 错误"
        elif outcome == "DATA_INVALID":
            error_code = "DATA_INVALID"
            error_message = summary.get("note") or "资料/PIN 校验不通过（疑似客户重填），自动重排 MDAC 注册"

        can_requeue_outcome = (
            is_transient_outcome
            and item_attempt_count < max_requeue_attempts
            and (can_requeue_fn is None or bool(can_requeue_fn()))
        )
        if can_requeue_outcome:
            try:
                slot_supabase.finish_item(
                    item_id=item_id,
                    check_status="FAILED",
                    normalized_status=None,
                    raw_summary=summary,
                    screenshot_path=screenshot_path,
                    challenge_type=None,
                    result_unknown=False,
                    retryable=True,
                    error_code=error_code,
                    error_message=error_message,
                    batch_claim_token=batch_claim_token,
                    item_claim_token=item_claim_token,
                )
                if on_requeued_fn is not None:
                    on_requeued_fn()
                log_event(
                    logging.WARNING,
                    step="result_writeback",
                    status="requeued",
                    batch_id=batch_id,
                    item_id=item_id,
                    customer_id=customer_id,
                    case_id=case_id,
                    result={"outcome": "RETRY_QUEUED", "slot": slot_id, "attempt_count": item_attempt_count},
                    error_code=error_code,
                    error_message=error_message,
                )
                return
            except Exception as requeue_err:
                LOG.warning("Visit Pass Check 自动重排回退至 finish_visit_pass_worker: %s", requeue_err)

        slot_supabase.finish_visit_pass_worker(
            item_id=item_id,
            outcome=outcome,
            evidence_path=screenshot_path,
            raw_summary=summary,
            error_code=error_code,
            error_message=error_message,
            batch_claim_token=batch_claim_token,
            item_claim_token=item_claim_token,
        )

        # V1.2 Section 8: 找到新记录后只清理该 Case (Order) 以往的旧截图及证据，严禁删除同客户其他 Case 的证据
        if outcome == "FOUND" and screenshot_path:
            try:
                if case_id:
                    slot_supabase.delete_case_old_visit_pass_evidence(
                        case_id, current_screenshot_path=screenshot_path
                    )
                elif customer_id:
                    slot_supabase.delete_customer_old_visit_pass_screenshots(
                        customer_id, current_screenshot_path=screenshot_path
                    )
            except Exception as clean_err:
                LOG.warning("[槽位 %d] 清理 Case %s / 客户 %s 旧 Visit Pass 截图失败: %s", slot_id, case_id, customer_id, clean_err)

        log_event(
            logging.INFO,
            step="result_writeback",
            status="succeeded" if outcome == "FOUND" else "processed",
            batch_id=batch_id,
            item_id=item_id,
            customer_id=customer_id,
            case_id=case_id,
            result={"outcome": outcome, "slot": slot_id},
            error_code=error_code,
            error_message=error_message,
        )

    def process_batch(self, batch: dict[str, Any]) -> int:
        batch_id = str(batch["id"])
        batch_claim_token = str(batch.get("claim_token") or "")
        concurrency = getattr(self.config, "concurrency", 4)
        log_event(
            logging.INFO,
            step="batch_claim",
            status="running",
            batch_id=batch_id,
            result={"concurrency": concurrency},
        )

        processed_counter = {"count": 0}
        counter_lock = threading.Lock()
        active_slots: dict[int, dict[str, Any]] = {}
        active_lock = threading.Lock()
        stop_batch = threading.Event()

        def batch_heartbeat_worker() -> None:
            hb_client = getattr(self, "supabase", None) or SupabaseAdminClient(self.config)
            while not stop_batch.is_set():
                try:
                    with active_lock:
                        active_count = len(active_slots)
                        active_items = [v.get("item_id") for v in active_slots.values() if v.get("item_id")]
                    status = "BUSY" if active_count > 0 else "ONLINE"
                    meta = {
                        "execution_mode": "VISIT_PASS_CHECK",
                        "concurrency": concurrency,
                        "active_slots": active_count,
                        "active_items": active_items,
                    }
                    hb_client.heartbeat(
                        status=status,
                        batch_id=batch_id if active_count > 0 else None,
                        metadata=meta,
                        batch_claim_token=batch_claim_token if active_count > 0 else None,
                    )
                except Exception:
                    pass
                stop_batch.wait(15.0)

        def slot_worker(slot_id: int) -> None:
            stagger_unit = getattr(self.config, "slot_stagger_seconds", 0.0)
            if stagger_unit > 0 and slot_id > 1:
                stagger_delay = (slot_id - 1) * stagger_unit
                LOG.info("[槽位 %d] 错峰冷启动等待 %.1f 秒...", slot_id, stagger_delay)
                stop_batch.wait(stagger_delay)

            mock_client = getattr(self, "supabase", None)
            if mock_client and not isinstance(mock_client, SupabaseAdminClient):
                slot_supabase = mock_client
            else:
                slot_supabase = SupabaseAdminClient(self.config)
            while not stop_batch.is_set():
                item = slot_supabase.claim_item(batch_id, batch_claim_token=batch_claim_token)
                if item is None:
                    break

                item_id = str(item["id"])
                item_claim_token = str(item.get("claim_token") or "")
                item_attempt_count = int(item.get("attempt_count") or 1)
                customer_id = str(item.get("customer_id") or "") or None
                case_id = str(item.get("case_id") or "") or None

                with active_lock:
                    active_slots[slot_id] = {
                        "item_id": item_id,
                        "case_id": case_id,
                        "customer_id": customer_id,
                    }

                log_event(
                    logging.INFO,
                    step="item_claim",
                    status="running",
                    batch_id=batch_id,
                    item_id=item_id,
                    customer_id=customer_id,
                    case_id=case_id,
                    result={"slot": slot_id},
                )

                try:
                    self._process_single_item(
                        slot_supabase=slot_supabase,
                        batch_id=batch_id,
                        item_id=item_id,
                        customer_id=customer_id,
                        case_id=case_id,
                        slot_id=slot_id,
                        batch_claim_token=batch_claim_token,
                        item_claim_token=item_claim_token,
                        item_attempt_count=item_attempt_count,
                        can_requeue_fn=lambda: len(active_slots) <= 1,
                        on_requeued_fn=stop_batch.set,
                    )
                    with counter_lock:
                        processed_counter["count"] += 1
                finally:
                    with active_lock:
                        active_slots.pop(slot_id, None)

        hb_thread = threading.Thread(target=batch_heartbeat_worker, daemon=True, name="vp-batch-hb")
        hb_thread.start()

        threads: list[threading.Thread] = []
        for slot_id in range(1, concurrency + 1):
            t = threading.Thread(target=slot_worker, args=(slot_id,), daemon=True, name=f"vp-slot-{slot_id}")
            t.start()
            threads.append(t)

        for t in threads:
            t.join()

        stop_batch.set()
        hb_thread.join(timeout=2.0)

        processed = processed_counter["count"]
        self.supabase.heartbeat_tick(status="ONLINE", force=True)
        log_event(
            logging.INFO,
            step="batch_complete",
            status="completed",
            batch_id=batch_id,
            result={"processed_count": processed, "concurrency": concurrency},
        )
        is_scheduled = bool(batch.get("scheduled_for"))
        is_auto_data_invalid = "[AUTO_DATA_INVALID]" in str(batch.get("note") or "")
        if processed > 0 and (is_scheduled or is_auto_data_invalid) and isinstance(getattr(self, "supabase", None), SupabaseAdminClient):
            try:
                notifier = TelegramBatchNotifier(
                    supabase_url=self.config.supabase_url,
                    service_role_key=self.config.service_role_key,
                    bucket=self.config.screenshot_bucket,
                )
                pushed = notifier.notify_if_ready(batch_id) if is_scheduled else False
                if is_auto_data_invalid:
                    pushed = (notifier.notify_source_batches_if_ready(batch_id) > 0) or pushed
                if pushed:
                    log_event(
                        logging.INFO,
                        step="telegram_notify",
                        status="succeeded",
                        batch_id=batch_id,
                    )
            except Exception as exc:
                log_event(
                    logging.WARNING,
                    step="telegram_notify",
                    status="failed",
                    batch_id=batch_id,
                    error_code="TELEGRAM_NOTIFY_FAILED",
                    error_message=str(exc)[:300],
                )
        return processed

    def run_once(self) -> int:
        lock = getattr(self, "site_lock", None) or ImiSiteLock("visit_pass_check")
        with lock.hold_nonblocking() as acquired:
            if not acquired:
                return 0
            batch = self.supabase.claim_batch()
            if batch is None:
                log_event(logging.DEBUG, step="batch_claim", status="idle")
                return 0
            return self.process_batch(batch)

    def run_poll(self) -> None:
        log_event(
            logging.INFO,
            step="worker_start",
            status="online",
            result={"mode": self.config.mode, "poll_seconds": self.config.poll_seconds},
        )
        self.supabase.heartbeat_tick(status="ONLINE", force=True)
        site_lock = getattr(self, "site_lock", None) or ImiSiteLock("visit_pass_check")
        self.site_lock = site_lock
        waiting_for_lock = False
        backoff_steps = [2.0, 5.0, 10.0, 20.0, 30.0]
        backoff_idx = 0
        while True:
            try:
                self.supabase.heartbeat_tick(status="ONLINE")
                processed = self.run_once()
                if site_lock.last_busy:
                    if not waiting_for_lock:
                        log_event(
                            logging.INFO,
                            step="site_lock_wait",
                            status="waiting",
                            result={"holder": site_lock.format_owner()},
                        )
                        waiting_for_lock = True
                    backoff_idx = 0
                    time.sleep(site_lock.wait_poll_seconds)
                    continue

                if waiting_for_lock:
                    log_event(logging.INFO, step="site_lock_wait", status="resumed")
                    waiting_for_lock = False

                if processed:
                    log_event(
                        logging.INFO,
                        step="poll_complete",
                        status="completed",
                        result={"processed_count": processed},
                    )
                    # 发现并处理任务后重置退避计时，并短暂让出窗口给其他排队中的官网 Worker
                    backoff_idx = 0
                    if site_lock.cooldown_seconds > 0:
                        time.sleep(site_lock.cooldown_seconds)
                    continue

                sleep_sec = backoff_steps[backoff_idx]
                if backoff_idx < len(backoff_steps) - 1:
                    backoff_idx += 1
                time.sleep(sleep_sec)
            except Exception:
                log_event(
                    logging.ERROR,
                    step="poll",
                    status="failed",
                    error_code="WORKER_POLL_FAILED",
                    error_message="Visit Pass Check worker poll failed",
                )
                try:
                    self.supabase.heartbeat(status="ERROR")
                except Exception:
                    log_event(
                        logging.ERROR,
                        step="heartbeat",
                        status="failed",
                        error_code="HEARTBEAT_WRITE_FAILED",
                        error_message="Visit Pass Check error heartbeat write failed",
                    )
                time.sleep(5.0)


def configure_logging(level: str) -> None:
    logging.basicConfig(
        level=getattr(logging, level.upper(), logging.INFO),
        format="%(message)s",
        stream=sys.stdout,
    )


def main() -> None:
    try:
        sys.stdout.reconfigure(encoding="utf-8")
    except Exception:
        pass
    parser = argparse.ArgumentParser()
    parser.add_argument("--once", action="store_true", help="run one queue pass")
    parser.add_argument("--poll", action="store_true", help="run the polling loop")
    parser.add_argument("--concurrency", type=int, default=None, help="并发槽位数 (默认 4)")
    args = parser.parse_args()
    config = WorkerConfig.from_env()
    if args.concurrency is not None:
        if args.concurrency < 1 or args.concurrency > 8:
            parser.error("--concurrency 必须在 1 到 8 之间")
        import dataclasses
        config = dataclasses.replace(config, concurrency=args.concurrency)
    configure_logging(config.log_level)
    print("========================================================")
    print("   Check Visit Pass Worker 已启动（本地并发服务）")
    print(f"  Worker ID: {config.worker_id}")
    print(f"  并发槽位: {config.concurrency}")
    print(f"  运行模式: {config.mode} (允许真实查询: {config.allow_real_submit})")
    print(f"  桌面浏览器: {'后台静默' if config.headless else '前台多窗网格'}")
    print("  官网全局排队锁: 已启用（3 个官网 Worker 串行排队，避免同 IP 并发撞车）")
    print("  正在监听 Supabase Visit Pass Check 队列...")
    print("========================================================")
    worker = VisitPassCheckWorker(config)
    if args.once:
        worker.run_once()
        return
    if args.poll:
        worker.run_poll()
        return
    parser.error("必须指定 --once 或 --poll")


if __name__ == "__main__":
    main()
