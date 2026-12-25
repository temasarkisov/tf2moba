#!/usr/bin/env python3
"""A real match with friends over the internet: four games without a window. About 45 seconds.

    python3 tests/online_test.py            every way is allowed
    python3 tests/online_test.py lines      only over the public message servers (also: direct, own)
    python3 tests/online_test.py all -v     with everything that the games print
"""
import os
import subprocess
import sys
import threading

PROJECT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ONLY = next((a for a in sys.argv[1:] if a in ("lines", "direct", "own")), "")
VERBOSE = "-v" in sys.argv
bad = 0
done = 0


def game(role, code=""):
    return subprocess.Popen(["godot", "--headless", "--path", PROJECT, "--audio-driver", "Dummy", "--script", "tests/online_test.gd", "--",
                             role, code, *(["-v"] if VERBOSE else [])],
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env={**os.environ, "ONLY": ONLY})


def show(line):
    global bad, done
    broken = line.startswith("FAIL") or "SCRIPT ERROR" in line or line.startswith("ERROR")
    bad += broken
    done += line.startswith("DONE")
    if VERBOSE or broken or line.startswith(("ok ", "[", "   at", "          at", "     at: _", "   GDScript")):
        print(line, end="", flush=True)


def read(p):
    for line in p.stdout:
        show(line)


def main():
    host = game("host")
    games = [host]
    late = threading.Timer(100, lambda: [g.kill() for g in games])
    late.start()
    threads = []
    for line in host.stdout:
        if line.startswith("CODE "):
            for role in ("stay", "leave", "old"):
                g = game(role, line.split()[1])
                games.append(g)
                threads.append(threading.Thread(target=read, args=(g,)))
                threads[-1].start()
        else:
            show(line)
    for t in threads:
        t.join()
    late.cancel()
    print("%s: %d problems, %d of 4 games came to the end" % (ONLY or "all", bad, done))
    sys.exit(1 if bad or done != 4 else 0)


if __name__ == "__main__":
    main()
