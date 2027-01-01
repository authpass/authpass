import subprocess
import unittest
from unittest.mock import patch

from suites import ALL, APP, APPLE, changed_suites, select


class SuiteTests(unittest.TestCase):
    def test_scoped_changes(self):
        examples = [
            (["README.md", "docs/autofill/plan.md", "_docs/icon.svg"], set()),
            (["authpass/CHANGELOG.md", "README.md"], {"analyze"}),
            (["browser_extensions/autofill/src/worker.js"], {"chrome"}),
            (["browser_extensions/autofill/chrome/manifest.json"], {"chrome"}),
            (["authpass/_tools/chrome_fill/pair.js", "CLAUDE.md"], {"chrome"}),
            (["authpass/_tools/s1/analysis_options.yaml"], {"chrome", "analyze", "unit"}),
            (["authpass/_tools/s1/pubspec.yaml"], {"chrome", "analyze", "unit"}),
            (["authpass/_tools/s1/build.sh", "authpass/test/autofill/chrome_pairing_test.dart"],
             {"chrome", "analyze", "unit"}),
            (["authpass/android/app/build.gradle.kts"], {"android", "apk", "kotlin"}),
            (["authpass/lib/main.dart", "docs/autofill/plan.md"], APP),
            (["deps/autofill_service"], APP | {"kotlin"}),
            (["authpass/test/autofill/AutofillOutcomesTests.java"], {"android"}),
            (["authpass/test/autofill/AutofillOutcomesTests.swift"], {"ios"}),
            (["authpass/ios/Runner/AppDelegate.swift"], {"ios"}),
            (["autofill_module/lib/main.dart"], {"ios", "analyze", "unit"}),
            (["autofill_module/test/match_entries_test.dart"], {"ios", "analyze", "unit"}),
            (["autofill_module/pubspec.yaml"], {"ios", "analyze"}),
            (["autofill_module/pubspec.lock"], {"ios", "analyze"}),
            (["autofill_module/build_ios_framework.sh"], {"ios"}),
            (["authpass/test/entry_details_test.dart"], {"unit", "analyze"}),
            (["authpass/test_driver/app.dart"], {"unit", "analyze"}),
            (["authpass/_tools/windows/vm/bootstrap.ps1", "CLAUDE.md"], {"windows_vm"}),
            (["authpass/_tools/windows/vm/test_vm.py"], {"windows_vm"}),
            (["authpass/_tools/windows/windows-vm-run.sh"], {"windows_vm"}),
            (["authpass/_tools/windows/vm/README.md"], set()),
            (["authpass/_tools/windows/create_release.sh"], set()),
            (["authpass/_tools/_flutter_version.sh"], APP | {"kotlin", "windows_vm"}),
            (["authpass/_tools/install_flutter.sh"], APP | {"kotlin"}),
            (["authpass/_tools/test-android-native.sh"], APP | {"kotlin"}),
            (["authpass/_tools/windows/vm/stack.yml", "authpass/lib/main.dart"], APP | {"windows_vm"}),
            (["authpass/assets/help.md"], APP),
            (["unknown", "README.md"], APP),
            (["authpass/pubspec.lock"], APP),
            (["deps/kdbx.dart"], APP),
            (["authpass/lib/main.dart", "browser_extensions/autofill/chrome/manifest.json"], APP | {"chrome"}),
            ([".github/workflows/integration_test.yml"], ALL),
        ]
        for paths, expected in examples:
            with self.subTest(paths=paths):
                self.assertEqual(select(paths), expected)

    def test_iphone_tests_of_a_pull_request(self):
        shared = APP - {"ios"}
        examples = [
            (["authpass/lib/main.dart", "authpass/lib/l10n/app_en.arb"], shared),
            (["authpass/assets/help.md", "authpass_totp/lib/totp.dart"], shared),
            (["authpass/lib/main.dart", "authpass/ios/Runner/AppDelegate.swift"], APP),
            (["authpass/macos/Runner/AppDelegate.swift"], APP),
            (["authpass/lib/autofill/mac_passkeys.dart"], APP),
            (["authpass/lib/autofill/autofill_mirror.dart"], APP),
            (["authpass/pubspec.lock"], APP),
            (["authpass/integration_test/simple_kdbx_open_test.dart"], APP),
            (["authpass_passkey/lib/kdbx_passkey.dart"], APP),
            (["authpass/_tools/install_flutter.sh"], APP | {"kotlin"}),
            (["unknown"], APP),
            ([".github/workflows/integration_test.yml"], ALL),
        ]
        for paths, expected in examples:
            with self.subTest(paths=paths):
                self.assertEqual(select(paths, pull_request=True), expected)
                self.assertEqual(select(paths), expected | {"ios"})

    @patch("subprocess.check_output", return_value=b"authpass/lib/main.dart\0")
    def test_only_a_pull_request_leaves_out_the_iphone(self, git):
        self.assertEqual(changed_suites("base", pull_request=True), APP - {"ios"})
        self.assertEqual(changed_suites("base"), APP)

    def test_apple_files_exist(self):
        # A renamed file would silently lose its tests. The checkout in CI has
        # only the tree, not the files.
        files = subprocess.check_output(["git", "ls-tree", "-r", "--full-tree", "--name-only", "HEAD"], text=True).split("\n")
        for path in APPLE:
            with self.subTest(path=path):
                self.assertTrue(any(file.startswith(path) for file in files))

    @patch("subprocess.check_output")
    def test_large_move_includes_deleted_source(self, git):
        git.return_value = b"docs/guide.md\0" * 301 + b"docs/moved.md\0authpass/lib/old.dart\0"
        self.assertEqual(changed_suites("base"), APP)
        self.assertIn("--no-renames", git.call_args.args[0])

    @patch("subprocess.check_output", side_effect=subprocess.CalledProcessError(1, "git"))
    def test_unavailable_base_runs_everything(self, git):
        self.assertEqual(changed_suites("0" * 40), ALL)
        git.assert_not_called()
        with patch("builtins.print") as warning:
            self.assertEqual(changed_suites("missing"), ALL)
            warning.assert_called_once()


if __name__ == "__main__":
    unittest.main()
