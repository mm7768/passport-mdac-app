from __future__ import annotations

import io
import sys
import unittest
import zipfile
from pathlib import Path

from PIL import Image

REPO_ROOT = Path(__file__).resolve().parent.parent
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from shared.telegram_notifier import (
    TelegramConfig,
    build_customer_bundle_pdf,
    build_zip_parts,
    format_scheduled_batch_caption,
)


class TelegramNotifierTests(unittest.TestCase):
    def test_caption_format_matches_user_spec(self) -> None:
        self.assertEqual(
            format_scheduled_batch_caption("XX 12/4", 20, 18),
            "XX 12/4 20人 出了18本",
        )

    def test_build_customer_bundle_pdf_and_zip(self) -> None:
        im = Image.new("RGB", (200, 140), (15, 118, 110))
        buf = io.BytesIO()
        im.save(buf, format="JPEG", progressive=True)
        jpg = buf.getvalue()

        pdf = build_customer_bundle_pdf(
            visit_pass_bytes=jpg,
            passport_bytes=jpg,
            registration_pdf_bytes=None,
        )
        self.assertIsNotNone(pdf)
        assert pdf is not None
        self.assertTrue(pdf.startswith(b"%PDF-"))

        parts = build_zip_parts([("20261204_TEST.pdf", pdf)])
        self.assertEqual(len(parts), 1)
        with zipfile.ZipFile(io.BytesIO(parts[0])) as zf:
            self.assertEqual(zf.namelist(), ["20261204_TEST.pdf"])

    def test_tenant_chat_override(self) -> None:
        cfg = TelegramConfig(
            bot_token="tok",
            default_chat_id="-100111",
            tenant_chat_map={"tenant-a": "-100222"},
            allowed_tenant_ids=frozenset({"tenant-a", "tenant-b"}),
        )
        self.assertEqual(cfg.resolve_chat_id("tenant-a"), "-100222")
        self.assertEqual(cfg.resolve_chat_id("tenant-b"), "-100111")

    def test_allowed_tenant_ids_fail_closed_when_empty(self) -> None:
        cfg = TelegramConfig(
            bot_token="tok",
            default_chat_id="-5474341350",
            allowed_tenant_ids=None,
        )
        self.assertFalse(cfg.is_tenant_allowed("d7be05da-5f1a-4549-a53d-17197229919e"))
        self.assertEqual(cfg.resolve_chat_id("d7be05da-5f1a-4549-a53d-17197229919e"), "")

    def test_allowed_tenant_ids_blocks_other_accounts(self) -> None:
        cfg = TelegramConfig(
            bot_token="tok",
            default_chat_id="-5474341350",
            allowed_tenant_ids=frozenset({"d7be05da-5f1a-4549-a53d-17197229919e"}),
        )
        self.assertTrue(cfg.is_tenant_allowed("d7be05da-5f1a-4549-a53d-17197229919e"))
        self.assertEqual(
            cfg.resolve_chat_id("d7be05da-5f1a-4549-a53d-17197229919e"),
            "-5474341350",
        )
        self.assertFalse(cfg.is_tenant_allowed("1ce7aa73-3e87-49e0-b284-0d1faf8ad6c3"))
        self.assertEqual(cfg.resolve_chat_id("1ce7aa73-3e87-49e0-b284-0d1faf8ad6c3"), "")

    def test_defers_while_data_invalid_recovery_pending_and_bundles_after(self) -> None:
        from shared.telegram_notifier import TelegramBatchNotifier

        cfg = TelegramConfig(
            bot_token="tok",
            default_chat_id="-5474341350",
            scheduled_only=True,
            allowed_tenant_ids=frozenset({"t-1"}),
        )
        notifier = TelegramBatchNotifier(
            supabase_url="https://example.supabase.co",
            service_role_key="svc",
            telegram_config=cfg,
        )

        # Build a tiny valid PDF for storage downloads
        img = Image.new("RGB", (60, 60), (20, 120, 220))
        img_buf = io.BytesIO()
        img.save(img_buf, format="PNG")
        png_bytes = img_buf.getvalue()

        pending_recovery = True
        notified_ids: set[str] = set()
        sent_docs: list[tuple[str, str, list[str]]] = []

        def fake_sb_get(path: str, params: dict) -> list[dict]:
            if path == "automation_batches":
                return [{
                    "id": "b-orig",
                    "status": "FAILED",
                    "scheduled_for": "2026-12-04T08:00:00+00:00",
                    "note": "12/4 预约",
                    "total_count": 2,
                    "success_count": 1,
                    "tenant_id": "t-1",
                    "created_at": "2026-12-04T07:00:00+00:00",
                }]
            if path == "audit_logs":
                eid = str(params.get("entity_id", "")).replace("eq.", "")
                return [{"id": "log-1"}] if eid in notified_ids else []
            if path == "automation_items":
                if params.get("batch_id") == "eq.b-auto":
                    return [{"customer_snapshot": {"__source_vp_batch_id": "b-orig"}}]
                if params.get("batch_id") == "eq.b-orig":
                    return [
                        {"id": "i-1", "customer_id": "c-1", "case_id": None, "status": "SUCCEEDED", "error_code": None, "customer_snapshot": {"full_name": "Alice", "passport_number": "P1"}},
                        {"id": "i-2", "customer_id": "c-2", "case_id": None, "status": "FAILED", "error_code": "DATA_INVALID", "customer_snapshot": {"full_name": "Bob", "passport_number": "P2"}},
                    ]
                if params.get("status") == "in.(QUEUED,CLAIMED,RUNNING)":
                    return [{"id": "i-rec", "customer_id": "c-2", "status": "QUEUED"}] if pending_recovery else []
                return []
            if path == "customers":
                return [
                    {"id": "c-1", "full_name": "Alice", "passport_number": "P1", "business_status": "VISIT_PASS_CHECKED", "passport_image_path": "pp1.png"},
                    {"id": "c-2", "full_name": "Bob", "passport_number": "P2", "business_status": "ACTION_REQUIRED" if pending_recovery else "VISIT_PASS_CHECKED", "passport_image_path": "pp2.png"},
                ]
            if path == "visit_pass_checks":
                rows = [
                    {"customer_id": "c-1", "batch_item_id": "i-1", "normalized_status": "FOUND", "screenshot_path": "vp1.png", "created_at": "2026-12-04T08:01:00+00:00"},
                    {"customer_id": "c-2", "batch_item_id": "i-2", "normalized_status": "DATA_INVALID", "screenshot_path": "vp2_err.png", "created_at": "2026-12-04T08:02:00+00:00"},
                ]
                if not pending_recovery:
                    rows.insert(0, {"customer_id": "c-2", "batch_item_id": "i-rec-vp", "normalized_status": "FOUND", "screenshot_path": "vp2_ok.png", "created_at": "2026-12-04T08:05:00+00:00"})
                return rows
            return []

        def fake_mark(*, tenant_id: str, batch_id: str, total_count: int, checked_count: int) -> None:
            notified_ids.add(batch_id)

        def fake_send_doc(chat_id: str, filename: str, file_bytes: bytes, caption: str) -> dict:
            with zipfile.ZipFile(io.BytesIO(file_bytes)) as zf:
                sent_docs.append((filename, caption, zf.namelist()))
            return {"ok": True}

        notifier._sb_get = fake_sb_get  # type: ignore[method-assign]
        notifier._mark_batch_notified = fake_mark  # type: ignore[method-assign]
        notifier._download_storage = lambda path: png_bytes if path else None  # type: ignore[method-assign]
        notifier.send_document = fake_send_doc  # type: ignore[method-assign]

        # Step 1: Original batch finishes while c-2 is still recovering -> deferred
        self.assertFalse(notifier.notify_if_ready("b-orig"))
        self.assertEqual(len(sent_docs), 0)

        # Step 2: Recovery finishes -> notify_source_batches_if_ready sends complete 2/2 ZIP
        pending_recovery = False
        self.assertEqual(notifier.notify_source_batches_if_ready("b-auto"), 1)
        self.assertEqual(len(sent_docs), 1)
        self.assertIn("2人 出了2本", sent_docs[0][1])
        self.assertEqual(len(sent_docs[0][2]), 2)

        # Step 3: Duplicate call is idempotent
        self.assertEqual(notifier.notify_source_batches_if_ready("b-auto"), 0)
        self.assertEqual(len(sent_docs), 1)

    def test_no_record_is_not_counted_as_checked(self) -> None:
        from shared.telegram_notifier import TelegramBatchNotifier

        cfg = TelegramConfig(
            bot_token="tok",
            default_chat_id="-5474341350",
            scheduled_only=True,
            allowed_tenant_ids=frozenset({"t-1"}),
        )
        notifier = TelegramBatchNotifier(
            supabase_url="https://example.supabase.co",
            service_role_key="svc",
            telegram_config=cfg,
        )
        sent_msgs: list[str] = []
        sent_docs: list[str] = []

        def fake_sb_get(path: str, params: dict) -> list[dict]:
            if path == "automation_batches":
                return [{
                    "id": "b-nr",
                    "status": "FAILED",
                    "scheduled_for": "2026-12-04T15:00:00+00:00",
                    "note": "12/4 预约",
                    "total_count": 1,
                    "success_count": 0,
                    "tenant_id": "t-1",
                    "created_at": "2026-12-04T14:00:00+00:00",
                }]
            if path == "audit_logs":
                return []
            if path == "automation_items":
                return [{
                    "id": "i-nr",
                    "customer_id": "c-nr",
                    "case_id": None,
                    "status": "FAILED",
                    "error_code": "NO_MATCHING_RECORD",
                    "customer_snapshot": {"full_name": "Charlie", "passport_number": "P3"},
                }]
            if path == "customers":
                # Even if customer business_status was stale VISIT_PASS_CHECKED, NO_RECORD must NOT be counted
                return [{"id": "c-nr", "full_name": "Charlie", "passport_number": "P3", "business_status": "VISIT_PASS_CHECKED", "passport_image_path": "pp3.png"}]
            if path == "visit_pass_checks":
                return [{"customer_id": "c-nr", "batch_item_id": "i-nr", "normalized_status": "NO_RECORD", "screenshot_path": "vp3.png", "created_at": "2026-12-04T15:01:00+00:00"}]
            return []

        notifier._sb_get = fake_sb_get  # type: ignore[method-assign]
        notifier._mark_batch_notified = lambda **kwargs: None  # type: ignore[method-assign]
        notifier.send_message = lambda chat_id, text: (sent_msgs.append(text) or {"ok": True})  # type: ignore[method-assign]
        notifier.send_document = lambda chat_id, fn, fb, cap: (sent_docs.append(cap) or {"ok": True})  # type: ignore[method-assign]

        self.assertTrue(notifier.notify_if_ready("b-nr"))
        self.assertEqual(len(sent_docs), 0)
        self.assertEqual(len(sent_msgs), 1)
        self.assertIn("1人 出了0本", sent_msgs[0])

    def test_resolve_batch_name_picks_majority_mdac_batch_name(self) -> None:
        from shared.telegram_notifier import TelegramBatchNotifier

        notifier = TelegramBatchNotifier(
            supabase_url="https://example.supabase.co",
            service_role_key="svc",
            telegram_config=TelegramConfig(bot_token="tok", default_chat_id="-1"),
        )

        def fake_sb_get(path: str, params: dict) -> list[dict]:
            if path == "automation_items" and params.get("automation_batches.task_type") == "eq.MDAC_REGISTRATION":
                return [
                    {"customer_id": "c-1", "batch_id": "mb-auto", "automation_batches": {"id": "mb-auto", "note": "[AUTO_DATA_INVALID] Visit Pass 资料失效自动重排 MDAC 注册", "task_type": "MDAC_REGISTRATION", "created_at": "2026-12-04T16:00:00+00:00"}},
                    {"customer_id": "c-1", "batch_id": "mb-wu", "automation_batches": {"id": "mb-wu", "note": "wu 12/5", "task_type": "MDAC_REGISTRATION", "created_at": "2026-12-04T05:00:00+00:00"}},
                    {"customer_id": "c-2", "batch_id": "mb-wu", "automation_batches": {"id": "mb-wu", "note": "wu 12/5", "task_type": "MDAC_REGISTRATION", "created_at": "2026-12-04T05:00:00+00:00"}},
                    {"customer_id": "c-2", "batch_id": "mb-old", "automation_batches": {"id": "mb-old", "note": "old-batch", "task_type": "MDAC_REGISTRATION", "created_at": "2026-12-01T05:00:00+00:00"}},
                ]
            return []

        notifier._sb_get = fake_sb_get  # type: ignore[method-assign]
        name = notifier._resolve_batch_name(
            batch_row={
                "note": "wongaddmath 预约 Check Visit Pass（2026-12-05 07:00 自动执行）",
                "created_at": "2026-12-04T14:00:00+00:00",
            },
            items=[{"customer_id": "c-1"}, {"customer_id": "c-2"}],
            scheduled_dt=None,
        )
        self.assertEqual(name, "wu 12/5")

    def test_send_message_retries_on_supergroup_migration(self) -> None:
        from shared.telegram_notifier import TelegramBatchNotifier

        class FakeResp:
            def __init__(self, status_code: int, payload: dict) -> None:
                self.status_code = status_code
                self._payload = payload

            def json(self) -> dict:
                return self._payload

            def raise_for_status(self) -> None:
                if self.status_code >= 400:
                    raise RuntimeError(f"HTTP {self.status_code}")

        seen_chats: list[str] = []

        class FakeSession:
            def post(self, url: str, json: dict | None = None, **kwargs) -> FakeResp:
                cid = str((json or {}).get("chat_id") or "")
                seen_chats.append(cid)
                if cid == "-5474341350":
                    return FakeResp(400, {"ok": False, "parameters": {"migrate_to_chat_id": -1006018540114}})
                return FakeResp(200, {"ok": True, "result": {"message_id": 1}})

        notifier = TelegramBatchNotifier(
            supabase_url="https://example.supabase.co",
            service_role_key="svc",
            telegram_config=TelegramConfig(bot_token="tok", default_chat_id="-5474341350"),
            session=FakeSession(),  # type: ignore[arg-type]
        )
        res = notifier.send_message("-5474341350", "hello")
        self.assertTrue(res["ok"])
        self.assertEqual(seen_chats, ["-5474341350", "-1006018540114"])


if __name__ == "__main__":
    unittest.main()
