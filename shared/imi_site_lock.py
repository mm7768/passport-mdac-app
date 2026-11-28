"""Cross-process global mutual-exclusion lock for Malaysia IMI portal workers.

Ensures that only one of the three browser workers hitting
`imigresen-online.imi.gov.my` (MDAC registration, Registration check,
Visit Pass check) executes a batch at a time on the shared host IP.

Uses OS-level non-blocking file locking (`msvcrt.locking` on Windows,
`fcntl.flock` on POSIX) so that if a worker process crashes or is forcefully
terminated, the operating system immediately releases the lock with zero risk
of stale-lock deadlocks.
"""

from __future__ import annotations

import contextlib
import json
import os
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Iterator

if os.name == "nt":
    import msvcrt
else:
    import fcntl


DEFAULT_REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_LOCK_PATH = DEFAULT_REPO_ROOT / "logs" / "imi_portal.lock"


def _env_bool(name: str, default: bool) -> bool:
    raw = os.getenv(name)
    if raw is None or not raw.strip():
        return default
    return raw.strip().lower() in {"1", "true", "yes", "on"}


def _env_float(name: str, default: float, minimum: float = 0.0) -> float:
    raw = os.getenv(name)
    if raw is None or not raw.strip():
        return default
    try:
        val = float(raw.strip())
    except ValueError:
        return default
    return max(val, minimum)


class ImiSiteLock:
    """Non-blocking OS-backed exclusive lock shared across IMI website workers."""

    def __init__(
        self,
        worker_name: str,
        lock_path: str | Path | None = None,
        enabled: bool | None = None,
        wait_poll_seconds: float | None = None,
        cooldown_seconds: float | None = None,
    ) -> None:
        self.worker_name = worker_name
        env_path = os.getenv("IMI_SITE_LOCK_PATH", "").strip()
        if lock_path is not None:
            self.lock_path = Path(lock_path)
        elif env_path:
            self.lock_path = Path(env_path)
        else:
            self.lock_path = DEFAULT_LOCK_PATH
        self.owner_path = Path(f"{self.lock_path}.owner")
        self.enabled = _env_bool("IMI_SITE_LOCK_ENABLED", True) if enabled is None else enabled
        self.wait_poll_seconds = (
            _env_float("IMI_SITE_LOCK_WAIT_SECONDS", 2.0, minimum=0.2)
            if wait_poll_seconds is None
            else max(wait_poll_seconds, 0.05)
        )
        self.cooldown_seconds = (
            _env_float("IMI_SITE_LOCK_COOLDOWN_SECONDS", 2.5, minimum=0.0)
            if cooldown_seconds is None
            else max(cooldown_seconds, 0.0)
        )
        self._fd: int | None = None
        self.last_busy: bool = False
        self.last_owner: dict[str, Any] | None = None

    def try_acquire(self) -> bool:
        self.last_busy = False
        self.last_owner = None
        if not self.enabled:
            return True
        if self._fd is not None:
            return True

        self.lock_path.parent.mkdir(parents=True, exist_ok=True)
        fd = os.open(str(self.lock_path), os.O_CREAT | os.O_RDWR)
        try:
            if os.name == "nt":
                os.lseek(fd, 0, os.SEEK_SET)
                msvcrt.locking(fd, msvcrt.LK_NBLCK, 1)
            else:
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            os.close(fd)
            self.last_busy = True
            self.last_owner = self.read_owner()
            return False

        self._fd = fd
        self._write_owner()
        return True

    def release(self) -> None:
        if not self.enabled:
            return
        fd = self._fd
        if fd is None:
            return
        self._fd = None
        self._clear_owner_if_mine()
        try:
            if os.name == "nt":
                os.lseek(fd, 0, os.SEEK_SET)
                msvcrt.locking(fd, msvcrt.LK_UNLCK, 1)
            else:
                fcntl.flock(fd, fcntl.LOCK_UN)
        except OSError:
            pass
        finally:
            try:
                os.close(fd)
            except OSError:
                pass

    @contextlib.contextmanager
    def hold_nonblocking(self) -> Iterator[bool]:
        acquired = self.try_acquire()
        try:
            yield acquired
        finally:
            if acquired:
                self.release()

    def read_owner(self) -> dict[str, Any] | None:
        try:
            raw = self.owner_path.read_text(encoding="utf-8").strip()
            if not raw:
                return None
            parsed = json.loads(raw)
            return parsed if isinstance(parsed, dict) else None
        except Exception:
            return None

    def format_owner(self) -> str:
        owner = self.last_owner or self.read_owner()
        if not owner:
            return "其他官网 Worker"
        name = str(owner.get("worker") or "其他官网 Worker")
        pid = owner.get("pid")
        return f"{name} (PID {pid})" if pid else name

    def _write_owner(self) -> None:
        payload = {
            "worker": self.worker_name,
            "pid": os.getpid(),
            "acquired_at": datetime.now(timezone.utc).isoformat(),
        }
        try:
            self.owner_path.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
        except Exception:
            pass

    def _clear_owner_if_mine(self) -> None:
        try:
            owner = self.read_owner()
            if owner and owner.get("pid") == os.getpid():
                self.owner_path.unlink(missing_ok=True)
        except Exception:
            pass
