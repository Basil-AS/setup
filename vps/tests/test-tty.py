#!/usr/bin/env python3
"""Offline PTY regression for the no-argument VPS Audit wizard.

Tests the piped-script invocation without sending any network requests.
"""
import os
import pty
import select
import signal
import time
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "vps-audit.sh"


def run():
    pid, fd = pty.fork()
    if pid == 0:
        env = os.environ.copy()
        env["LANG"] = "ru_RU.UTF-8"
        env.pop("LC_ALL", None)
        env.pop("LC_MESSAGES", None)
        env["TERM"] = "xterm-256color"
        env.pop("NO_COLOR", None)
        # Bash receives the script on stdin; the wizard must use /dev/tty.
        os.execvpe(
            "bash",
            ["bash", "-c", 'cat "$1" | bash -s --', "bash", str(SCRIPT)],
            env,
        )

    completed = False

    def until(fragment: bytes, seconds: float = 6.0):
        deadline = time.monotonic() + seconds
        output = bytearray()
        while time.monotonic() < deadline:
            if select.select([fd], [], [], 0.1)[0]:
                try:
                    output.extend(os.read(fd, 65536))
                except OSError:
                    break
                if fragment in output:
                    return bytes(output)
        raise AssertionError(f"Wizard did not display {fragment!r}. Recent: {output[-250:]!r}")

    try:
        until("01 / ПОЛНОТА ТЕСТА".encode())
        os.write(fd, b"2\n")
        until(b"02 / IP FAMILY")
        os.write(fd, b"1\n")
        until("03 / СЕРВИСЫ".encode())
        os.write(fd, b"4\n")
        until(b"05 /")
        os.write(fd, b"2\n")
        until(b"Cancelled.")
        _, status = os.waitpid(pid, 0)
        completed = True
        assert os.waitstatus_to_exitcode(status) == 130
        print("PASS: no-argument curl-pipe wizard uses /dev/tty and respects cancel")
    finally:
        if not completed:
            try:
                os.killpg(pid, signal.SIGKILL)
            except OSError:
                try:
                    os.kill(pid, signal.SIGKILL)
                except OSError:
                    pass
            try:
                os.waitpid(pid, 0)
            except ChildProcessError:
                pass
        os.close(fd)


if __name__ == "__main__":
    run()
