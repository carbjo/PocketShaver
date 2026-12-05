#!/usr/bin/env python3
"""Run glbench inside the Mac OS X guest without touching the real disk.

Boots the emulator on a throwaway qcow2 overlay of the Panther disk, shares this
folder with the guest as a CD named GLBench, opens Terminal with the keyboard
(Finder: Shift-Cmd-U, "Terminal", Cmd-O), types `cd`s to /Volumes/GLBench and `sh run.sh`
and collects the GLBENCH lines from osxguest.log (the emulator logs every guest
write() there). Quits the emulator when the run is over and prints the results.

The guest disk needs Xcode Tools (gcc) and a user that logs in automatically.
The base disk must not be in use by another emulator while this runs.

    hostrun.py [--app BINARY] [--disk Panther.qcow2] [--work DIR] [test-prefix ...]
"""

import argparse
import os
import re
import shutil
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
DOCUMENTS = os.path.expanduser("~/Library/Containers/com.carbjo.pocketshaverx/Data/Documents")
DEFAULT_APP = os.path.expanduser(
    "~/Library/Developer/Xcode/DerivedData/PocketShaverX-acemssqxzofgigcqblahjgsfaxer/"
    "Build/Products/Release-maccatalyst/PocketShaverX.app/Contents/MacOS/PocketShaverX")
QEMU_IMG = shutil.which("qemu-img") or "/opt/homebrew/bin/qemu-img"

# ADB / Mac virtual key codes (US layout).
KEYS = {
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11,
    "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21,
    "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31,
    "u": 32, "[": 33, "i": 34, "p": 35, "\n": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41,
    "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "\t": 48, " ": 49, "`": 50,
}
SHIFTED = {
    "!": "1", "@": "2", "#": "3", "$": "4", "%": "5", "^": "6", "&": "7", "*": "8", "(": "9",
    ")": "0", "_": "-", "+": "=", "{": "[", "}": "]", "|": "\\", ":": ";", '"': "'", "<": ",",
    ">": ".", "?": "/", "~": "`",
}
COMMAND = 55
SHIFT = 56
STEP = 0.06  # guest seconds between key events; the ADB queue holds 64


class Script:
    """Appends timed commands to the emulator's osxinputscript file."""

    def __init__(self, path):
        self.path = path
        self.time = 0.0
        open(path, "w").close()

    def at(self, seconds):
        self.time = max(self.time, seconds)

    def wait(self, seconds):
        self.time += seconds

    def emit(self, command):
        with open(self.path, "a") as script:
            script.write("%.3f %s\n" % (self.time, command))
        self.time += STEP

    def key(self, code, modifiers=()):
        for modifier in modifiers:
            self.emit("keydown %d" % modifier)
        self.emit("keydown %d" % code)
        self.emit("keyup %d" % code)
        for modifier in reversed(modifiers):
            self.emit("keyup %d" % modifier)

    def type(self, text):
        for char in text:
            if char in KEYS:
                self.key(KEYS[char])
            elif char.lower() in KEYS and char.isupper():
                self.key(KEYS[char.lower()], (SHIFT,))
            elif char in SHIFTED:
                self.key(KEYS[SHIFTED[char]], (SHIFT,))
            else:
                raise ValueError("cannot type %r" % char)


def guest_seconds(log_path):
    """The guest clock, from the newest 'script <timebase>' line (timebase / 16666666)."""
    latest = None
    if not log_path:
        return None
    try:
        with open(log_path, errors="replace") as log:
            for line in log:
                match = re.match(r"script (\d+) host ", line)
                if match:
                    latest = int(match.group(1))
    except FileNotFoundError:
        pass
    return None if latest is None else latest / 16666666.0


def write_prefs(source, target, overlay, cdfolder, extfs, script):
    replaced = {
        "disk": "disk %s" % overlay,
        "extfs": "extfs %s" % extfs,
        "foldercdname": "foldercdname GLBench",
        "screen": "screen win/1024/768",
        "catalystfullscreen": "catalystfullscreen false",
        "osxinputscript": "osxinputscript %s" % script,
        "nogui": "nogui true",
    }
    lines = []
    seen = set()
    with open(source) as prefs:
        for line in prefs:
            key = line.split(" ", 1)[0].strip()
            if key == "cdrom":
                if "cdrom" not in seen:
                    lines.append("cdrom %s" % cdfolder)
                seen.add("cdrom")
                continue
            if key in replaced:
                if key not in seen:
                    lines.append(replaced[key])
                seen.add(key)
                continue
            lines.append(line.rstrip("\n"))
    if "cdrom" not in seen:
        lines.append("cdrom %s" % cdfolder)
    for key, line in replaced.items():
        if key not in seen:
            lines.append(line)
    with open(target, "w") as prefs:
        prefs.write("\n".join(lines) + "\n")


def find_log(work, app, since):
    """osxguest.log lands in the emulator's working directory. The Catalyst app moves
    into its bundle's Resources folder, so look there too; only a log written since
    this run started counts."""
    candidates = [os.path.join(work, "osxguest.log")]
    if ".app/Contents/MacOS/" in app:
        candidates.append(os.path.join(app.split(".app/Contents/MacOS/")[0] + ".app", "Contents", "Resources", "osxguest.log"))
    for path in candidates:
        if os.path.exists(path) and os.path.getmtime(path) >= since:
            return path
    return None


def results(log_path):
    """The GLBENCH lines written by the guest, with continuation lines joined."""
    lines = []
    with open(log_path, errors="replace") as log:
        for line in log:
            match = re.match(r"write fd [12]: (GLBENCH .*)", line.rstrip("\n"))
            if not match:
                continue
            text = match.group(1).rstrip("\r")
            if text.startswith("GLBENCH + ") and lines:
                lines[-1] += text[len("GLBENCH + "):]
            else:
                lines.append(text)
    return lines


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--app", default=DEFAULT_APP, help="emulator binary (default: Release-maccatalyst PocketShaverX)")
    parser.add_argument("--disk", default=os.path.join(DOCUMENTS, "Panther.qcow2"), help="base guest disk (opened read-only)")
    parser.add_argument("--prefs", default=os.path.join(DOCUMENTS, ".sheepshaver_prefs"), help="prefs to start from")
    parser.add_argument("--work", default=os.path.join(os.environ.get("TMPDIR", "/tmp"), "osxglbench-run"), help="scratch folder")
    parser.add_argument("--boot", type=float, default=150, help="guest seconds to wait for the desktop")
    parser.add_argument("--timeout", type=float, default=900, help="host seconds before giving up")
    parser.add_argument("filters", nargs="*", help="only run tests whose names start with these")
    options = parser.parse_args()

    work = os.path.abspath(options.work)
    cdfolder = os.path.join(work, "GLBench")
    shutil.rmtree(work, ignore_errors=True)
    os.makedirs(cdfolder)
    os.makedirs(os.path.join(work, "extfs"))
    for name in ("glbench.c", "run.sh"):
        shutil.copy(os.path.join(HERE, name), cdfolder)
    with open(os.path.join(cdfolder, "args.txt"), "w") as args:
        args.write(" ".join(options.filters) + "\n")

    overlay = os.path.join(work, "overlay.qcow2")
    subprocess.run([QEMU_IMG, "create", "-q", "-f", "qcow2", "-F", "qcow2", "-b", os.path.abspath(options.disk), overlay], check=True)

    script = Script(os.path.join(work, "input.txt"))
    prefs = os.path.join(work, "prefs")
    write_prefs(options.prefs, prefs, overlay, cdfolder, os.path.join(work, "extfs"), script.path)

    base_mtime = os.path.getmtime(os.path.abspath(options.disk))
    log_path = None
    console = open(os.path.join(work, "stdout.txt"), "w")
    print("hostrun: booting %s in %s" % (os.path.basename(options.disk), work), flush=True)
    emulator = subprocess.Popen([options.app, "--config", prefs], cwd=work, stdout=console, stderr=subprocess.STDOUT)
    started = time.time()
    since = started - 1

    # Open Terminal from the Finder once the desktop should be up, then run the bench.
    script.at(options.boot)
    script.emit("shot %s" % os.path.join(work, "desktop.ppm"))
    script.emit("mouse 512 400")
    script.key(KEYS["u"], (COMMAND, SHIFT))
    script.wait(3)
    script.type("Terminal")
    script.wait(1)
    script.key(KEYS["o"], (COMMAND,))
    script.wait(8)
    # Only letters, dots, spaces and Return: those keys are the same on the layouts
    # guests use (on a Swedish layout the "/" key types "-"). Terminal starts in the
    # home folder, and extra "cd .." at / do nothing.
    script.type("cd ..\ncd ..\ncd ..\ncd Volumes\ncd GLBench\nsh run.sh\n")

    finished = None
    try:
        while time.time() - started < options.timeout:
            if emulator.poll() is not None:
                print("hostrun: emulator exited with %d" % emulator.returncode)
                break
            time.sleep(2)
            if os.path.getmtime(os.path.abspath(options.disk)) != base_mtime:
                # The emulator is writing the real disk, not the overlay: stop it now.
                emulator.kill()
                print("hostrun: the base disk changed during the run; emulator killed")
                return 3
            log_path = log_path or find_log(work, os.path.abspath(options.app), since)
            if log_path:
                lines = results(log_path)
                if any(line.startswith("GLBENCH EXIT") for line in lines):
                    finished = lines
                    break
        # One last screenshot (the GL window shows every test's cell), then quit.
        if emulator.poll() is None:
            script.time = 0
            script.emit("shot %s" % os.path.join(work, "final.ppm"))
            script.emit("quit")
            for _ in range(30):
                if emulator.poll() is not None:
                    break
                time.sleep(1)
            if emulator.poll() is None:
                emulator.terminate()
                emulator.wait(10)
    finally:
        if emulator.poll() is None:
            emulator.kill()
    for name in ("desktop", "final"):
        ppm = os.path.join(work, name + ".ppm")
        if os.path.exists(ppm):
            subprocess.run(["sips", "-s", "format", "png", ppm, "--out", os.path.join(work, name + ".png")],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    lines = finished if finished is not None else (results(log_path) if log_path else [])
    for line in lines:
        print(line)
    if finished is None:
        print("hostrun: no GLBENCH EXIT line after %.0f s; guest clock %s s; see %s and %s" %
              (time.time() - started, guest_seconds(log_path), log_path, os.path.join(work, "desktop.png")))
        return 2
    return 0 if any(re.match(r"GLBENCH DONE pass \d+ fail 0", line) for line in lines) else 1


if __name__ == "__main__":
    sys.exit(main())
