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


if __name__ == "__main__":
    unittest.main()
