# Disposable Windows GUI tests

Use these scripts for a **trusted AuthPass revision and synthetic test data only**.
Run the controller on a Mac or Linux machine with Bash, Python 3.9+ and AWS CLI
v2, or in a signed-in AWS CloudShell. No remote desktop connection, Windows
password, SSH key, inbound port or access key on disk is needed. The caller
must already have an authorized AWS session and permission to spend credits.

## One run

From the repository root, set `run` to a **new absolute directory** in the
session scratchpad. Its parent must exist. The following starts billable
resources, permits a single automatic console sign-in, tests headed Chrome
and the portable AuthPass 1.9.14 build 2385, and deletes the stack on exit.

```bash
tools=authpass/_tools/windows
AWS_REGION=eu-north-1 "$tools/windows-vm-run.sh" --allow-desktop "$run" --chrome > "$run.log" 2>&1
```

Check the command's exit code and read `$run.log`. Expect a successful test
and `DELETE_COMPLETE`. In `$run/evidence`, inspect `result.json`, `run.log`,
`onboarding.png`, `selection.png` and, with `--chrome`, `chrome.png`.
Open the images to check for unexpected dialogs, rendering issues or clipped
controls. The test job runs under the non-admin AuthPassTest account on
Windows Server 2025. Do not connect to that desktop or run two jobs at once.

* AuthPass opens in a fresh writable portable directory. The test locates
  the two large onboarding buttons in the English first-run screen, clicks
  the first with the Windows mouse, checks the file selector's quick-unlock
  log event, and verifies that the window stayed in front and changed.
  Changed theme colors, layout or log messages may require a test update.
* Chrome opens a disposable profile on a local page. A physical click must
  change its window title. This checks desktop input and rendering only.
  Testing extension pairing and autofill requires a Windows native messaging
  host and a separate scenario. Use only a local fixture and fake credentials.

## Running from CloudShell

When the local AWS CLI is unavailable, package only the runner and SDK pin
from the repository root. Set `bundle` to a new absolute ZIP path under the
session scratchpad.

```bash
zip -q "$bundle" authpass/_tools/_flutter_version.sh \
  authpass/_tools/windows/windows-vm-{create,test,destroy,run}.sh \
  authpass/_tools/windows/vm/{README.md,stack.yml,commands-role.yml,machine.py,desktop.py,test_vm.py} \
  authpass/_tools/windows/vm/{bootstrap,build,chrome,dispatch,run,smoke}.ps1
shasum -a 256 "$bundle"
```

In the authorized region use CloudShell Actions → Upload file. Verify
the ZIP with `sha256sum`, extract it into an empty directory and run the
command above from there. Use a fresh directory under the CloudShell
home for `run`. To keep the job independent of the terminal, use
`nohup` and redirect output to a log. The job still depends on the
CloudShell environment staying active. For fully scheduled runs use a
controller with an existing non-interactive AWS session. Collect the
evidence directory and verify deletion before closing the session.

## Source and custom scenarios

Use a full 40-character commit available from the public authpass/authpass
repository. A local checkout or unpublished commits are not uploaded
automatically. To include a small change, inspect a git patch first, including
the list of files. Do not include production secrets, database files or
unreviewed third-party code. Git diff omits untracked files.

```bash
base=$(git rev-parse HEAD)
git diff --binary "$base" -- authpass/lib > "$run.patch"
git diff --stat "$base" -- authpass/lib
# Only pass --patch if the reviewed patch has changes.
"$tools/windows-vm-run.sh" --allow-desktop "$run" --revision "$base" --patch "$run.patch" > "$run.log" 2>&1
```

The SDK comes from `authpass/_tools/_flutter_version.sh` in the controller
checkout. Use the same pin as the target revision. The test fetches the
three path dependencies, builds `lib/env/development.dart` with portable
storage and auto-update disabled, then exercises the new binary.
When Flutter cannot create plugin symlinks, the limited user creates
directory junctions for the Windows and Linux plugin lists. Flutter
checks both even for a Windows build. Developer Mode can stay off.
Patch and test code together must fit the 55,000-character compressed
base64 payload limit. Prefer a public commit for larger changes.

Pass `--scenario /absolute/path/test.ps1` to replace the AuthPass smoke
scenario. It runs in a child scope with `$exe` (absolute app path),
`$work`, `$out`, `$session`, and the helpers `Phase`, `Capture` and `Click`.
See [smoke.ps1](smoke.ps1). Throw on failure, check native exit codes and
close only the processes you launched in a finally block. Use `Capture name`
to save a desktop PNG. Put up to 20 files, each at most 3 MB, in `$out`.
Use simple ASCII names with .png, .jpg, .json or .log extensions. The test
controller reserves run.log and result.json. The artifacts and commands
pass through AWS Systems Manager command history. Never use real accounts,
vaults, keys or passwords, even in logs or screenshots.

## Reuse a single machine for a debugging session

```bash
state="$run.json"
"$tools/windows-vm-create.sh" --state "$state" --allow-desktop --minutes 120
"$tools/windows-vm-test.sh" --state "$state" --output "$run-first" --chrome
"$tools/windows-vm-test.sh" --state "$state" --output "$run-second" --revision "$base"
# Optional: repeat a GUI scenario with the exact same executable.
# Set job to the GUI... identifier printed by the source run.
"$tools/windows-vm-test.sh" --state "$state" --output "$run-replay" --revision "$base" --reuse-build "$job"
"$tools/windows-vm-destroy.sh" --state "$state"
```

Keep the original job's `result.json` with any replays. A replay records the
original job ID in `reuse_build`. The original result records `patch_sha256`
when a patch was supplied. The revision alone identifies only the base commit.

Always destroy after the last test, including after errors. Keep the state
file until deletion is confirmed. If the one-command run was interrupted,
retry `windows-vm-destroy.sh --state "$run/stack.json"`. The scripts check the
exact CloudFormation ARN and ownership tags before deletion. If creation
lost its response before writing state, inspect the unique stack name from
the log in CloudFormation. Verify its resources and remove that stack.
Do not delete by name prefix. Test logs and evidence are local to the
controller. Download what you need before leaving a temporary CloudShell.

## Infrastructure and trust

* Default region is Stockholm. Requires a default VPC with outbound internet,
  m7i-flex.large capacity, the public Windows Server 2025 English Full Base
  AMI parameter, and permission to manage CloudFormation, an instance role
  and profile, EC2 and SSM Run Command. The script does not change billing
  plans or set up persistent credentials. Inspect the generated CloudFormation
  without contacting AWS via `windows-vm-create.sh --state unused --render`.
* The VM has a public address for egress in the default subnet, no inbound
  rules, HTTP/HTTPS egress, IMDSv2 and an encrypted 80 GiB gp3 root disk
  deleted at termination. The instance role is limited to SSM communication.
  Authorized Run Command callers have SYSTEM access. Only use a trusted
  account. The application and scenarios run in a limited interactive task.
* Setup uses a random local password in Winlogon for one reboot. During that
  interval privileged processes may read it. A SYSTEM task clears the setting
  at login or after ten minutes. The controller checks that the password
  setting is gone, automatic login is off, the shutdown timer exists and
  the correct user's Explorer process is in an interactive session.
* A Windows task requests termination after 120 minutes by default (45–240
  minutes via create). This depends on Windows being healthy. It cannot
  remove the CloudFormation stack, so always use destroy. A stopped or
  broken VM can retain billable storage. No snapshots are created.
* Provisioning, build and test time all consume credits. Never launch on
  untrusted pull requests or install a persistent public-repository runner.

## Sign-ins older than 12 hours

AWS refuses commands to a machine with `AccessDenied` 12 hours after
`aws login`, even if the sign-in is valid for longer and everything else still
works. [commands-role.yml](commands-role.yml) has a role without that limit. It may only
run scripts on machines with the tag of these tests and read the results.
The scripts use it if the account has it, and the sign-in itself otherwise.

Create it once per account. `caller` is the ARN of the IAM role you sign in
with, including its path, as `aws iam get-role` shows it.

```bash
aws cloudformation deploy --region eu-north-1 --stack-name AuthPassTestMachineCommands \
  --template-file authpass/_tools/windows/vm/commands-role.yml \
  --capabilities CAPABILITY_NAMED_IAM --parameter-overrides Caller="$caller"
```

Whoever has a valid sign-in of that caller can then send commands to test
machines. To limit that, shorten the sign-in duration of the caller's role.

## Offline checks

From this directory run `python3 -B -m unittest -v test_vm` with `TMPDIR`
set to the session scratchpad. ShellCheck the four launchers in the parent
directory. These checks do not provision resources.
