import contextlib
import io
import os
import sys
import tempfile
import time
import unittest

from ios_integration_test import run


# Stands in for Flutter. Each run takes the next step of the plan.
FAKE = '''
import os, subprocess, sys, time
kind, folder, *plan = sys.argv[1:]
report = plan.pop().split("json:")[1] if kind == "test" else os.devnull
runs = os.path.join(folder, "runs")
with open(runs, "a") as f:
    f.write("x")
step = plan[os.path.getsize(runs) - 1]
if step == "build fails":
    sys.exit(3)
print("Xcode build done.", flush=True)
with open(report, "w") as f:
    f.write('{"test":{"name":"loading"},"type":"testStart"}\\n')
if step == "hangs":
    child = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(60)"])
    with open(os.path.join(folder, "child"), "w") as f:
        f.write(str(child.pid))
    time.sleep(60)
if kind == "drive":
    print("VMServiceFlutterDriver: Connecting to Flutter application at http://127.0.0.1/", flush=True)
with open(report, "a") as f:
    f.write('{"group":{"id":2},"type":"group"}\\n')
if step == "slow":
    time.sleep(2)
print("tests ran", flush=True)
sys.exit(1 if step == "tests fail" else 0)
'''


class IosIntegrationTest(unittest.TestCase):
    def start(self, *plan, kind="test"):
        with tempfile.TemporaryDirectory() as folder:
            resets = []
            output = io.StringIO()
            with contextlib.redirect_stdout(output):
                code = run([sys.executable, "-c", FAKE, kind, folder, *plan],
                           kind, lambda: resets.append(1), start_seconds=1)
            runs = os.path.getsize(os.path.join(folder, "runs"))
            child = os.path.join(folder, "child")
            if os.path.exists(child):
                with open(child) as f:
                    self.assert_gone(int(f.read()))
            self.assertEqual(runs - 1, len(resets))
            return code, runs, output.getvalue()

    def assert_gone(self, pid):
        with self.assertRaises(ProcessLookupError):
            for _ in range(50):
                os.kill(pid, 0)
                time.sleep(0.1)

    def test_passes(self):
        code, runs, output = self.start("passes")
        self.assertEqual((0, 1), (code, runs))
        self.assertIn("tests ran", output)

    def test_does_not_repeat_failures(self):
        self.assertEqual((1, 1), self.start("tests fail")[:2])
        self.assertEqual((3, 1), self.start("build fails")[:2])

    def test_does_not_stop_running_tests(self):
        code, runs, output = self.start("slow")
        self.assertEqual((0, 1), (code, runs))
        self.assertIn("The iOS tests started", output)

    def test_repeats_a_hang_once(self):
        code, runs, output = self.start("hangs", "passes")
        self.assertEqual((0, 2), (code, runs))
        self.assertIn("::warning::", output)
        self.assertEqual((1, 2), self.start("hangs", "tests fail")[:2])

    def test_gives_up_after_two_hangs(self):
        code, runs, output = self.start("hangs", "hangs")
        self.assertEqual((1, 2), (code, runs))
        self.assertIn("::error::", output)

    def test_drive(self):
        code, runs, output = self.start("hangs", "slow", kind="drive")
        self.assertEqual((0, 2), (code, runs))
        self.assertIn("The iOS tests started", output)


if __name__ == "__main__":
    unittest.main()
