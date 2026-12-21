#!/usr/bin/env python3
"""Run one Godot headless test serially and print a concise brief summary.

Usage: python3 tools/run_test_brief.py <test_name> [--timeout 900] [-- <extra godot args>]
Full raw stdout+stderr is saved to /workspace/notes/wip/test-logs/<test_name>.log.
Exit code = the test's exit code (124 on timeout).
"""
import os
import re
import subprocess
import sys
import time

GODOT = "/home/box/bin/godot"
LOG_DIR = "/workspace/notes/wip/test-logs"
ERR_RE = re.compile(r"SCRIPT ERROR|^\s*ERROR:|Parse Error|SHADER ERROR|USER ERROR")
KEY_RE = re.compile(r"FAIL|fails=", re.I)
METRIC_RE = re.compile(r"\b(avg|mean|p95|median|statements?|varying)\b", re.I)
MAX_KEY = 25


def main():
    args = sys.argv[1:]
    extra = []
    if "--" in args:
        i = args.index("--")
        extra, args = args[i + 1:], args[:i]
    timeout = "900"
    if "--timeout" in args:
        i = args.index("--timeout")
        timeout = args[i + 1]
        del args[i:i + 2]
    if len(args) != 1:
        print(__doc__)
        return 2
    name = os.path.basename(args[0])
    if name.endswith(".gd"):
        name = name[:-3]
    os.makedirs(LOG_DIR, exist_ok=True)
    log_path = os.path.join(LOG_DIR, name + ".log")
    cmd = ["timeout", timeout, "env", "HOME=/tmp", GODOT, "--headless", "--fixed-fps", "60",
           "--path", ".", "-s", "res://scripts/tests/%s.gd" % name] + extra
    t0 = time.time()
    with open(log_path, "wb") as f:
        p = subprocess.run(cmd, stdout=f, stderr=subprocess.STDOUT)
    dt = time.time() - t0
    raw = open(log_path, "rb").read().decode("utf-8", "replace")
    lines = raw.splitlines()

    print("[brief] %s: exit=%d time=%.1fs log_lines=%d" % (name, p.returncode, dt, len(lines)))
    print("[brief] full log: %s" % log_path)
    if p.returncode == 124:
        print("[brief] TIMEOUT after %ss" % timeout)

    leak = lambda l: "leaked" in l and "at exit" in l
    err_idx = next((i for i, l in enumerate(lines) if ERR_RE.search(l) and not leak(l)), None)
    n_leak = sum(1 for l in lines if ERR_RE.search(l) and leak(l))
    if err_idx is not None:
        print("[brief] first error block:")
        block = [lines[err_idx]]
        for l in lines[err_idx + 1:]:
            s = l.strip()
            if len(block) >= 6 or not s:
                break
            if l[:1] in (" ", "\t") or s.startswith(("at:", "[", "GDScript backtrace")):
                block.append(l)
            else:
                break
        for l in block:
            print("  " + l.rstrip()[:220])
        n_err = sum(1 for l in lines if ERR_RE.search(l) and not leak(l))
        if n_err > 1:
            print("  (total error lines: %d)" % n_err)
    elif n_leak:
        print("[brief] only exit-leak ERROR lines (%d, harmless; see full log)" % n_leak)

    fails, metrics, seen = [], [], set()
    for l in lines:
        s = l.rstrip()
        if not s or s in seen or ERR_RE.search(s):
            continue
        if KEY_RE.search(s):
            seen.add(s)
            fails.append(s)
        elif METRIC_RE.search(s):
            seen.add(s)
            metrics.append(s)
    picked = fails[:MAX_KEY]
    if len(picked) < MAX_KEY:
        picked += metrics[:MAX_KEY - len(picked)]
    summary = [k for k in fails if "fails=" in k]
    if summary and summary[-1] not in picked:
        picked = picked[:MAX_KEY - 1] + [summary[-1]]
    total = len(fails) + len(metrics)
    if picked:
        print("[brief] FAIL / summary lines (%d of %d shown):" % (len(picked), total))
        for k in picked:
            print("  " + k[:220])
    elif err_idx is None:
        print("[brief] no FAIL / summary lines found")
    return p.returncode


if __name__ == "__main__":
    sys.exit(main())
