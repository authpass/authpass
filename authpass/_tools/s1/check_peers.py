"""Local S1 tests with real signatures, App Sandbox and disposable app copies."""

import contextlib
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import time


ORIGIN = "chrome-extension://hemoldkfafeobimnghkipdlfgbkpnpcj/"
HOST = Path("Contents/Helpers/S1Bridge.app")
LAUNCHER = Path("Contents/MacOS/authpass-bridge")


def frame(message):
    payload = f'"{message}"'.encode()
    return struct.pack("<I", len(payload)) + payload


@contextlib.contextmanager
def running(app, log):
    with log.open("wb") as stream:
        process = subprocess.Popen(
            [app / "Contents/MacOS/AuthPass"], stdout=stream, stderr=stream
        )
        try:
            for _ in range(300):
                if process.poll() is not None or b"S1 bind failed" in log.read_bytes():
                    raise RuntimeError("Runner failed to start")
                if b"S1 listening" in log.read_bytes():
                    break
                time.sleep(0.1)
            else:
                raise TimeoutError("Runner did not listen. Check for a macOS container prompt.")
            yield
        finally:
            process.terminate()
            process.wait(timeout=5)
            print(log.read_text(), flush=True)
            if "Unhandled Exception" in log.read_text():
                raise RuntimeError("Runner reported an unhandled exception")


def probe(host, expected, message=frame("ping")):
    reply = subprocess.run(
        [host / LAUNCHER, ORIGIN], input=message, capture_output=True,
        check=True, timeout=9,
    )
    if reply.stdout != frame(expected):
        raise RuntimeError(f"Expected {expected} from {host.name}")
    print(host.name, expected, flush=True)
    return reply.stderr


def sign(path, plist, *args):
    subprocess.run([
        "codesign", "--force", "--options", "runtime", "--timestamp=none",
        "--sign", os.environ["S1_SIGN"], "--entitlements", plist, *args, path,
    ], check=True)
    subprocess.run(["codesign", "--verify", "--strict", "--deep", path], check=True)


def check(out, work):
    app = out / "S1 Test/AuthPass.app"
    host = app / HOST
    copy = work / "Copy.app"
    other = work / "Other.app"
    for path in (copy, other):
        subprocess.run(["cp", "-cR", host, path], check=True)
    subprocess.run([
        "plutil", "-replace", "CFBundleIdentifier", "-string",
        "design.codeux.authpass.s1.other", other / "Contents/Info.plist",
    ], check=True)
    sign(other, out / "host.plist")
    moved = work / "Moved ü.app"
    subprocess.run(["cp", "-cR", app, moved], check=True)
    log = work / "runner.log"
    with running(app, log):
        probe(host, "pong")
        # A second install cannot own the socket or offer to register.
        folder = work / "S1 Chrome/NativeMessagingHosts"
        folder.mkdir(parents=True)
        duplicate = subprocess.run(
            [moved / "Contents/MacOS/AuthPass", "--restore", folder],
            capture_output=True, timeout=15,
        )
        if (duplicate.returncode != 1 or b"S1 bind failed" not in duplicate.stderr
                or b"S1 requesting folder access" in duplicate.stderr or any(folder.iterdir())):
            raise RuntimeError("Competing Runner did not stop before registration")
        probe(host, "pong")
        probe(other, "unavailable")
        probe(copy, "unavailable")
        probe(host, "invalid", b"\xff" * 4)
        wrong = subprocess.run([host / LAUNCHER, "wrong"], capture_output=True, timeout=5)
        if wrong.returncode != 64 or wrong.stdout:
            raise RuntimeError("Unexpected origin accepted")
        probe(host, "pong")
        # A failed connection alone would not demonstrate a peer rejection.
        if log.read_text().count("S1 rejected launcher peer") != 2:
            raise RuntimeError("Expected two launcher rejections in the Runner")
    probe(host, "unavailable")

    with running(moved, log):
        probe(moved / HOST, "pong")
    # Keep the bundle ID (which the Runner uses to check the launcher)
    # and nested code intact. The genuine launcher must reject this Runner
    # despite its correct path, team, App Group and acknowledgement.
    sign(moved, out / "app.plist", "-i", "design.codeux.authpass.s1.other-runner")
    with running(moved, log):
        errors = probe(moved / HOST, "unavailable")
        if b"S1 rejected Runner peer signature" not in errors or "pong" in log.read_text():
            raise RuntimeError("Expected a Runner signature rejection in the launcher")
    # Keep both the launcher identity and bundle path valid. Change only
    # the runtime identifier, signing the disposable copy inside out.
    sign(moved / HOST / "Contents/MacOS/dartaotruntime", out / "runtime.plist",
         "-i", "design.codeux.authpass.s1.other-runtime")
    sign(moved / HOST, out / "host.plist")
    sign(moved, out / "app.plist")
    with running(moved, log):
        probe(moved / HOST, "unavailable")
        if "S1 rejected runtime peer signature" not in log.read_text():
            raise RuntimeError("Expected a runtime rejection in the Runner")
    # Isolate launcher identifier validation from sandbox lookup failures
    # for binaries outside the running bundle.
    alternate = work / "Alternate.app"
    subprocess.run(["cp", "-cR", app, alternate], check=True)
    sign(alternate / HOST, out / "host.plist", "-i", "design.codeux.authpass.s1.other")
    sign(alternate, out / "app.plist")
    with running(alternate, log):
        probe(alternate / HOST, "unavailable")
        if "S1 rejected launcher peer signature" not in log.read_text():
            raise RuntimeError("Expected a launcher rejection in the Runner")
    print("S1 peer checks passed")


if __name__ == "__main__":
    root = Path(sys.argv[1]).resolve(strict=True)
    with tempfile.TemporaryDirectory(dir=root) as directory:
        check(root, Path(directory))
