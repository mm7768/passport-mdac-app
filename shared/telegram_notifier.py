"""Telegram Bot notification & batch PDF/ZIP bundler for scheduled Visit Pass batches."""

from __future__ import annotations

import io
import json
import logging
import os
import re
import zipfile
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from typing import Any

import pypdf
import requests
from PIL import Image, ImageOps

LOG = logging.getLogger("telegram_notifier")
TZ8 = timezone(timedelta(hours=8))

A4_PX_W = 1240
A4_PX_H = 1754
MARGIN_PX = 44
MAX_TELEGRAM_ZIP_BYTES = 48 * 1024 * 1024

_GENERIC_NOTE_MARKERS = (
    "创建 mdac",
    "触发 mdac",
    "auto_data_invalid",
    "资料失效自动重排",
    "已保存 check visit pass",
    "已预约 check visit pass",
    "预约 check visit pass",
    "创建 check visit pass",
    "触发 check visit pass",
)


def _env_bool(name: str, default: bool) -> bool:
    raw = os.getenv(name)
    if raw is None or not raw.strip():
        return default
    return raw.strip().lower() in {"1", "true", "yes", "on"}


def sanitize_filename(name: str) -> str:
    cleaned = re.sub(r'[\\/:*?"<>|]+', "_", (name or "").strip())
    cleaned = re.sub(r"\s+", " ", cleaned).strip()
    return cleaned or "Unnamed"


def format_scheduled_batch_caption(
    batch_name: str,
    total_count: int,
    checked_count: int,
) -> str:
    clean_name = (batch_name or "").strip() or "预约批次"
    return f"{clean_name} {total_count}人 出了{checked_count}本"


def _is_generic_note(note: str | None) -> bool:
    s = (note or "").strip().lower()
    if not s:
        return True
    return any(marker in s for marker in _GENERIC_NOTE_MARKERS)


def _image_bytes_to_a4_pdf(img_bytes: bytes) -> bytes:
    im = Image.open(io.BytesIO(img_bytes))
    im = ImageOps.exif_transpose(im)
    if im.mode not in ("RGB", "L"):
        bg = Image.new("RGB", im.size, (255, 255, 255))
        if im.mode == "RGBA":
            bg.paste(im, mask=im.split()[3])
        else:
            bg.paste(im.convert("RGB"))
        im = bg
    elif im.mode == "L":
        im = im.convert("RGB")

    avail_w = A4_PX_W - 2 * MARGIN_PX
    avail_h = A4_PX_H - 2 * MARGIN_PX
    scale = min(avail_w / max(im.width, 1), avail_h / max(im.height, 1))
    target_w = max(1, int(round(im.width * scale)))
    target_h = max(1, int(round(im.height * scale)))

    resized = im.resize((target_w, target_h), Image.Resampling.LANCZOS)
    canvas = Image.new("RGB", (A4_PX_W, A4_PX_H), (255, 255, 255))
    ox = (A4_PX_W - target_w) // 2
    oy = (A4_PX_H - target_h) // 2
    canvas.paste(resized, (ox, oy))

    buf = io.BytesIO()
    canvas.save(buf, format="PDF", resolution=150.0)
    return buf.getvalue()


def _append_bytes_to_writer(writer: pypdf.PdfWriter, raw_bytes: bytes) -> int:
    if raw_bytes[:5] == b"%PDF-":
        reader = pypdf.PdfReader(io.BytesIO(raw_bytes))
        for page in reader.pages:
            writer.add_page(page)
        return len(reader.pages)
    pdf_page_bytes = _image_bytes_to_a4_pdf(raw_bytes)
    reader = pypdf.PdfReader(io.BytesIO(pdf_page_bytes))
    for page in reader.pages:
        writer.add_page(page)
    return len(reader.pages)


def build_customer_bundle_pdf(
    *,
    visit_pass_bytes: bytes | None,
    passport_bytes: bytes | None,
    registration_pdf_bytes: bytes | None,
    mdac_reg_fallback_bytes: bytes | None = None,
) -> bytes | None:
    writer = pypdf.PdfWriter()
    pages = 0
    for chunk in (
        visit_pass_bytes,
        passport_bytes,
        registration_pdf_bytes or mdac_reg_fallback_bytes,
    ):
        if chunk:
            try:
                pages += _append_bytes_to_writer(writer, chunk)
            except Exception as exc:
                LOG.warning("PDF 单页拼接跳过异常: %s", exc)
    if pages == 0:
        return None
    out_buf = io.BytesIO()
    writer.write(out_buf)
    return out_buf.getvalue()


def build_zip_parts(named_pdfs: list[tuple[str, bytes]], max_bytes: int = MAX_TELEGRAM_ZIP_BYTES) -> list[bytes]:
    if not named_pdfs:
        return []
    parts: list[bytes] = []
    cur_items: list[tuple[str, bytes]] = []
    cur_est = 0

    def _encode(items: list[tuple[str, bytes]]) -> bytes:
        buf = io.BytesIO()
        with zipfile.ZipFile(buf, "w", compression=zipfile.ZIP_DEFLATED) as zf:
            for fname, payload in items:
                zf.writestr(fname, payload)
        return buf.getvalue()

    for fname, payload in named_pdfs:
        if cur_items and cur_est + len(payload) > max_bytes:
            parts.append(_encode(cur_items))
            cur_items = []
            cur_est = 0
        cur_items.append((fname, payload))
        cur_est += len(payload)

    if cur_items:
        parts.append(_encode(cur_items))
    return parts


@dataclass(frozen=True)
class TelegramConfig:
    bot_token: str
    default_chat_id: str
    scheduled_only: bool = True
    tenant_chat_map: dict[str, str] | None = None
    allowed_tenant_ids: frozenset[str] | None = None

    @classmethod
    def from_env(cls) -> "TelegramConfig":
        token = os.getenv("TELEGRAM_BOT_TOKEN", "").strip()
        chat_id = os.getenv("TELEGRAM_CHAT_ID", "").strip()
        scheduled_only = _env_bool("TELEGRAM_SCHEDULED_ONLY", True)
        raw_map = os.getenv("TELEGRAM_TENANT_CHAT_MAP", "").strip()
        tenant_map: dict[str, str] | None = None
        if raw_map:
            try:
                parsed = json.loads(raw_map)
                if isinstance(parsed, dict):
                    tenant_map = {str(k): str(v).strip() for k, v in parsed.items() if str(v).strip()}
            except Exception:
                pass
        raw_allowed = os.getenv("TELEGRAM_ALLOWED_TENANT_IDS", "").strip()
        allowed_ids = (
            frozenset(x.strip() for x in raw_allowed.split(",") if x.strip())
            if raw_allowed
            else None
        )
        return cls(
            bot_token=token,
            default_chat_id=chat_id,
            scheduled_only=scheduled_only,
            tenant_chat_map=tenant_map,
            allowed_tenant_ids=allowed_ids,
        )

    def is_tenant_allowed(self, tenant_id: str | None) -> bool:
        # Fail-closed: require explicit tenant allowlist so missing config never opens access.
        if not self.allowed_tenant_ids:
            return False
        return bool(tenant_id and tenant_id.strip() in self.allowed_tenant_ids)

    def resolve_chat_id(self, tenant_id: str | None = None) -> str:
        if not self.is_tenant_allowed(tenant_id):
            return ""
        if tenant_id and self.tenant_chat_map and tenant_id in self.tenant_chat_map:
            return self.tenant_chat_map[tenant_id]
        return self.default_chat_id


class TelegramBatchNotifier:
    """Fetches completed scheduled Visit Pass batch PDFs and pushes summary + ZIP to Telegram."""

    def __init__(
        self,
        *,
        supabase_url: str,
        service_role_key: str,
        bucket: str = "passport-documents",
        telegram_config: TelegramConfig | None = None,
        session: requests.Session | None = None,
    ) -> None:
        self.supabase_url = supabase_url.rstrip("/")
        self.rest_url = f"{self.supabase_url}/rest/v1"
        self.storage_url = f"{self.supabase_url}/storage/v1/object/{bucket}"
        self.config = telegram_config or TelegramConfig.from_env()
        self.session = session or requests.Session()
        self._sb_headers = {
            "apikey": service_role_key,
            "Authorization": f"Bearer {service_role_key}",
        }

    def _sb_get(self, path: str, params: dict[str, Any]) -> Any:
        r = self.session.get(
            f"{self.rest_url}/{path.lstrip('/')}",
            headers=self._sb_headers,
            params=params,
            timeout=25,
        )
        r.raise_for_status()
        return r.json()

    def _sb_post(self, path: str, payload: dict[str, Any]) -> None:
        r = self.session.post(
            f"{self.rest_url}/{path.lstrip('/')}",
            headers={**self._sb_headers, "Content-Type": "application/json", "Prefer": "return=minimal"},
            json=payload,
            timeout=15,
        )
        r.raise_for_status()

    def _is_batch_already_notified(self, batch_id: str) -> bool:
        try:
            rows = self._sb_get(
                "audit_logs",
                {
                    "select": "id",
                    "action": "eq.TELEGRAM_BATCH_NOTIFIED",
                    "entity_type": "eq.automation_batches",
                    "entity_id": f"eq.{batch_id}",
                    "limit": "1",
                },
            )
            return bool(rows)
        except Exception:
            return False

    def _mark_batch_notified(self, *, tenant_id: str, batch_id: str, total_count: int, checked_count: int) -> None:
        try:
            self._sb_post(
                "audit_logs",
                {
                    "tenant_id": tenant_id,
                    "actor_id": None,
                    "action": "TELEGRAM_BATCH_NOTIFIED",
                    "entity_type": "automation_batches",
                    "entity_id": batch_id,
                    "metadata": {"total_count": total_count, "checked_count": checked_count},
                },
            )
        except Exception as exc:
            LOG.warning("记录 TELEGRAM_BATCH_NOTIFIED 失败 (batch=%s): %s", batch_id, exc)

    def _has_pending_data_invalid_recovery(self, items: list[dict[str, Any]]) -> bool:
        invalid_cids = list(
            dict.fromkeys(
                str(i["customer_id"])
                for i in items
                if i.get("customer_id") and str(i.get("error_code") or "").upper() == "DATA_INVALID"
            )
        )
        if not invalid_cids:
            return False
        try:
            pending = self._sb_get(
                "automation_items",
                {
                    "select": "id,customer_id,status",
                    "customer_id": f"in.({','.join(invalid_cids)})",
                    "status": "in.(QUEUED,CLAIMED,RUNNING)",
                    "limit": "1",
                },
            )
            return bool(pending)
        except Exception as exc:
            LOG.warning("检查 DATA_INVALID 恢复状态失败，继续推送: %s", exc)
            return False

    def _download_storage(self, object_path: str | None) -> bytes | None:
        if not object_path or not str(object_path).strip():
            return None
        clean = str(object_path).strip().lstrip("/")
        r = self.session.get(
            f"{self.storage_url}/{clean}",
            headers=self._sb_headers,
            timeout=45,
        )
        if r.status_code != 200 or not r.content:
            LOG.warning("Storage 下载失败 HTTP %s: %s", r.status_code, clean)
            return None
        return r.content

    def _resolve_batch_name(
        self,
        *,
        batch_row: dict[str, Any],
        items: list[dict[str, Any]],
        scheduled_dt: datetime | None,
    ) -> str:
        # 0. Explicit custom note on the Visit Pass batch itself (excluding boilerplate)
        own_note = (batch_row.get("note") or "").strip()
        if own_note and not _is_generic_note(own_note):
            return own_note

        # 1. Operational batch display_name if triggered from Batch Workbench
        case_ids = [str(i["case_id"]) for i in items if i.get("case_id")]
        if case_ids:
            try:
                obi = self._sb_get(
                    "operational_batch_items",
                    {
                        "select": "batch_id",
                        "case_id": f"in.({','.join(case_ids[:20])})",
                        "limit": "1",
                    },
                )
                if obi and obi[0].get("batch_id"):
                    op_b = self._sb_get(
                        "operational_batches",
                        {"select": "display_name,batch_no", "id": f"eq.{obi[0]['batch_id']}", "limit": "1"},
                    )
                    if op_b:
                        name = (op_b[0].get("display_name") or op_b[0].get("batch_no") or "").strip()
                        if name:
                            return name
            except Exception:
                pass

        # 2. Custom MDAC_REGISTRATION batch note on these customers (excluding boilerplate notes)
        customer_ids = list(dict.fromkeys(str(i["customer_id"]) for i in items if i.get("customer_id")))
        if customer_ids:
            try:
                mdac_items = self._sb_get(
                    "automation_items",
                    {
                        "select": "customer_id,batch_id,automation_batches!inner(id,note,task_type,created_at)",
                        "customer_id": f"in.({','.join(customer_ids[:30])})",
                        "automation_batches.task_type": "eq.MDAC_REGISTRATION",
                        "order": "created_at.desc",
                        "limit": "200",
                    },
                )
                vp_created_at = str(batch_row.get("created_at") or "")
                # Aggregate by MDAC batch_id: prefer highest customer overlap, then newest MDAC batch
                by_bid: dict[str, dict[str, Any]] = {}
                for row in mdac_items or []:
                    mb = row.get("automation_batches")
                    if isinstance(mb, list):
                        mb = mb[0] if mb else None
                    if not isinstance(mb, dict):
                        continue
                    note = (mb.get("note") or "").strip()
                    if not note or _is_generic_note(note):
                        continue
                    bid = str(mb.get("id") or row.get("batch_id") or "")
                    cid = str(row.get("customer_id") or "")
                    if not bid or not cid:
                        continue
                    entry = by_bid.setdefault(
                        bid,
                        {
                            "note": note,
                            "created_at": str(mb.get("created_at") or ""),
                            "cids": set(),
                        },
                    )
                    entry["cids"].add(cid)

                if by_bid:
                    # Prefer MDAC batches created before or at the Visit Pass batch creation time if any exist
                    prior_candidates = [
                        v for v in by_bid.values()
                        if not vp_created_at or not v["created_at"] or v["created_at"] <= vp_created_at
                    ]
                    pool = prior_candidates or list(by_bid.values())
                    best = max(pool, key=lambda v: (len(v["cids"]), v["created_at"]))
                    return str(best["note"])
            except Exception as exc:
                LOG.warning("解析 MDAC 批次名称失败: %s", exc)

        # 3. Date fallback (matches user style e.g. "12/4 预约")
        ref_dt = scheduled_dt or datetime.now(TZ8)
        local_dt = ref_dt.astimezone(TZ8)
        return f"{local_dt.month}/{local_dt.day} 预约"

    @staticmethod
    def _extract_migrated_chat_id(resp: requests.Response) -> str | None:
        if resp.status_code != 400:
            return None
        try:
            body = resp.json()
        except Exception:
            return None
        params = body.get("parameters") if isinstance(body, dict) else None
        migrated = params.get("migrate_to_chat_id") if isinstance(params, dict) else None
        return str(migrated) if migrated is not None else None

    def send_message(self, chat_id: str, text: str) -> dict[str, Any]:
        target_chat_id = str(chat_id)
        for attempt in range(2):
            r = self.session.post(
                f"https://api.telegram.org/bot{self.config.bot_token}/sendMessage",
                json={"chat_id": target_chat_id, "text": text},
                timeout=25,
            )
            if attempt == 0:
                migrated = self._extract_migrated_chat_id(r)
                if migrated and migrated != target_chat_id:
                    LOG.warning("Telegram 群已升级为超级群 %s -> %s，自动切换重试", target_chat_id, migrated)
                    target_chat_id = migrated
                    continue
            r.raise_for_status()
            body = r.json()
            if not body.get("ok"):
                raise RuntimeError(f"Telegram sendMessage error: {body}")
            return body
        raise RuntimeError("Telegram sendMessage retry exhausted")

    def send_document(self, chat_id: str, filename: str, file_bytes: bytes, caption: str) -> dict[str, Any]:
        target_chat_id = str(chat_id)
        for attempt in range(2):
            r = self.session.post(
                f"https://api.telegram.org/bot{self.config.bot_token}/sendDocument",
                data={"chat_id": target_chat_id, "caption": caption},
                files={"document": (filename, file_bytes, "application/zip")},
                timeout=120,
            )
            if attempt == 0:
                migrated = self._extract_migrated_chat_id(r)
                if migrated and migrated != target_chat_id:
                    LOG.warning("Telegram 群已升级为超级群 %s -> %s，自动切换重试", target_chat_id, migrated)
                    target_chat_id = migrated
                    continue
            r.raise_for_status()
            body = r.json()
            if not body.get("ok"):
                raise RuntimeError(f"Telegram sendDocument error: {body}")
            return body
        raise RuntimeError("Telegram sendDocument retry exhausted")

    def notify_if_ready(self, batch_id: str) -> bool:
        if not self.config.bot_token:
            return False

        batches = self._sb_get(
            "automation_batches",
            {
                "select": "id,status,scheduled_for,note,total_count,success_count,tenant_id,created_at",
                "id": f"eq.{batch_id}",
                "limit": "1",
            },
        )
        if not batches:
            return False
        batch_row = batches[0]
        raw_sched = batch_row.get("scheduled_for")
        if self.config.scheduled_only and not raw_sched:
            return False

        # Only push once batch is finished (no QUEUED/CLAIMED/RUNNING items left)
        if str(batch_row.get("status") or "") in {"QUEUED", "CLAIMED", "RUNNING"}:
            return False

        tenant_id = str(batch_row.get("tenant_id") or "")
        if not self.config.is_tenant_allowed(tenant_id):
            LOG.info("账号 %s 未授权使用 Telegram Bot，跳过推送 (batch=%s)", tenant_id, batch_id)
            return False
        chat_id = self.config.resolve_chat_id(tenant_id)
        if not chat_id:
            LOG.warning("未配置 TELEGRAM_CHAT_ID，跳过 Telegram 推送 (batch=%s)", batch_id)
            return False

        if self._is_batch_already_notified(batch_id):
            LOG.info("批次 %s 已推送过 Telegram，跳过重复推送", batch_id)
            return False

        items = self._sb_get(
            "automation_items",
            {
                "select": "id,customer_id,case_id,status,error_code,customer_snapshot",
                "batch_id": f"eq.{batch_id}",
                "order": "created_at.asc",
            },
        )
        if not items:
            return False

        if self._has_pending_data_invalid_recovery(items):
            LOG.info("预约批次 %s 尚有 DATA_INVALID 客户在自动重注册/重查中，暂缓推送 Telegram", batch_id)
            return False

        customer_ids = list(dict.fromkeys(str(i["customer_id"]) for i in items if i.get("customer_id")))
        customers_raw = self._sb_get(
            "customers",
            {
                "select": "id,full_name,passport_number,business_status,passport_image_path",
                "id": f"in.({','.join(customer_ids)})",
            },
        )
        cust_by_id = {str(c["id"]): c for c in customers_raw}

        # Pull latest check/registration evidence for batch customers
        vp_rows = self._sb_get(
            "visit_pass_checks",
            {
                "select": "customer_id,batch_item_id,normalized_status,screenshot_path,created_at",
                "customer_id": f"in.({','.join(customer_ids)})",
                "order": "created_at.desc",
            },
        )
        vp_by_item: dict[str, dict[str, Any]] = {}
        vp_by_cust: dict[str, dict[str, Any]] = {}
        for row in vp_rows:
            bid = str(row.get("batch_item_id") or "")
            cid = str(row.get("customer_id") or "")
            if bid and bid not in vp_by_item:
                vp_by_item[bid] = row
            if cid and row.get("screenshot_path"):
                existing = vp_by_cust.get(cid)
                if existing is None or (
                    str(existing.get("normalized_status") or "") != "FOUND"
                    and str(row.get("normalized_status") or "") == "FOUND"
                ):
                    vp_by_cust[cid] = row

        reg_rows = self._sb_get(
            "registration_checks",
            {
                "select": "customer_id,screenshot_path,created_at",
                "customer_id": f"in.({','.join(customer_ids)})",
                "screenshot_path": "not.is.null",
                "order": "created_at.desc",
            },
        )
        reg_by_cust: dict[str, str] = {}
        for row in reg_rows:
            cid = str(row.get("customer_id") or "")
            if cid and cid not in reg_by_cust and row.get("screenshot_path"):
                reg_by_cust[cid] = str(row["screenshot_path"])

        mdac_rows = self._sb_get(
            "mdac_registrations",
            {
                "select": "customer_id,screenshot_path,created_at",
                "customer_id": f"in.({','.join(customer_ids)})",
                "screenshot_path": "not.is.null",
                "order": "created_at.desc",
            },
        )
        mdac_by_cust: dict[str, str] = {}
        for row in mdac_rows:
            cid = str(row.get("customer_id") or "")
            if cid and cid not in mdac_by_cust and row.get("screenshot_path"):
                mdac_by_cust[cid] = str(row["screenshot_path"])

        sched_dt = None
        if raw_sched:
            try:
                sched_dt = datetime.fromisoformat(str(raw_sched).replace("Z", "+00:00").replace(" ", "T"))
            except ValueError:
                sched_dt = None

        batch_name = self._resolve_batch_name(batch_row=batch_row, items=items, scheduled_dt=sched_dt)
        total_count = len(items)

        checked_items: list[tuple[dict[str, Any], dict[str, Any], dict[str, Any] | None]] = []
        for item in items:
            cid = str(item.get("customer_id") or "")
            iid = str(item.get("id") or "")
            cust = cust_by_id.get(cid) or {}
            vp_item = vp_by_item.get(iid)
            vp_latest = vp_by_cust.get(cid)
            if vp_item and str(vp_item.get("normalized_status") or "") == "DATA_INVALID" and vp_latest:
                vp = vp_latest
            else:
                vp = vp_item or vp_latest
            is_checked = (
                vp is not None
                and str(vp.get("normalized_status") or "").upper() == "FOUND"
            )
            if is_checked:
                checked_items.append((item, cust, vp))

        checked_count = len(checked_items)
        caption = format_scheduled_batch_caption(batch_name, total_count, checked_count)

        if checked_count == 0:
            self.send_message(chat_id, f"{caption}（本次暂无已出 Visit Pass 凭证）")
            self._mark_batch_notified(tenant_id=tenant_id, batch_id=batch_id, total_count=total_count, checked_count=0)
            return True

        date_prefix = (sched_dt.astimezone(TZ8) if sched_dt else datetime.now(TZ8)).strftime("%Y%m%d")
        named_pdfs: list[tuple[str, bytes]] = []
        used_names: set[str] = set()

        for item, cust, vp in checked_items:
            cid = str(item.get("customer_id") or "")
            snap = item.get("customer_snapshot") or {}
            full_name = str(cust.get("full_name") or snap.get("full_name") or "Customer")
            passport_no = str(cust.get("passport_number") or snap.get("passport_number") or cid[:6])

            vp_bytes = self._download_storage(vp.get("screenshot_path") if vp else None)
            pp_bytes = self._download_storage(cust.get("passport_image_path"))
            reg_bytes = self._download_storage(reg_by_cust.get(cid))
            mdac_fb_bytes = None if reg_bytes else self._download_storage(mdac_by_cust.get(cid))

            pdf_bytes = build_customer_bundle_pdf(
                visit_pass_bytes=vp_bytes,
                passport_bytes=pp_bytes,
                registration_pdf_bytes=reg_bytes,
                mdac_reg_fallback_bytes=mdac_fb_bytes,
            )
            if not pdf_bytes:
                continue

            safe_name = sanitize_filename(full_name)
            safe_pp = sanitize_filename(passport_no)
            pdf_name = f"{date_prefix}_{safe_name}.pdf"
            if pdf_name in used_names:
                pdf_name = f"{date_prefix}_{safe_name}_{safe_pp}.pdf"
            used_names.add(pdf_name)
            named_pdfs.append((pdf_name, pdf_bytes))

        if not named_pdfs:
            self.send_message(chat_id, f"{caption}（凭证文件暂不可下载，请至 App 查看）")
            self._mark_batch_notified(
                tenant_id=tenant_id, batch_id=batch_id, total_count=total_count, checked_count=checked_count
            )
            return True

        zip_parts = build_zip_parts(named_pdfs)
        safe_batch = sanitize_filename(batch_name)
        for idx, zbytes in enumerate(zip_parts, 1):
            if len(zip_parts) == 1:
                zname = f"{date_prefix}_{safe_batch}_{total_count}人_出{checked_count}本.zip"
                part_caption = caption
            else:
                zname = f"{date_prefix}_{safe_batch}_part{idx}of{len(zip_parts)}.zip"
                part_caption = f"{caption}（压缩包 {idx}/{len(zip_parts)}）"
            self.send_document(chat_id, zname, zbytes, part_caption)

        self._mark_batch_notified(
            tenant_id=tenant_id, batch_id=batch_id, total_count=total_count, checked_count=checked_count
        )
        return True

    def notify_source_batches_if_ready(self, auto_batch_id: str) -> int:
        """After an [AUTO_DATA_INVALID] Visit Pass batch completes, notify any deferred source scheduled batches."""
        items = self._sb_get(
            "automation_items",
            {"select": "customer_snapshot", "batch_id": f"eq.{auto_batch_id}"},
        )
        source_ids: list[str] = []
        for row in items or []:
            snap = row.get("customer_snapshot") or {}
            src = str(snap.get("__source_vp_batch_id") or "").strip()
            if src and src not in source_ids:
                source_ids.append(src)
        pushed_count = 0
        for src_id in source_ids:
            if self.notify_if_ready(src_id):
                pushed_count += 1
        return pushed_count
