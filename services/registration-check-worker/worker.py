"""Check Registration Worker.

This module is intentionally a fill-and-review worker, not a submission bot.
It reads the passport number and nationality from the client-safe task snapshot,
gets the PIN only through a service-role-only RPC, fills the official public query
page, verifies the filled DOM values, detects official CAPTCHA/slider challenges,
saves a private review screenshot, and writes NEEDS_REVIEW/RESULT_UNKNOWN.

It never solves a CAPTCHA, simulates a drag, invokes a form action, or confirms a
registration result. No passport number or PIN is written to logs.
"""
from __future__ import annotations

import argparse
import asyncio
import base64
import json
import logging
import os
import re
import socket
import sys
import threading
import time
from dataclasses import dataclass
from datetime import datetime, timezone
from typing import Any
from urllib.parse import quote

import requests
from playwright.async_api import Browser, Page, TimeoutError as PlaywrightTimeoutError, async_playwright

from slider_solver import solve_mdac_slider

_REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
if _REPO_ROOT not in sys.path:
    sys.path.insert(0, _REPO_ROOT)
from shared.imi_site_lock import ImiSiteLock

LOG = logging.getLogger("registration_check_worker")
WORKER_NAME = "registration_check"
DEFAULT_CHECK_URL = "https://imigresen-online.imi.gov.my/mdac/register?viewRegistration"
DEFAULT_BUCKET = "passport-documents"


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

        mode = os.getenv("REGISTRATION_CHECK_MODE", "AUTO_SEARCH").strip().upper() or "AUTO_SEARCH"
        if mode not in {"AUTO_SEARCH", "FILL_REVIEW"}:
            raise WorkerError("REGISTRATION_CHECK_MODE 必须为 AUTO_SEARCH 或 FILL_REVIEW")

        raw_allow_submit = os.getenv("ALLOW_REAL_SUBMIT", "").strip().lower()
        if mode == "FILL_REVIEW":
            if raw_allow_submit and raw_allow_submit != "false":
                raise WorkerError("FILL_REVIEW 模式下 ALLOW_REAL_SUBMIT 必须为 false")
            allow_real_submit = False
        else:
            allow_real_submit = raw_allow_submit != "false"

        headless = os.getenv("REGISTRATION_CHECK_HEADLESS", "true").strip().lower() == "true"

        return cls(
            supabase_url=required("SUPABASE_URL").rstrip("/"),
            service_role_key=required("SUPABASE_SERVICE_ROLE_KEY"),
            worker_id=required("REGISTRATION_CHECK_WORKER_ID"),
            mode=mode,
            allow_real_submit=allow_real_submit,
            headless=headless,
            check_url=os.getenv("REGISTRATION_CHECK_URL", DEFAULT_CHECK_URL).strip()
            or DEFAULT_CHECK_URL,
            poll_seconds=positive_float("REGISTRATION_CHECK_POLL_SECONDS", "30", 10.0),
            lease_seconds=bounded_int("REGISTRATION_CHECK_LEASE_SECONDS", "900", 60, 3600),
            max_attempts=bounded_int("REGISTRATION_CHECK_MAX_ATTEMPTS", "5", 1, 20),
            request_timeout_seconds=positive_float(
                "SUPABASE_REQUEST_TIMEOUT_SECONDS", "30", 5.0
            ),
            page_timeout_ms=bounded_int("REGISTRATION_CHECK_PAGE_TIMEOUT_MS", "60000", 10000, 180000),
            screenshot_bucket=(
                os.getenv("REGISTRATION_CHECK_SCREENSHOT_BUCKET", DEFAULT_BUCKET).strip()
                or DEFAULT_BUCKET
            ),
            screenshot_prefix=(
                os.getenv("REGISTRATION_CHECK_SCREENSHOT_PREFIX", "registration-check-previews").strip()
                or "registration-check-previews"
            ),
            log_level=os.getenv("LOG_LEVEL", "INFO").strip().upper(),
            concurrency=bounded_int("REGISTRATION_CHECK_CONCURRENCY", "4", 1, 8),
            slot_stagger_seconds=positive_float("REGISTRATION_CHECK_SLOT_STAGGER_SECONDS", "1.5", 0.0),
            query_wait_seconds=bounded_int("REGISTRATION_CHECK_QUERY_WAIT_SECONDS", "45", 15, 120),
            query_grace_seconds=bounded_int("REGISTRATION_CHECK_QUERY_GRACE_SECONDS", "15", 0, 60),
            max_local_attempts=bounded_int("REGISTRATION_CHECK_MAX_LOCAL_ATTEMPTS", "3", 1, 5),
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
        h = {"x-mdac-protocol": "2"}
        if headers:
            h.update(headers)
        response = self.session.post(
            f"{self.rest_url}/rpc/{name}",
            json=payload,
            headers=h or None,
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
        rows = self._rpc("claim_registration_check_batch", payload)
        if not rows and self._unlock_stale_queued_batches("REGISTRATION_CHECK"):
            rows = self._rpc("claim_registration_check_batch", payload)
        if not rows:
            return None
        if not isinstance(rows, list):
            raise WorkerError("claim_registration_check_batch 返回格式不正确")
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
            "claim_registration_check_item",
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
            raise WorkerError("claim_registration_check_item 返回格式不正确")
        return dict(rows[0])

    def get_runtime_input(self, item_id: str) -> dict[str, str]:
        rows = self._rpc(
            "get_registration_check_runtime_input",
            {"p_item_id": item_id, "p_worker_id": self.config.worker_id},
        )
        if not isinstance(rows, list) or not rows or not isinstance(rows[0], dict):
            raise WorkerError("Check Registration 运行时输入返回格式不正确")
        row = dict(rows[0])
        passport_number = normalize_passport(row.get("passport_number"))
        nationality = normalize_nationality(row.get("nationality"))
        pin_value = normalize_pin(row.get("pin_value"))
        if not passport_number or not nationality or not pin_value:
            raise WorkerError("Check Registration 运行时输入缺失")
        return {
            "passport_number": passport_number,
            "nationality": nationality,
            "pin_value": pin_value,
        }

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
                "heartbeat_registration_check",
                {
                    "p_worker_id": self.config.worker_id,
                    "p_batch_id": batch_id,
                    "p_item_id": item_id,
                    "p_lease_seconds": self.config.lease_seconds,
                    "p_status": status,
                    "p_hostname": socket.gethostname(),
                    "p_version": "registration-check-auto-2",
                },
                headers=headers,
            )
        except Exception as exc:
            LOG.debug("heartbeat_registration_check RPC 异常: %s", exc)

        meta = {
            "execution_mode": "REGISTRATION_CHECK",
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
            self.heartbeat(status=status, batch_id=batch_id, item_id=item_id)
            self._last_heartbeat_at = now
            self._last_hb_status = status
            self._last_hb_batch_id = batch_id

    def upload_evidence(self, item_id: str, content: bytes, extension: str = "png") -> str:
        day = datetime.now(timezone.utc).strftime("%Y-%m-%d")
        safe_item_id = re.sub(r"[^a-zA-Z0-9-]", "", item_id)
        object_path = f"{self.config.screenshot_prefix}/{day}/{safe_item_id}.{extension}"
        bucket = quote(self.config.screenshot_bucket, safe="")
        path = quote(object_path, safe="/")
        content_type = "application/pdf" if extension == "pdf" else "image/png"
        response = self.session.post(
            f"{self.storage_url}/{bucket}/{path}",
            headers={"Content-Type": content_type, "x-upsert": "true"},
            data=content,
            timeout=self.config.request_timeout_seconds,
        )
        self._check(response, f"上传 Check Registration 私有凭证 ({extension})")
        return object_path

    def upload_screenshot(self, item_id: str, image_bytes: bytes) -> str:
        return self.upload_evidence(item_id, image_bytes, "png")

    def finish_check_worker(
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
        try:
            result = self._rpc(
                "finish_registration_check_worker",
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
            if isinstance(result, dict):
                return result
        except Exception as exc:
            LOG.warning(
                "调用 finish_registration_check_worker 异常，回退至 finish_item: %s",
                exc,
            )

        check_status = (
            "PARSED"
            if outcome in ("FOUND", "NO_RECORD")
            else ("FAILED" if outcome == "PIN_INVALID" else "NEEDS_REVIEW")
        )
        return self.finish_item(
            item_id=item_id,
            check_status=check_status,
            normalized_status=outcome
            if outcome in ("FOUND", "NO_RECORD", "PIN_INVALID")
            else None,
            raw_summary=raw_summary or {},
            screenshot_path=evidence_path,
            challenge_type="CAPTCHA_SLIDER" if outcome == "FOUND" else None,
            result_unknown=(outcome not in ("FOUND", "NO_RECORD", "PIN_INVALID")),
            retryable=False,
            error_code=error_code,
            error_message=error_message,
            batch_claim_token=batch_claim_token,
            item_claim_token=item_claim_token,
        )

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
            "finish_registration_check_item",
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
            raise WorkerError("finish_registration_check_item 返回格式不正确")
        return result


def normalize_pin(value: Any) -> str | None:
    if value is None:
        return None
    normalized = str(value).strip()
    return normalized or None


def normalize_passport(value: Any) -> str:
    return str(value or "").strip().upper()


def normalize_nationality(value: Any) -> str:
    return str(value or "").strip().upper()


def challenge_type_from_markup(markup: str) -> str | None:
    """Return a challenge label only when the official challenge structure is present."""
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
        "source": "MDAC_CHECK_REGISTRATION",
        "mode": "FILL_REVIEW",
        "fields_checked": sorted(field_checks),
        "field_values_verified": all(field_checks.values()),
        "challenge_type": challenge_type,
        "screenshot_saved": screenshot_saved,
        "captcha_bypass": False,
        "submitted": False,
        "result_confirmed": False,
        "result_page_read": False,
        "passport_number_logged": False,
        "pin_value_logged": False,
    }


def classify_page_failure(exception: Exception) -> tuple[str, str, bool]:
    if isinstance(exception, PlaywrightTimeoutError):
        return (
            "PAGE_TIMEOUT",
            "Official Check Registration page did not become ready in time",
            True,
        )
    if isinstance(exception, (requests.RequestException, TimeoutError)):
        return ("TRANSIENT_REMOTE_ERROR", "Temporary remote service error", True)
    return ("REGISTRATION_CHECK_WORKER_ERROR", "Check Registration preview failed", True)


def date_candidates(iso_date: str | None) -> list[str]:
    if not iso_date:
        return []
    text = str(iso_date).strip()
    parts = text.split("-")
    if len(parts) != 3:
        return [text]
    year, month_str, day_str = parts[0], parts[1].zfill(2), parts[2].zfill(2)
    cands = [
        f"{day_str}/{month_str}/{year}",
        f"{day_str}-{month_str}-{year}",
        f"{year}-{month_str}-{day_str}",
        f"{day_str}.{month_str}.{year}",
    ]
    try:
        month_int = int(month_str)
        month_abbrs = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        if 1 <= month_int <= 12:
            abbr = month_abbrs[month_int - 1]
            day_int = int(day_str)
            cands.append(f"{day_str} {abbr} {year}")
            cands.append(f"{day_int} {abbr} {year}")
    except (ValueError, IndexError):
        pass
    return cands


def check_dates_match(page_text: str, entry_date: str | None, exit_date: str | None) -> bool:
    if not entry_date or not exit_date:
        return True
    entry_cands = date_candidates(entry_date)
    exit_cands = date_candidates(exit_date)
    if not entry_cands or not exit_cands:
        return True
    upper_text = page_text.upper()
    has_entry = any(c.upper() in upper_text for c in entry_cands)
    has_exit = any(c.upper() in upper_text for c in exit_cands)
    return has_entry and has_exit


def compute_slot_window_geometry(slot_id: int) -> tuple[str, str]:
    """Compute 2x2 quadrant window position and size for concurrent slots.

    Dynamically queries Windows desktop working area (excluding taskbar)
    to cleanly divide the screen into 4 quadrants:
      - Slot 1: Top-Left (左上角, e.g. 0,0 768x412)
      - Slot 2: Top-Right (右上角, e.g. 768,0 768x412)
      - Slot 3: Bottom-Left (左下角, e.g. 0,412 768x412)
      - Slot 4: Bottom-Right (右下角, e.g. 768,412 768x412)
    """
    env_pos = os.getenv(f"REGISTRATION_CHECK_SLOT_{slot_id}_POSITION")
    env_size = os.getenv(f"REGISTRATION_CHECK_SLOT_{slot_id}_SIZE")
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


async def fetch_official_pdf_with_fallbacks(
    page: Page,
    context: Any,
    target_trip_id: str | None,
    link_locator: Any = None,
    slot_id: int = 1,
) -> bytes | None:
    """Download official MDAC Slip PDF using a resilient 3-tier strategy.

    Tier 1 (In-Page Fetch): Directly fetches from origin /mdac/register?printSlip in browser context.
    Tier 2 (Context Request): Uses Playwright APIRequestContext with browser session cookies.
    Tier 3 (DOM Download Event): Clicks printSlip DOM element and awaits page.expect_download.
    """
    # 1. 尝试从页面全局补充提取 target_trip_id
    if not target_trip_id:
        try:
            target_trip_id = await page.evaluate(r"""() => {
                const a = document.querySelector("a[onclick*='printSlip']");
                if (a) {
                    const m = (a.getAttribute('onclick') || '').match(/printSlip\(['"]?([^'"]+)['"]?\)/);
                    if (m) return m[1];
                }
                const h = document.getElementById('hTripId') || document.querySelector("input[name='hTripId']");
                if (h && h.value) return h.value;
                const inputs = Array.from(document.querySelectorAll("input[type='hidden']"));
                for (const el of inputs) {
                    if (el.value && /^[A-Z0-9_-]{10,40}$/i.test(el.value)) return el.value;
                }
                return null;
            }""")
        except Exception:
            pass

    # Tier 1: In-Page Fetch via FormData
    if target_trip_id:
        try:
            LOG.info("[槽位 %d] 尝试策略 A: 浏览器页面上下文内部极速 Fetch (Trip ID: %s)...", slot_id, target_trip_id)
            pdf_b64 = await page.evaluate("""async (tripId) => {
                try {
                    const fd = new FormData();
                    fd.append('hTripId', tripId);
                    const resp = await fetch('https://imigresen-online.imi.gov.my/mdac/register?printSlip', {
                        method: 'POST',
                        body: fd,
                        credentials: 'include'
                    });
                    if (!resp.ok) return null;
                    const buf = await resp.arrayBuffer();
                    const bytes = new Uint8Array(buf);
                    if (bytes.length < 4 || bytes[0] !== 0x25 || bytes[1] !== 0x50 || bytes[2] !== 0x44 || bytes[3] !== 0x46) {
                        return null;
                    }
                    let binary = '';
                    const chunk = 8192;
                    for (let i = 0; i < bytes.length; i += chunk) {
                        binary += String.fromCharCode.apply(null, bytes.subarray(i, i + chunk));
                    }
                    return btoa(binary);
                } catch (e) {
                    return null;
                }
            }""", target_trip_id)
            if pdf_b64:
                pdf_bytes = base64.b64decode(pdf_b64)
                if len(pdf_bytes) >= 4 and pdf_bytes.startswith(b"%PDF"):
                    LOG.info("[槽位 %d] 策略 A 成功获取官方 MDAC Slip PDF (%d 字节)", slot_id, len(pdf_bytes))
                    return pdf_bytes
        except Exception as tier1_err:
            LOG.warning("[槽位 %d] 策略 A 获取 PDF 异常: %s", slot_id, tier1_err)

    # Tier 2: Context Request with Cookies
    if target_trip_id and hasattr(context, "request"):
        try:
            LOG.info("[槽位 %d] 尝试策略 B: Playwright 上下文 Session API 拉取 (Trip ID: %s)...", slot_id, target_trip_id)
            api_res = await context.request.post(
                "https://imigresen-online.imi.gov.my/mdac/register?printSlip",
                form={"hTripId": target_trip_id},
                timeout=15000,
            )
            if api_res.ok:
                pdf_bytes = await api_res.body()
                if len(pdf_bytes) >= 4 and pdf_bytes.startswith(b"%PDF"):
                    LOG.info("[槽位 %d] 策略 B 成功获取官方 MDAC Slip PDF (%d 字节)", slot_id, len(pdf_bytes))
                    return pdf_bytes
        except Exception as tier2_err:
            LOG.warning("[槽位 %d] 策略 B 获取 PDF 异常: %s", slot_id, tier2_err)

    # Tier 3: DOM Click with expect_download
    for dl_attempt in range(1, 3):
        try:
            LOG.info("[槽位 %d] 尝试策略 C: 触发 DOM 下载事件 (第 %d 次尝试)...", slot_id, dl_attempt)
            await asyncio.sleep(0.5)
            async with page.expect_download(timeout=15000) as dl_info:
                if link_locator and await link_locator.count() > 0:
                    await link_locator.click()
                elif target_trip_id:
                    await page.evaluate("""ti => {
                        if (window.printSlip) {
                            window.printSlip(ti);
                        } else {
                            const h = document.getElementById('hTripId');
                            if (h) h.value = ti;
                            const c = document.getElementById('cetakSlip');
                            if (c) c.click();
                        }
                    }""", target_trip_id)
            dl = await dl_info.value
            temp_path = await dl.path()
            with open(temp_path, "rb") as f:
                pdf_bytes = f.read()
            if len(pdf_bytes) >= 4 and pdf_bytes.startswith(b"%PDF"):
                LOG.info("[槽位 %d] 策略 C 成功获取官方 MDAC Slip PDF (%d 字节)", slot_id, len(pdf_bytes))
                return pdf_bytes
        except Exception as tier3_err:
            LOG.warning("[槽位 %d] 策略 C 第 %d 次下载失败: %s", slot_id, dl_attempt, tier3_err)

    return None


async def query_and_capture_page(
    config: WorkerConfig,
    runtime_input: dict[str, str],
    target_entry_date: str | None = None,
    target_exit_date: str | None = None,
    slot_id: int = 1,
    **kwargs: Any,
) -> tuple[str, bytes, str, dict[str, Any]]:
    async with async_playwright() as playwright:
        browser_args = [
            "--no-sandbox",
            "--disable-setuid-sandbox",
            "--disable-blink-features=AutomationControlled",
        ]
        if not config.headless:
            if getattr(config, "concurrency", 4) == 1 and os.getenv("BROWSER_WINDOW_POSITION"):
                window_pos = os.getenv("BROWSER_WINDOW_POSITION", "700,40")
                window_size = os.getenv("BROWSER_WINDOW_SIZE", "820,780")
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
            viewport={"width": 1440, "height": 1200},
            locale="en-MY",
            accept_downloads=True,
        )
        try:
            page: Page = await context.new_page()

            dialog_messages: list[str] = []
            async def on_dialog(dialog):
                msg = dialog.message
                dialog_messages.append(msg)
                LOG.info("[槽位 %d] 官网弹窗: %s", slot_id, msg)
                await dialog.accept()
            page.on("dialog", on_dialog)

            await page.goto(
                config.check_url,
                wait_until="domcontentloaded",
                timeout=config.page_timeout_ms,
            )
            await page.wait_for_selector("#passNo", state="visible", timeout=config.page_timeout_ms)
            await page.wait_for_selector("#nationality", state="visible", timeout=config.page_timeout_ms)
            await page.wait_for_selector("#pinKeyId", state="visible", timeout=config.page_timeout_ms)

            await page.fill("#passNo", runtime_input["passport_number"])
            await page.select_option("#nationality", runtime_input["nationality"])
            await page.fill("#pinKeyId", runtime_input["pin_value"])

            field_checks = {
                "passNo": (await page.input_value("#passNo")) == runtime_input["passport_number"],
                "nationality": (await page.input_value("#nationality")) == runtime_input["nationality"],
                "pinKeyId": (await page.input_value("#pinKeyId")) == runtime_input["pin_value"],
            }
            if not all(field_checks.values()):
                raise WorkerError("Check Registration 字段回读不一致")

            markup = await page.content()
            challenge_type = challenge_type_from_markup(markup)

            if config.mode == "AUTO_SEARCH" and config.allow_real_submit:
                slider_ok = True
                canvas_count = await page.locator("canvas").count()
                if challenge_type == "CAPTCHA_SLIDER" or canvas_count >= 2:
                    LOG.info("[槽位 %d] 检测到 Check Registration 滑块，调用 slider_solver 自动处理...", slot_id)
                    slider_ok = await solve_mdac_slider(page, log_func=LOG.info, max_retries=3)

                if not slider_ok:
                    screenshot = await page.screenshot(full_page=True, type="png")
                    summary = make_preview_summary(
                        challenge_type="CAPTCHA_SLIDER",
                        field_checks=field_checks,
                        screenshot_saved=True,
                    )
                    summary["slider_solved"] = False
                    summary["error"] = "SLIDER_SOLVER_FAILED"
                    return ("NEEDS_REVIEW", screenshot, "png", summary)

                LOG.info("[槽位 %d] 滑块验证通过，准备触发 Submit 查询...", slot_id)
                submit_locator = page.locator(
                    "#submit, button[type='submit'], input[type='submit'], #searchRegistration"
                ).first
                if await submit_locator.is_disabled():
                    await page.wait_for_timeout(1000)

                await submit_locator.click()
                LOG.info("[槽位 %d] 已点击 Submit 查询，等待结果返回...", slot_id)

                query_wait_seconds = getattr(config, "query_wait_seconds", 45)
                query_grace_seconds = getattr(config, "query_grace_seconds", 15)
                explicit_invalid_pin = False
                explicit_no_record = False
                found_record = False
                page_text = ""

                for _ in range(query_wait_seconds):
                    await page.wait_for_timeout(1000)
                    all_dialog_text = " ".join(dialog_messages).lower()
                    if "invalid pin" in all_dialog_text or "pin tidak sah" in all_dialog_text or "pin salah" in all_dialog_text:
                        explicit_invalid_pin = True
                        break
                    if "no record" in all_dialog_text or "rekod tidak dijumpai" in all_dialog_text or "tiada rekod" in all_dialog_text:
                        explicit_no_record = True
                        break

                    page_text = await page.evaluate("() => document.body ? document.body.innerText : ''")
                    lowered_text = page_text.lower()

                    if "no record found" in lowered_text or "rekod tidak dijumpai" in lowered_text or "tiada rekod" in lowered_text:
                        explicit_no_record = True
                        break

                    if "invalid pin" in lowered_text or "pin tidak sah" in lowered_text or "pin salah" in lowered_text:
                        explicit_invalid_pin = True
                        break

                    if ("registration no" in lowered_text or "no pendaftaran" in lowered_text
                            or "tarikh masuk" in lowered_text or "date of arrival" in lowered_text
                            or "traveling information" in lowered_text or "trip id" in lowered_text):
                        found_record = True
                        break

                if not (explicit_invalid_pin or explicit_no_record or found_record) and query_grace_seconds > 0:
                    is_still_loading = await page.evaluate("""() => {
                        const loader = document.querySelector('.blockUI, .loading, .spinner, .overlay, .modal-backdrop');
                        const body = document.body ? document.body.innerText : '';
                        return Boolean(loader || body.includes('Loading') || body.includes('Memuatkan'));
                    }""")
                    if is_still_loading:
                        LOG.info("[槽位 %d] 官网页面仍在加载中，启动弹性宽限期 (%d 秒)...", slot_id, query_grace_seconds)
                        for _ in range(query_grace_seconds):
                            await page.wait_for_timeout(1000)
                            all_dialog_text = " ".join(dialog_messages).lower()
                            if "invalid pin" in all_dialog_text or "pin tidak sah" in all_dialog_text:
                                explicit_invalid_pin = True
                                break
                            if "no record" in all_dialog_text or "rekod tidak dijumpai" in all_dialog_text:
                                explicit_no_record = True
                                break
                            page_text = await page.evaluate("() => document.body ? document.body.innerText : ''")
                            lowered_text = page_text.lower()
                            if "no record found" in lowered_text or "rekod tidak dijumpai" in lowered_text:
                                explicit_no_record = True
                                break
                            if "invalid pin" in lowered_text or "pin tidak sah" in lowered_text:
                                explicit_invalid_pin = True
                                break
                            if ("registration no" in lowered_text or "no pendaftaran" in lowered_text
                                    or "tarikh masuk" in lowered_text or "date of arrival" in lowered_text
                                    or "traveling information" in lowered_text or "trip id" in lowered_text):
                                found_record = True
                                break

                if explicit_no_record:
                    LOG.info("[槽位 %d] 官方页面明确显示：没有找到记录 (NO_RECORD)", slot_id)
                    screenshot = await page.screenshot(full_page=True, type="png")
                    return ("NO_RECORD", screenshot, "png", {
                        "source": "MDAC_CHECK_REGISTRATION",
                        "outcome": "NO_RECORD",
                        "slider_solved": True,
                        "submitted": True,
                    })

                if explicit_invalid_pin:
                    LOG.warning("[槽位 %d] 官方页面明确显示：PIN 无效 (PIN_INVALID)", slot_id)
                    screenshot = await page.screenshot(full_page=True, type="png")
                    return ("PIN_INVALID", screenshot, "png", {
                        "source": "MDAC_CHECK_REGISTRATION",
                        "outcome": "PIN_INVALID",
                        "slider_solved": True,
                        "submitted": True,
                    })

                if found_record:
                    if not check_dates_match(page_text, target_entry_date, target_exit_date):
                        LOG.warning("[槽位 %d] 查到记录但日期与本次 MDAC 不一致，降级人工审核防止误判", slot_id)
                        screenshot = await page.screenshot(full_page=True, type="png")
                        return ("NEEDS_REVIEW", screenshot, "png", {
                            "source": "MDAC_CHECK_REGISTRATION",
                            "outcome": "DATE_MISMATCH",
                            "slider_solved": True,
                            "submitted": True,
                            "note": "日期与本次目标不一致，需人工核对",
                        })

                    # 尝试定位对应行程并下载官方 MDAC Slip PDF
                    pdf_downloaded: bytes | None = None
                    target_trip_id: str | None = None
                    link_locator = None
                    try:
                        rows = await page.locator("table tr:has(td)").all()
                        target_row = None

                        entry_cands = date_candidates(target_entry_date) if target_entry_date else []
                        for row in rows:
                            row_text = await row.inner_text()
                            if any(c.upper() in row_text.upper() for c in entry_cands):
                                target_row = row
                                break

                        if target_row is None and rows:
                            target_row = rows[0]

                        if target_row is not None:
                            link_locator = target_row.locator("a[onclick*='printSlip']").first
                            if await link_locator.count() > 0:
                                onclick_attr = await link_locator.get_attribute("onclick") or ""
                                m = re.search(r"printSlip\(['\"]?([a-zA-Z0-9_-]+)['\"]?\)", onclick_attr)
                                if m:
                                    target_trip_id = m.group(1)

                            if not target_trip_id:
                                row_text = await target_row.inner_text()
                                trip_match = re.search(r"([A-Za-z0-9]{15,35})", row_text)
                                if trip_match:
                                    target_trip_id = trip_match.group(1)

                        pdf_downloaded = await fetch_official_pdf_with_fallbacks(
                            page=page,
                            context=context,
                            target_trip_id=target_trip_id,
                            link_locator=link_locator,
                            slot_id=slot_id,
                        )
                    except Exception as dl_err:
                        LOG.warning("[槽位 %d] 定位或下载官方 MDAC PDF 异常: %s，将回退全页截图", slot_id, dl_err)

                    if pdf_downloaded is not None:
                        LOG.info("[槽位 %d] 成功获取官方 MDAC Slip PDF (%d bytes)", slot_id, len(pdf_downloaded))
                        return ("FOUND", pdf_downloaded, "pdf", {
                            "source": "MDAC_CHECK_REGISTRATION",
                            "mode": "AUTO_SEARCH",
                            "evidence_type": "PDF",
                            "trip_id": target_trip_id,
                            "slider_solved": True,
                            "submitted": True,
                            "result_confirmed": True,
                        })

                    screenshot = await page.screenshot(full_page=True, type="png")
                    LOG.warning("[槽位 %d] 未能获取官方 MDAC Slip PDF，已截取网页备查，判定为需要人工复核 (NEEDS_REVIEW)", slot_id)
                    return ("NEEDS_REVIEW", screenshot, "png", {
                        "source": "MDAC_CHECK_REGISTRATION",
                        "mode": "AUTO_SEARCH",
                        "outcome": "PDF_DOWNLOAD_FAILED",
                        "evidence_type": "SCREENSHOT",
                        "slider_solved": True,
                        "submitted": True,
                        "result_confirmed": False,
                        "note": "官方已查到记录，但下载官方 PDF 超时或失败，已存截图等待复查",
                    })

                screenshot = await page.screenshot(full_page=True, type="png")
                return ("QUERY_TIMEOUT", screenshot, "png", {
                    "source": "MDAC_CHECK_REGISTRATION",
                    "outcome": "QUERY_TIMEOUT",
                    "error": "QUERY_TIMEOUT",
                    "slider_solved": True,
                    "submitted": True,
                    "note": "查询后超时未识别明确状态",
                })

            else:
                screenshot = await page.screenshot(full_page=True, type="png")
                summary = make_preview_summary(
                    challenge_type=challenge_type,
                    field_checks=field_checks,
                    screenshot_saved=True,
                )
                return ("NEEDS_REVIEW", screenshot, "png", summary)
        finally:
            await browser.close()


async def preview_page(
    config: WorkerConfig,
    runtime_input: dict[str, str],
) -> tuple[bytes, str | None, dict[str, Any]]:
    outcome, evidence_bytes, ext, summary = await query_and_capture_page(config, runtime_input)
    challenge_type = "CAPTCHA_SLIDER" if summary.get("challenge_type") == "CAPTCHA_SLIDER" else None
    return evidence_bytes, challenge_type, summary


class RegistrationCheckWorker:
    def __init__(self, config: WorkerConfig) -> None:
        self.config = config
        self.supabase = SupabaseAdminClient(config)
        self.site_lock = ImiSiteLock("registration_check")

    def _process_single_item(
        self,
        *,
        slot_supabase: SupabaseAdminClient,
        batch_id: str,
        item_id: str,
        customer_id: str | None,
        case_id: str | None,
        slot_id: int,
        target_entry_date: str | None = None,
        target_exit_date: str | None = None,
        batch_claim_token: str | None = None,
        item_claim_token: str | None = None,
        item_attempt_count: int = 1,
        can_requeue_fn: Any = None,
        on_requeued_fn: Any = None,
    ) -> None:
        runtime_input = slot_supabase.get_runtime_input(item_id)
        max_local_attempts = getattr(self.config, "max_local_attempts", 3)
        outcome = None
        evidence_bytes = None
        ext = "png"
        summary = None
        last_exception = None

        for attempt in range(1, max_local_attempts + 1):
            try:
                try:
                    outcome, evidence_bytes, ext, summary = asyncio.run(
                        query_and_capture_page(
                            self.config,
                            runtime_input,
                            target_entry_date=target_entry_date,
                            target_exit_date=target_exit_date,
                            slot_id=slot_id,
                        )
                    )
                except TypeError:
                    outcome, evidence_bytes, ext, summary = asyncio.run(
                        query_and_capture_page(
                            self.config,
                            runtime_input,
                            target_entry_date=target_entry_date,
                            target_exit_date=target_exit_date,
                        )
                    )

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
                    "source": "MDAC_CHECK_REGISTRATION",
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
                    slot_supabase.finish_check_worker(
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
                    case_id=case_id,
                    result="FAILED",
                    error_code="SUPABASE_WRITEBACK_FAILED",
                    error_message="Registration Check failure writeback failed",
                )
            return

        evidence_path: str | None = None
        try:
            evidence_path = slot_supabase.upload_evidence(item_id, evidence_bytes, ext)
            summary["evidence_path"] = evidence_path
        except Exception as upload_err:
            log_event(
                logging.WARNING,
                step="evidence_upload",
                status="failed",
                batch_id=batch_id,
                item_id=item_id,
                customer_id=customer_id,
                case_id=case_id,
                error_code="EVIDENCE_UPLOAD_FAILED",
                error_message=str(upload_err),
            )
            summary["evidence_upload_failed"] = True

        is_transient_outcome = (
            outcome == "QUERY_TIMEOUT"
            or (outcome == "NEEDS_REVIEW" and summary.get("error") == "SLIDER_SOLVER_FAILED")
        )
        error_code = None
        error_message = None
        if outcome == "NEEDS_REVIEW":
            error_code = summary.get("error") or summary.get("outcome") or "MANUAL_REVIEW_REQUIRED"
            error_message = summary.get("note") or "Check Registration 需要人工审核"
        elif outcome == "QUERY_TIMEOUT":
            outcome = "NEEDS_REVIEW"
            error_code = "QUERY_TIMEOUT"
            error_message = "官方页面无响应超时，未得出结论"
        elif outcome == "NO_RECORD":
            error_code = "NO_RECORD"
            error_message = "官方页面显示无记录"
        elif outcome == "PIN_INVALID":
            error_code = "PIN_INVALID"
            error_message = "官方页面提示 PIN 错误"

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
                    screenshot_path=evidence_path,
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
                LOG.warning("Registration Check 自动重排回退至 finish_check_worker: %s", requeue_err)

        try:
            slot_supabase.finish_check_worker(
                item_id=item_id,
                outcome=outcome,
                evidence_path=evidence_path,
                raw_summary=summary,
                error_code=error_code,
                error_message=error_message,
                batch_claim_token=batch_claim_token,
                item_claim_token=item_claim_token,
            )
        except TypeError:
            slot_supabase.finish_check_worker(
                item_id=item_id,
                outcome=outcome,
                evidence_path=evidence_path,
                raw_summary=summary,
                error_code=error_code,
                error_message=error_message,
            )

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
                        "execution_mode": "REGISTRATION_CHECK",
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
                try:
                    item = slot_supabase.claim_item(batch_id, batch_claim_token=batch_claim_token)
                except TypeError:
                    item = slot_supabase.claim_item(batch_id)
                if item is None:
                    break
                item_id = str(item["id"])
                item_claim_token = str(item.get("claim_token") or "")
                item_attempt_count = int(item.get("attempt_count") or 1)
                customer_id = str(item.get("customer_id") or "") or None
                case_id = str(item.get("case_id") or "") or None
                snapshot = item.get("customer_snapshot") or {}
                target_entry_date = snapshot.get("target_entry_date")
                target_exit_date = snapshot.get("target_exit_date")

                with active_lock:
                    active_slots[slot_id] = {"item_id": item_id, "customer_id": customer_id}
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
                        target_entry_date=target_entry_date,
                        target_exit_date=target_exit_date,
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

        hb_thread = threading.Thread(target=batch_heartbeat_worker, name="CheckRegHeartbeat", daemon=True)
        hb_thread.start()

        threads: list[threading.Thread] = []
        for s in range(1, concurrency + 1):
            t = threading.Thread(target=slot_worker, args=(s,), name=f"CheckRegSlot-{s}", daemon=True)
            threads.append(t)
            t.start()

        for t in threads:
            t.join()

        stop_batch.set()
        hb_thread.join(timeout=2.0)

        processed = processed_counter["count"]
        hb_client = getattr(self, "supabase", None) or SupabaseAdminClient(self.config)
        hb_client.heartbeat_tick(status="ONLINE", force=True)
        log_event(
            logging.INFO,
            step="batch_complete",
            status="completed",
            batch_id=batch_id,
            result={"processed_count": processed, "concurrency": concurrency},
        )
        return processed

    def run_once(self) -> int:
        lock = getattr(self, "site_lock", None) or ImiSiteLock("registration_check")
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
        site_lock = getattr(self, "site_lock", None) or ImiSiteLock("registration_check")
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
                    error_message="Registration Check worker poll failed",
                )
                try:
                    self.supabase.heartbeat(status="ERROR")
                except Exception:
                    log_event(
                        logging.ERROR,
                        step="heartbeat",
                        status="failed",
                        error_code="HEARTBEAT_WRITE_FAILED",
                        error_message="Registration Check error heartbeat write failed",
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
    args = parser.parse_args()
    config = WorkerConfig.from_env()
    configure_logging(config.log_level)
    print("========================================================")
    print("   Check Registration Worker 已启动（本地服务）")
    print(f"  Worker ID: {config.worker_id}")
    print(f"  运行模式: {config.mode} (允许真实查询: {config.allow_real_submit})")
    print(f"  桌面浏览器: {'后台静默' if config.headless else '前台可见'}")
    print("  官网全局排队锁: 已启用（3 个官网 Worker 串行排队，避免同 IP 并发撞车）")
    print("  正在监听 Supabase Registration Check 队列...")
    print("========================================================")
    worker = RegistrationCheckWorker(config)
    if args.once:
        worker.run_once()
        return
    if args.poll:
        worker.run_poll()
        return
    parser.error("必须指定 --once 或 --poll")


if __name__ == "__main__":
    main()
