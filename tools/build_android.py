#!/usr/bin/env python3
"""Makes build/TF2MOBA-android.apk, ready to send to friends.

    python3 tools/build_android.py

Needs on this Mac: Godot 4.8 with its Android export templates, the Android SDK (comes with Android Studio) and
Java 17 (brew install openjdk@17). It does not change the settings of your Godot editor.

The key: Android installs an update only when it is signed with the same key as the old version.
The first run makes the key in KEYS. Keep a copy of this folder in a safe place, and never put it on GitHub.
"""
import os
import secrets
import shutil
import subprocess
import sys
import tempfile

PROJECT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HOME = os.path.expanduser("~")
GODOT_DATA = HOME + "/Library/Application Support/Godot"
KEYS = HOME + "/Library/Application Support/tf2moba-android-key"
SDK = os.environ.get("ANDROID_HOME", HOME + "/Library/Android/sdk")
JAVA = os.environ.get("JAVA_HOME", "/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home")
OUT = PROJECT + "/build/TF2MOBA-android.apk"


def key():
    store, secret = KEYS + "/release.keystore", KEYS + "/password.txt"
    if not os.path.exists(store):
        os.makedirs(KEYS, mode=0o700, exist_ok=True)
        with open(os.open(secret, os.O_CREAT | os.O_WRONLY | os.O_TRUNC, 0o600), "w") as f:
            f.write(secrets.token_hex(16))
        subprocess.run([JAVA + "/bin/keytool", "-genkeypair", "-keystore", store, "-storetype", "PKCS12", "-alias", "tf2moba",
                        "-keyalg", "RSA", "-keysize", "2048", "-validity", "20000", "-dname", "CN=TF2 MOBA fan game",
                        "-storepass:file", secret], check=True)
        print("New key: " + KEYS)
    with open(secret) as f:
        return store, f.read().strip()


def main():
    for need in (SDK + "/platform-tools", JAVA + "/bin/java", GODOT_DATA + "/export_templates"):
        if not os.path.exists(need):
            sys.exit("Not found: " + need)
    store, password = key()
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    if os.path.exists(OUT):
        os.remove(OUT)
    with tempfile.TemporaryDirectory() as home:   # Godot reads its own settings from here
        data = home + "/Library/Application Support/Godot"
        os.makedirs(data)
        os.symlink(GODOT_DATA + "/export_templates", data + "/export_templates")
        with open(data + "/editor_settings-4.8.tres", "w") as f:
            f.write('[gd_resource type="EditorSettings" format=3]\n\n[resource]\n'
                    'export/android/java_sdk_path = "%s"\nexport/android/android_sdk_path = "%s"\n'
                    'export/android/shutdown_adb_on_exit = false\n' % (JAVA, SDK))
        env = dict(os.environ, HOME=home, JAVA_HOME=JAVA, GODOT_ANDROID_KEYSTORE_RELEASE_PATH=store,
                   GODOT_ANDROID_KEYSTORE_RELEASE_USER="tf2moba", GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=password)
        godot = shutil.which("godot") or sys.exit("Not found: godot")
        done = subprocess.run([godot, "--headless", "--path", PROJECT, "--export-release", "Android", OUT],
                              env=env, capture_output=True, text=True)
    # Godot sometimes crashes while it closes, after the work is done. The check of the signature below finds a broken file.
    if not os.path.exists(OUT) or (done.returncode and "Verifying APK" not in done.stdout):
        sys.exit(done.stdout + done.stderr)
    tools = SDK + "/build-tools/" + sorted(os.listdir(SDK + "/build-tools"))[-1]
    subprocess.run([tools + "/apksigner", "verify", OUT], env=dict(os.environ, JAVA_HOME=JAVA), check=True)
    print("%s  (%.0f MB)" % (OUT, os.path.getsize(OUT) / 1e6))


if __name__ == "__main__":
    main()
