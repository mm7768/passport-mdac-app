"""Cross-process mutual-exclusion and crash-recovery tests for ImiSiteLock."""

from __future__ import annotations

import os
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from shared.imi_site_lock import ImiSiteLock


class ImiSiteLockTests(unittest.TestCase):
    def test_cross_process_mutual_exclusion_and_release(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            lock_path = Path(tmp) / "imi_portal.lock"
            ready_file = Path(tmp) / "ready.flag"
            stop_file = Path(tmp) / "stop.flag"

            holder_code = "\n".join(
                [
                    "import os, sys, time",
                    f"sys.path.insert(0, r'{REPO_ROOT}')",
                    "from pathlib import Path",
                    "from shared.imi_site_lock import ImiSiteLock",
                    f"lock = ImiSiteLock('mdac_fill_preview', lock_path=r'{lock_path}')",
                    "assert lock.try_acquire(), 'holder failed to acquire'",
                    f"Path(r'{ready_file}').write_text(str(os.getpid()), encoding='utf-8')",
                    f"while not Path(r'{stop_file}').exists():",
                    "    time.sleep(0.05)",
                    "lock.release()",
                ]
            )
            proc = subprocess.Popen([sys.executable, "-c", holder_code])
            try:
                deadline = time.time() + 10
                while not ready_file.exists() and time.time() < deadline:
                    time.sleep(0.05)
                self.assertTrue(ready_file.exists(), "Holder process never acquired lock")
                actual_pid = int(ready_file.read_text(encoding="utf-8").strip())

                contender = ImiSiteLock("visit_pass_check", lock_path=lock_path)
                self.assertFalse(contender.try_acquire())
                self.assertTrue(contender.last_busy)
                self.assertIn("mdac_fill_preview", contender.format_owner())
                self.assertIn(str(actual_pid), contender.format_owner())

                stop_file.write_text("go", encoding="utf-8")
                proc.wait(timeout=10)

                self.assertTrue(contender.try_acquire())
                self.assertFalse(contender.last_busy)
                contender.release()
            finally:
                if proc.poll() is None:
                    proc.kill()
                    proc.wait(timeout=5)

    def test_os_releases_lock_immediately_after_force_kill(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            lock_path = Path(tmp) / "imi_portal.lock"
            ready_file = Path(tmp) / "ready.flag"

            holder_code = "\n".join(
                [
                    "import os, sys, time",
                    f"sys.path.insert(0, r'{REPO_ROOT}')",
                    "from pathlib import Path",
                    "from shared.imi_site_lock import ImiSiteLock",
                    f"lock = ImiSiteLock('registration_check', lock_path=r'{lock_path}')",
                    "assert lock.try_acquire()",
                    f"Path(r'{ready_file}').write_text(str(os.getpid()), encoding='utf-8')",
                    "time.sleep(60)",
                ]
            )
            proc = subprocess.Popen([sys.executable, "-c", holder_code])
            actual_pid: int | None = None
            try:
                deadline = time.time() + 10
                while not ready_file.exists() and time.time() < deadline:
                    time.sleep(0.05)
                self.assertTrue(ready_file.exists())
                actual_pid = int(ready_file.read_text(encoding="utf-8").strip())

                contender = ImiSiteLock("visit_pass_check", lock_path=lock_path)
                self.assertFalse(contender.try_acquire())

                # Simulate abrupt crash / TerminateProcess of the real holder PID
                import signal
                os.kill(actual_pid, signal.SIGTERM)
                proc.wait(timeout=10)

                # OS must have released the lock automatically
                acquired = False
                for _ in range(20):
                    if contender.try_acquire():
                        acquired = True
                        break
                    time.sleep(0.05)
                self.assertTrue(acquired, "Lock was not released after holder force-kill")
                contender.release()
            finally:
                if actual_pid is not None:
                    try:
                        import signal
                        os.kill(actual_pid, signal.SIGTERM)
                    except OSError:
                        pass
                if proc.poll() is None:
                    proc.kill()
                    proc.wait(timeout=5)

    def test_disabled_lock_always_acquires(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            lock_path = Path(tmp) / "imi_portal.lock"
            a = ImiSiteLock("a", lock_path=lock_path, enabled=False)
            b = ImiSiteLock("b", lock_path=lock_path, enabled=False)
            self.assertTrue(a.try_acquire())
            self.assertTrue(b.try_acquire())
            a.release()
            b.release()


if __name__ == "__main__":
    unittest.main()
