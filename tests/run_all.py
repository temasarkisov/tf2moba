#!/usr/bin/env python3
"""Runs all rule and online tests at the same time, without a window.

    python3 tests/run_all.py            everything, about 1 minute
    python3 tests/run_all.py -v         also shows the checks that are fine
"""
import os
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

PROJECT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PARTS = [["sim_test"]] + [["net_test", name] for name in
                          ["messages", "own", "smooth", "hits", "dodge", "classes", "goals", "match", "long"]]


def run(part):
    began = time.time()
    cmd = ["godot", "--headless", "--path", PROJECT, "--script", "tests/%s.gd" % part[0], "--", *part[1:]]
    try:
        done = subprocess.run(cmd, capture_output=True, text=True, timeout=300)
        out, code = done.stdout + done.stderr, done.returncode
    except subprocess.TimeoutExpired:
        out, code = "FAIL  no end after 5 minutes", 1
    if "SCRIPT ERROR" in out or "checks passed" not in out:
        code = code or 1
    return part, out, code, time.time() - began


def main():
    verbose = "-v" in sys.argv
    bad = 0
    with ThreadPoolExecutor(max_workers=max(2, (os.cpu_count() or 4) // 2)) as pool:   # leave room for other work
        for part, out, code, secs in pool.map(run, reversed(PARTS)):   # the long ones first
            bad += code != 0
            print("%s %s (%.0f s)" % ("ok   " if code == 0 else "FAIL ", " ".join(part), secs))
            for line in out.splitlines():
                if verbose or line.startswith(("FAIL", "SCRIPT ERROR", "ERROR", " ")) or (code and "at:" in line):
                    print("      " + line.strip())
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
