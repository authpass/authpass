"""Run `flutter test` on iOS, and try again once if the tests never start.

Workaround for https://github.com/flutter/flutter/issues/181771: the command can
miss the address which the started app logs, and then wait for it forever.

Remove this script, its test and its use in integration_test.yml once
authpass/_tools/_flutter_version.sh has a version with the fix,
https://github.com/flutter/flutter/pull/193142. The 3.50 releases do not have
it, the 3.52 beta does.
"""
import os
import signal
import subprocess
import sys
import tempfile
import threading
import time


ISSUE = "https://github.com/flutter/flutter/issues/181771"
BUNDLE = "design.codeux.authpass.ios.debug"
BUILT = "Xcode build done"
# How long the tests may take to start after the build. The first start after the
# simulator was started took up to 300 seconds in 92 good runs.
START_SECONDS = 600


def has_started(report):
    """Whether `flutter test` is connected to the app and knows its tests."""
    try:
        with open(report, encoding="utf-8", errors="replace") as events:
            return any('"type":"group"' in event for event in events)
    except FileNotFoundError:
        return False


def stop(process):
    """Stop the command with everything it started, like the log reader."""
    for sig in (signal.SIGTERM, signal.SIGKILL):
        try:
            os.killpg(process.pid, sig)
        except (ProcessLookupError, PermissionError):
            break
        try:
            process.wait(timeout=10)
        except subprocess.TimeoutExpired:
            pass


def run_once(command, start_seconds):
    """Return the exit code, or None if the tests did not start in time."""
    with tempfile.TemporaryDirectory() as folder:
        report = os.path.join(folder, "report.json")
        # The output only shows a test which has finished.
        command = [*command, "--file-reporter=json:" + report]
        process = subprocess.Popen(
            command,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            text=True, errors="replace", start_new_session=True,
        )
        built = threading.Event()

        def forward():
            for line in process.stdout:
                print(line, end="", flush=True)
                if BUILT in line:
                    built.set()

        output = threading.Thread(target=forward, daemon=True)
        output.start()
        built_at = None
        started = False
        try:
            # A failed build or test ends the command. That is never retried.
            while process.poll() is None:
                if built_at is None and built.is_set():
                    built_at = time.monotonic()
                # The step has its own time limit for tests which are running.
                if built_at is not None and not started:
                    seconds = time.monotonic() - built_at
                    started = has_started(report)
                    if started:
                        print(f"The iOS tests started {seconds:.0f} seconds after the build.", flush=True)
                    elif seconds > start_seconds:
                        return None
                time.sleep(0.2)
            return process.returncode
        finally:
            stop(process)
            output.join(timeout=10)
            if not output.is_alive():
                process.stdout.close()


def run(command, reset, start_seconds):
    for attempt in (1, 2):
        result = run_once(command, start_seconds)
        if result is not None:
            return result
        if attempt == 1:
            print(f"::warning::The iOS tests did not start. Trying again, see {ISSUE}", flush=True)
            reset()
    print(f"::error::The iOS tests did not start twice. The app may crash, or see {ISSUE}", flush=True)
    return 1


def uninstall():
    """Stop the app and remove its data, so that the next run starts clean."""
    subprocess.run(["xcrun", "simctl", "uninstall", "booted", BUNDLE], check=False, timeout=120)


if __name__ == "__main__":
    # For example: ios_integration_test.py path/to/flutter test integration_test
    sys.exit(run(sys.argv[1:], uninstall, START_SECONDS))
