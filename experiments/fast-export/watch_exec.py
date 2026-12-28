#!/usr/bin/env python3
"""Record why the kernel refuses to start a program. Runs as root in the VM, outside the sandbox.

Some runs stop being able to start Lean, and the log leaves out the system's reason. This reads
the kernel's record of failed execve calls and saves the machine's state at the first few. It
changes nothing in the verifier.

  watch_exec.py DIR [TRACE]   TRACE replaces the kernel's trace pipe, for tests
"""
from __future__ import annotations

import errno
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time

INSTANCE = Path("/sys/kernel/tracing/instances/execfail")
EVENT = re.compile(r"^\s*(.+)-(\d+)\s+\[\d+\].*sys_execve(?:at)?\s*->\s*(0x[0-9a-f]+|-?\d+)")
OURS = ("python", "nsenter", "timeout", "sh", "bash", "execfail-probe")
MAX_SNAPSHOTS, MAX_LOG = 4, 5_000_000
MAX_NOT_FOUND, NOT_FOUND_GAP = 4, 3600


def parse(line: str) -> tuple[str, int, int] | None:
    """Return the caller's name, its process id and the error number."""
    match = EVENT.match(line)
    if not match:
        return None
    value = int(match[3], 0)
    if value >= 1 << 63:
        value -= 1 << 64
    return (match[1].strip(), int(match[2]), -value) if value < 0 else None


def wanted(name: str, code: int) -> bool:
    # Searching PATH for a program normally fails with ENOENT a few times.
    return not name.startswith(OURS) and (code != errno.ENOENT or name.startswith("lake"))


def run(command: str) -> str:
    try:
        done = subprocess.run(["bash", "-c", command], stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              text=True, errors="replace", timeout=20)
        return f"$ {command}\n{done.stdout[-20000:]}[exit {done.returncode}]\n"
    except (OSError, subprocess.TimeoutExpired) as error:
        return f"$ {command}\n[{error}]\n"


def snapshot(path: Path, title: str) -> None:
    lean = "$(ls /srv/evm/.elan/toolchains/*/bin/lean | head -1)"
    commands = ["date -u", "free -m", "cat /proc/meminfo", "df -h", "df -i", "cat /proc/sys/fs/file-nr",
                "cat /proc/pressure/memory /proc/pressure/io", "ps -e --no-headers | wc -l",
                "ps -eo pid,ppid,stat,rss,nlwp,comm --sort=-rss | head -40", "dmesg -T | tail -60",
                f"stat {lean}", f"timeout 10 {lean} --version"]
    # The newest lake process is the one inside the verifier's sandbox.
    commands += [f"p=$(pgrep -n -x lake) && {rest}" for rest in (
        "cat /proc/$p/status /proc/$p/limits", "ls /proc/$p/fd | wc -l", "wc -l /proc/$p/maps",
        "c=/sys/fs/cgroup$(cut -d: -f3 /proc/$p/cgroup) && cd $c && "
        "tail -n +1 memory.current memory.max memory.events pids.current pids.max && head -12 memory.stat",
        f"nsenter -t $p -m stat {lean}", f"nsenter -t $p -m timeout 10 {lean} --version")]
    with path.open("w") as output:
        output.write(title + "\n")
        output.flush()
        for command in commands:
            output.write(run(command) + "\n")
            output.flush()


def start_trace():
    INSTANCE.mkdir(exist_ok=True)
    for event in ("sys_exit_execve", "sys_exit_execveat"):
        folder = INSTANCE / "events/syscalls" / event
        (folder / "filter").write_text("ret < 0")
        (folder / "enable").write_text("1")
    return (INSTANCE / "trace_pipe").open(errors="replace")


def self_test(trace) -> None:
    """Fail one start on purpose and require the kernel to report it."""
    with tempfile.NamedTemporaryFile() as target:  # Not executable, so EACCES.
        os.chmod(target.name, 0o644)
        child = os.fork()
        if child == 0:
            Path("/proc/self/comm").write_text("execfail-probe")
            try:
                os.execv(target.name, [target.name])
            except OSError:
                os._exit(0)
        os.waitpid(child, 0)
    for line in trace:  # The caller stops waiting after a time limit.
        if (event := parse(line)) and event[0] == "execfail-probe" and event[2] == errno.EACCES:
            return


def main() -> None:
    folder = Path(sys.argv[1])
    folder.mkdir(parents=True, exist_ok=True)
    trace = open(sys.argv[2]) if len(sys.argv) > 2 else start_trace()
    if len(sys.argv) == 2:
        self_test(trace)
    (folder / "ready").write_text("ready\n")
    taken = written = not_found = 0
    next_not_found = 0.0
    with (folder / "events.log").open("a") as log:
        for line in trace:
            event = parse(line)
            if event is None:
                continue
            name, pid, code = event
            label = f"{time.time():.1f} {name} pid={pid} {errno.errorcode.get(code, code)}: {os.strerror(code)}"
            if written < MAX_LOG:
                written += log.write(label + "\n")
                log.flush()
            if not wanted(name, code):
                continue
            if code == errno.ENOENT:
                # Usually harmless PATH lookups, so they get their own snapshots, at most one an hour.
                if not_found < MAX_NOT_FOUND and time.monotonic() >= next_not_found:
                    not_found += 1
                    next_not_found = time.monotonic() + NOT_FOUND_GAP
                    snapshot(folder / f"not-found-{not_found}.txt", label)
            elif taken < MAX_SNAPSHOTS:
                taken += 1
                snapshot(folder / f"snapshot-{taken}.txt", label)


if __name__ == "__main__":
    if len(sys.argv) not in (2, 3):
        raise SystemExit(__doc__)
    main()
