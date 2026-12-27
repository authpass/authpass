"""Select main-branch CI jobs from the complete set of changed paths."""
import json
import os
import subprocess


DART = {"analyze", "unit"}
APP = DART | {"ios", "android", "apk"}
ALL = APP | {"chrome", "kotlin", "windows_vm"}


def suites_for(path):
    if path.startswith("docs/") or (path.endswith(".md") and not path.startswith("authpass/assets/")):
        return set()
    if path.startswith("_docs/") and path.endswith((".png", ".svg")):
        return set()
    if path.startswith("browser_extensions/autofill/"):
        return {"chrome"}
    if path.startswith(("authpass/_tools/chrome_fill/", "authpass/_tools/s1/",
                        "authpass/_tools/s11/", "authpass/test/autofill/chrome_")):
        # The S1 bridge has its own analyzer rules and package manifest.
        dart_input = path.endswith((".dart", "/analysis_options.yaml", "/pubspec.yaml",
                                    "/pubspec.lock", "/pubspec_overrides.yaml"))
        return {"chrome"} | (DART if dart_input else set())
    if path == "autofill_module/pubspec.lock":
        # The analyze job compares the kdbx versions of all packages.
        return {"ios", "analyze"}
    if path.startswith(("authpass/ios/", "authpass/test_driver/", "autofill_module/")):
        return {"ios"} | (DART if path.endswith(".dart") else set())
    if path.startswith("authpass/android/"):
        return {"android", "apk", "kotlin"}
    if path == "deps/autofill_service":
        # Its Kotlin code is compiled into the app and its tests.
        return APP | {"kotlin"}
    if path.startswith("authpass/test/"):
        # Native AutoFill counter tests run in the corresponding device jobs.
        if path.endswith(".swift"):
            return {"ios"}
        if path.endswith((".java", ".kt")):
            return {"android"}
        return DART
    if path == "authpass/_tools/_flutter_version.sh":
        # The VM bootstrap template also reads the Windows SDK pin. The Kotlin
        # tests leave out tasks of Flutter's Gradle plugin by name.
        return APP | {"kotlin", "windows_vm"}
    if path in ("authpass/_tools/install_flutter.sh", "authpass/_tools/test-android-native.sh"):
        return APP | {"kotlin"}
    if path.startswith(("authpass/_tools/windows/vm/", "authpass/_tools/windows/windows-vm-")):
        return {"windows_vm"}
    if path.startswith("authpass/_tools/windows/"):
        return DART if path.endswith(".dart") else set()
    if path.startswith((".github/ci/", ".github/workflows/")):
        return ALL
    # Shared app code, dependency pins, submodules and unfamiliar paths.
    return APP


def select(paths):
    selected = set()
    for path in paths:
        selected.update(suites_for(path))
    return selected


def changed_suites(base):
    # On a PR, HEAD is GitHub's test merge. Compare it to the base it was
    # merged into. On a push, compare the whole push, including older commits.
    if not base or not base.strip("0"):
        return ALL
    try:
        diff = subprocess.check_output([
            "git", "diff", "--no-renames", "--name-only", "-z", base, "HEAD", "--",
        ])
    except subprocess.CalledProcessError:
        print("::warning::Cannot compare the base commit. Running all suites.")
        return ALL
    # Treat a move as a deletion plus an addition, even when moved into docs.
    return select(os.fsdecode(path) for path in diff.split(b"\0") if path)


if __name__ == "__main__":
    selected = sorted(changed_suites(os.environ["BASE"]))
    print("Selected suites", selected)
    with open(os.environ["GITHUB_OUTPUT"], "a") as out:
        print("suites=" + json.dumps(selected), file=out)
