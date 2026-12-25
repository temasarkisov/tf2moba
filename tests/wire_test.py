#!/usr/bin/env python3
"""Real connections over the internet: two games without a window talk to each other. About 45 seconds.

    python3 tests/wire_test.py              all cases at the same time
    python3 tests/wire_test.py cut own -v   only these, with the connection reports
"""
import json
import os
import secrets
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

PROJECT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CASES = ["all", "direct", "lines", "own", "stall", "cut", "again"]


def side(role, code, case):
    out = subprocess.run(["godot", "--headless", "--path", PROJECT, "--script", "tests/wire_test.gd", "--", role, code, case],
                         capture_output=True, text=True, timeout=90)
    text = out.stdout + out.stderr
    line = next((x for x in text.splitlines() if x.startswith("RESULT ")), None)
    return (json.loads(line[7:]) if line else None), text


def problems(case, h, g):
    if not h or not g:
        return ["a program broke"]
    if g["open"] < 0:
        return ["no connection"]
    bad = []
    if h["texts"] != 100 or g["texts"] != 100 or not (h["order"] and g["order"]):
        bad.append("sure messages: host %d, guest %d of 100" % (h["texts"], g["texts"]))
    ways = [w for _, w in g["ways"]]
    if case in ("all", "direct", "stall") and ways[-1] not in ("direct", "own server"):
        bad.append("ends over " + ways[-1])
    if case == "own" and ways[-1] != "own server":
        bad.append("our own server did not open")
    if case == "stall" and (g["longest"] > 2.2 or any(t > 16 for t, _ in g["ways"])):
        bad.append("a short stop changed the way")
    if case == "cut" and (not any(t > 14 for t, _ in g["ways"]) or g["longest"] > 5 or ways[-1] not in ("direct", "own server")):
        bad.append("did not change the way and come back")
    if case == "again" and (h["opens"] != 2 or h["byes"] < 1):
        bad.append("the guest did not come back")
    return bad


def run(case):
    code = "".join(secrets.choice("ABCDEFGHJKMNPQRSTUVWXYZ23456789") for _ in range(12))
    with ThreadPoolExecutor(2) as two:
        h, g = two.map(lambda r: side(r, code, case), ["host", "guest"])
    return case, h, g


def main():
    verbose = "-v" in sys.argv
    chosen = [a for a in sys.argv[1:] if a in CASES] or CASES
    failed = 0
    with ThreadPoolExecutor(len(chosen)) as pool:
        for case, (h, ht), (g, gt) in pool.map(run, chosen):
            bad = problems(case, h, g)
            failed += bool(bad)
            print("%s %-7s %s" % ("FAIL " if bad else "ok   ", case, "; ".join(bad)))
            if g:
                print("        open after %ss, %d of %d answers, median %d ms, 95%% %d ms, longest silence %ss, ways %s" % (
                    g["open"], g["answers"], g["asked"], g["median"], g["p95"], g["longest"], g["ways"]))
            if verbose or not (h and g):
                print(ht + "\n" + gt)
            elif any("ERROR" in t for t in (ht, gt)):
                print("\n".join(x for x in (ht + gt).splitlines() if "ERROR" in x or " at: " in x)[:1500])
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
