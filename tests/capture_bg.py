#!/usr/bin/env python3
"""Runs tests/capture.gd in the background on a Mac: no window, no Dock icon, no sound, no focus change.

    python3 tests/capture_bg.py menu
    python3 tests/capture_bg.py soldier rocket banner 0 3 40 2
    python3 tests/capture_bg.py touch            the phone version, see touch.gd

Godot's "embedded" mode draws without a window, but it wants an editor to talk to.
This script plays the editor: it accepts the connection and ignores what it receives.
"""
import os
import socket
import subprocess
import sys
import threading

PROJECT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TIMEOUT = 50
PHONE = sys.argv[1:2] == ["touch"]
SIZE = next((a for a in sys.argv[2:] if PHONE and a[0].isdigit()), "1600x720" if PHONE else "1600x900")


def swallow(server):
    try:
        conn, _ = server.accept()
        while conn.recv(65536):
            pass
    except OSError:
        pass


def main():
    server = socket.create_server(("127.0.0.1", 0))
    threading.Thread(target=swallow, args=(server,), daemon=True).start()
    cmd = ["godot", "--path", PROJECT, "--embedded", "--audio-driver", "Dummy",
           "--remote-debug", "tcp://127.0.0.1:%d" % server.getsockname()[1],
           "--wid", "1", "--editor-pid", str(os.getpid()), "--resolution", SIZE,
           "--script", "tests/touch.gd" if PHONE else "tests/capture.gd", "--", *sys.argv[1:], *(["--touch"] if PHONE else [])]
    game = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    late = threading.Timer(TIMEOUT * (8 if PHONE else 1), game.kill)
    late.start()
    broken = False
    for line in game.stdout:
        print(line, end="", flush=True)
        if "SCRIPT ERROR" in line and not broken:   # the game would wait for the editor forever
            broken = True
            threading.Timer(0.5, game.kill).start()
    code = game.wait()
    late.cancel()
    if code < 0:
        print("FAIL  stopped: " + ("script error" if broken else "no end after %d seconds" % TIMEOUT))
    return 1 if broken or code else 0


if __name__ == "__main__":
    sys.exit(main())
