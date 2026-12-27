#!/usr/bin/env python3
"""Offline PTY regression for the no-argument VPS Audit wizard.

Tests piped-script invocation without sending any network requests,
and verifies arrow-key navigation in step 05 does not duplicate menu lines.
"""
import fcntl
import os
import pty
import re
import select
import signal
import struct
import termios
import time
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "vps-audit.sh"
CSI_RE = re.compile(r"\x1b\[([0-9;]*)([A-Za-z])")


def emulate_screen(raw: bytes) -> list[str]:
    """Minimal line-based ANSI emulator for cursor-up (A), clear-line (2K), clear-below (J), CR/LF."""
    text = raw.decode("utf-8", errors="replace").replace("\r\n", "\n")
    lines = [""]
    row = 0
    col = 0
    i = 0
    n = len(text)
    while i < n:
        ch = text[i]
        if ch == "\x1b" and i + 1 < n and text[i + 1] == "[":
            m = CSI_RE.match(text, i)
            if m:
                params, cmd = m.group(1), m.group(2)
                val = int(params.split(";")[0]) if params and params.split(";")[0].isdigit() else 1
                if cmd == "A":
                    row = max(0, row - val)
                elif cmd == "K":
                    if params == "2":
                        lines[row] = ""
                        col = 0
                    else:
                        lines[row] = lines[row][:col]
                elif cmd == "J":
                    lines[row] = lines[row][:col]
                    del lines[row + 1:]
                i = m.end()
                continue
        if ch == "\r":
            col = 0
        elif ch == "\n":
            row += 1
            col = 0
            while len(lines) <= row:
                lines.append("")
        elif ord(ch) >= 32:
            cur = lines[row]
            if col > len(cur):
                cur += " " * (col - len(cur))
            lines[row] = cur[:col] + ch + cur[col + 1:]
            col += 1
        i += 1
    return lines


def run():
    pid, fd = pty.fork()
    if pid == 0:
        env = os.environ.copy()
        env["LANG"] = "C"
        env.pop("LC_ALL", None)
        env.pop("LC_MESSAGES", None)
        env["TERM"] = "xterm-256color"
        env.pop("NO_COLOR", None)
        fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack("HHHH", 45, 112, 0, 0))
        # Bash receives the script on stdin; the wizard must use /dev/tty.
        os.execvpe(
            "bash",
            ["bash", "-c", 'cat "$1" | bash -s --', "bash", str(SCRIPT)],
            env,
        )

    completed = False
    transcript = bytearray()

    def until(fragment: bytes, seconds: float = 6.0):
        deadline = time.monotonic() + seconds
        output = bytearray()
        while time.monotonic() < deadline:
            if select.select([fd], [], [], 0.1)[0]:
                try:
                    chunk = os.read(fd, 65536)
                    output.extend(chunk)
                    transcript.extend(chunk)
                except OSError:
                    break
                if fragment in output:
                    return bytes(output)
        raise AssertionError(f"Wizard did not display {fragment!r}. Recent: {output[-250:]!r}")

    def drain(seconds: float = 0.25):
        deadline = time.monotonic() + seconds
        while time.monotonic() < deadline:
            if select.select([fd], [], [], 0.05)[0]:
                try:
                    transcript.extend(os.read(fd, 65536))
                except OSError:
                    break

    try:
        until("↑/↓ или цифра".encode())
        os.write(fd, b"\x1b[A\r")
        until("02 / СЕМЕЙСТВО IP".encode())
        os.write(fd, b"b")
        until("01 / УРОВЕНЬ ТЕСТИРОВАНИЯ".encode())
        os.write(fd, b"2\r")
        until("02 / СЕМЕЙСТВО IP".encode())
        os.write(fd, b"1\r")
        until("03 / СЕРВИСЫ".encode())
        os.write(fd, b"4\r")
        until("05 / ГОТОВО К ЗАПУСКУ".encode())
        # Repeated arrow-key presses must redraw in place without duplicating "1. Запустить".
        for seq in (b"\x1b[B", b"\x1b[B", b"\x1b[A", b"\x1b[B", b"\x1b[A"):
            os.write(fd, seq)
            drain(0.15)
        screen = emulate_screen(bytes(transcript))
        start_rows = [ln for ln in screen if "1. Запустить" in ln]
        assert len(start_rows) == 1, f"Expected single '1. Запустить' line, got {len(start_rows)}: {start_rows}"
        os.write(fd, b"2\r")
        until("Отменено.".encode())
        _, status = os.waitpid(pid, 0)
        completed = True
        assert os.waitstatus_to_exitcode(status) == 130
        print("PASS: no-argument curl-pipe wizard uses /dev/tty, redraws arrows cleanly, and respects cancel")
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


def run_start_execution():
    """Verify selecting '1. Запустить' in step 05 starts the audit without FileNotFoundError/Traceback."""
    import tempfile
    with tempfile.TemporaryDirectory() as td:
        for tool, code in (("curl", 7), ("ping", 1), ("dig", 1)):
            p = Path(td) / tool
            p.write_text(f"#!/usr/bin/env bash\nexit {code}\n", encoding="utf-8")
            p.chmod(0o755)
        pid, fd = pty.fork()
        if pid == 0:
            env = os.environ.copy()
            env["PATH"] = f"{td}:{env.get('PATH', '')}"
            env["LANG"] = "C"
            env.pop("LC_ALL", None)
            env.pop("LC_MESSAGES", None)
            env["TERM"] = "xterm-256color"
            env.pop("NO_COLOR", None)
            os.chdir(td)
            fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack("HHHH", 45, 90, 0, 0))
            os.execvpe(
                "bash",
                ["bash", "-c", 'cat "$1" | bash -s --', "bash", str(SCRIPT)],
                env,
            )
        completed = False
        transcript = bytearray()

        def until(fragment: bytes, seconds: float = 12.0):
            deadline = time.monotonic() + seconds
            output = bytearray()
            while time.monotonic() < deadline:
                if select.select([fd], [], [], 0.1)[0]:
                    try:
                        chunk = os.read(fd, 65536)
                        if not chunk:
                            break
                        output.extend(chunk)
                        transcript.extend(chunk)
                    except OSError:
                        break
                    if fragment in output:
                        return bytes(output)
            raise AssertionError(f"Wizard run did not display {fragment!r}. Recent: {output[-400:]!r}")

        try:
            until("01 / УРОВЕНЬ ТЕСТИРОВАНИЯ".encode())
            os.write(fd, b"1\r")
            until("02 / СЕМЕЙСТВО IP".encode())
            os.write(fd, b"2\r")
            until("03 / СЕРВИСЫ".encode())
            os.write(fd, b"4\r")
            until("05 / ГОТОВО К ЗАПУСКУ".encode())
            os.write(fd, b"1\r")
            until("СВОДКА И РЕКОМЕНДАЦИИ".encode(), seconds=20.0)
            # Drain remaining output until child exits
            deadline = time.monotonic() + 5.0
            while time.monotonic() < deadline:
                if select.select([fd], [], [], 0.1)[0]:
                    try:
                        chunk = os.read(fd, 65536)
                        if not chunk:
                            break
                        transcript.extend(chunk)
                    except OSError:
                        break
                else:
                    wpid, status = os.waitpid(pid, os.WNOHANG)
                    if wpid == pid:
                        completed = True
                        break
            if not completed:
                _, status = os.waitpid(pid, 0)
                completed = True
            text = transcript.decode("utf-8", errors="replace")
            assert os.waitstatus_to_exitcode(status) == 0, f"Unexpected exit code: {os.waitstatus_to_exitcode(status)}"
            assert "Traceback" not in text, f"Unexpected Python Traceback in wizard run:\n{text}"
            assert "FileNotFoundError" not in text, f"Unexpected FileNotFoundError in wizard run:\n{text}"
            assert "◈ СИСТЕМА, ЖЕЛЕЗО И ВИРТУАЛИЗАЦИЯ" in text
            assert "◈ VPN, ЯДРО И КРИПТОГРАФИЯ" in text
            assert "◈ СВОДКА И РЕКОМЕНДАЦИИ" in text
            print("PASS: wizard step 05 -> Start runs cleanly without FileNotFoundError and renders all cards")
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
    run_start_execution()
