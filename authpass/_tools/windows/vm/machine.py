"""Control only the disposable stack recorded in the caller's state file."""
import argparse
import json
import os
from pathlib import Path
import re
import secrets
import signal
import subprocess
import sys
import textwrap
import time

import desktop

HERE = Path(__file__).resolve().parent
PURPOSE = "authpass-windows-gui-v1"
PREFIX = "AuthPass-GUI-"
COMMANDS_ROLE = "AuthPassTestMachineCommands"


def render(minutes):
    pins = (HERE / "../../_flutter_version.sh").read_text()
    archive = re.search(r"^FLUTTER_WINDOWS_ARCHIVE='(stable/windows/[\w.-]+\.zip)'$", pins, re.M)
    sha = re.search(r"^FLUTTER_WINDOWS_SHA256='([a-f0-9]{64})'$", pins, re.M)
    if not archive or not sha:
        raise ValueError("Missing or invalid Flutter Windows pin")
    script = (HERE / "bootstrap.ps1").read_text()
    script = script.replace("@ARCHIVE@", archive[1]).replace("@SHA@", sha[1])
    script = script.replace("@MINUTES@", str(minutes))
    template = (HERE / "stack.yml").read_text()
    marker = "          # BOOTSTRAP"
    if template.count(marker) != 1 or len(script.encode()) > 15500:
        raise ValueError("Invalid bootstrap template or EC2 user data too large")
    return template.replace(marker, textwrap.indent(script.rstrip(), " " * 10))


def aws(region, *args, env=None):
    cmd = ["aws", "--region", region, "--output", "json", "--no-cli-pager", *args]
    p = subprocess.run(cmd, capture_output=True, text=True, timeout=100, env=env)
    if p.returncode:
        raise RuntimeError(p.stderr.strip()[:800] or "AWS CLI request failed")
    return json.loads(p.stdout or "{}")


def identify(state):
    region, arn = state["region"], state["stack"]
    name = PREFIX + state["token"]
    if not re.fullmatch(r"[a-f0-9]{16}", state["token"]) or not re.fullmatch(
        rf"arn:aws:cloudformation:{re.escape(region)}:\d{{12}}:stack/{name}/[a-f0-9-]+", arn
    ):
        raise ValueError("Not a disposable AuthPass GUI stack ARN")
    stack = aws(region, "cloudformation", "describe-stacks", "--stack-name", arn)["Stacks"][0]
    tags = {t["Key"]: t["Value"] for t in stack.get("Tags", [])}
    if stack["StackId"] != arn or tags.get("Purpose") != PURPOSE or tags.get("Run") != state["token"]:
        raise ValueError("Wrong stack identity or ownership tags")
    return stack


def instance(state, stack):
    node = next(o["OutputValue"] for o in stack["Outputs"] if o["OutputKey"] == "Instance")
    vm = aws(state["region"], "ec2", "describe-instances", "--instance-ids", node)
    info = vm["Reservations"][0]["Instances"][0]
    tags = {t["Key"]: t["Value"] for t in info["Tags"]}
    if tags.get("aws:cloudformation:stack-id") != state["stack"] or tags.get("Run") != state["token"]:
        raise ValueError("Wrong instance owner")
    return info


class CommandsRole:
    """Sends commands with the role of commands-role.yml, if the account has it.

    Systems Manager refuses commands 12 hours after `aws login`, even though the
    sign-in is still valid. The role doesn't have that limit.
    """

    def __init__(self):
        self.env = None
        self.renew = 0

    def environment(self, state):
        if time.time() < self.renew:
            return self.env
        account = state["stack"].split(":")[4]
        try:
            keys = aws(state["region"], "sts", "assume-role", "--role-arn",
                       f"arn:aws:iam::{account}:role/{COMMANDS_ROLE}",
                       "--role-session-name", PREFIX + state["token"])["Credentials"]
        except RuntimeError as err:
            # AWS says the same about a missing role.
            if "AccessDenied" not in str(err):
                raise
            print("No role for commands, so they end 12 hours after the sign-in. See README.md.")
            self.env = None
        else:
            self.env = {k: v for k, v in os.environ.items()
                        if k not in ("AWS_PROFILE", "AWS_DEFAULT_PROFILE")}
            self.env.update(AWS_ACCESS_KEY_ID=keys["AccessKeyId"],
                            AWS_SECRET_ACCESS_KEY=keys["SecretAccessKey"],
                            AWS_SESSION_TOKEN=keys["SessionToken"])
        # The keys are valid for an hour.
        self.renew = time.time() + 45 * 60
        return self.env


commands_role = CommandsRole()


def command(state, node, script, timeout=90):
    region = state["region"]
    params = json.dumps({"commands": [script], "executionTimeout": [str(max(30, timeout))]})
    sent = aws(region, "ssm", "send-command", "--document-name", "AWS-RunPowerShellScript",
               "--instance-ids", node, "--parameters", params, "--timeout-seconds", "60",
               env=commands_role.environment(state))
    end = time.monotonic() + timeout + 30
    while time.monotonic() < end:
        time.sleep(3)
        try:
            r = aws(region, "ssm", "get-command-invocation", "--command-id",
                    sent["Command"]["CommandId"], "--instance-id", node,
                    env=commands_role.environment(state))
        except RuntimeError as err:
            if "InvocationDoesNotExist" in str(err):
                continue
            raise
        if r["Status"] == "Success":
            return r["StandardOutputContent"].strip()
        if r["Status"] not in ("Pending", "InProgress", "Delayed"):
            raise RuntimeError(f"SSM {r['Status']}: {r['StatusDetails']} {r['StandardErrorContent'][:700]}")
    raise TimeoutError("SSM command timed out")


READY = r"""
$ErrorActionPreference = 'Stop'
Set-Location C:\AuthPassLab
$phase = Get-Content phase
if (!(Test-Path cleared)) { Write-Output $phase; exit 0 }
$key = Get-Item 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
if ($key.GetValueNames() -contains 'DefaultPassword' -or $key.GetValue('AutoAdminLogon') -ne '0') {
    throw 'Auto-login settings still present'
}
$expiry = (Get-ScheduledTaskInfo AuthPassExpiry).NextRunTime
if (!$expiry -or $expiry -le (Get-Date)) { throw 'No shutdown timer' }
$desktop = Get-Process explorer -IncludeUserName -ErrorAction SilentlyContinue |
    Where-Object { $_.UserName -eq "$env:COMPUTERNAME\AuthPassTest" -and $_.SessionId -gt 0 }
if ($desktop) { "READY session=$($desktop[0].SessionId) expiry=$($expiry.ToUniversalTime().ToString('o'))" }
else { 'Waiting for interactive desktop' }
"""


def wait_ready(state):
    end = time.monotonic() + 1800
    last = None
    node = None
    while time.monotonic() < end:
        if not node:
            stack = identify(state)
            status = stack["StackStatus"]
            if status == "CREATE_COMPLETE":
                info = instance(state, stack)
                node = info["InstanceId"]
                print("Instance", node)
                disks = info["BlockDeviceMappings"]
                if len(disks) != 1 or not disks[0]["Ebs"]["DeleteOnTermination"]:
                    raise ValueError("Unexpected root disk configuration")
                group = aws(state["region"], "ec2", "describe-security-groups", "--group-ids",
                            info["SecurityGroups"][0]["GroupId"])["SecurityGroups"][0]
                if group["IpPermissions"]:
                    raise ValueError("Unexpected inbound network access")
            elif status != "CREATE_IN_PROGRESS":
                raise RuntimeError(status)
        if node:
            ssm = aws(state["region"], "ssm", "describe-instance-information",
                      "--filters", "Key=InstanceIds,Values=" + node)["InstanceInformationList"]
            status = "Waiting for Systems Manager"
            if ssm and ssm[0]["PingStatus"] == "Online":
                try:
                    status = command(state, node, READY, 35)
                except (RuntimeError, TimeoutError) as err:
                    # EC2Launch can still be starting or the machine restarting.
                    transient = ("invalidinstanceid", "timedout", "timed out", "cannot find path",
                                 "undeliverable", "ssm cancelled")
                    if not any(s in str(err).lower() for s in transient):
                        raise
                if status.startswith("FAILED"):
                    raise RuntimeError(status)
                if status.startswith("READY "):
                    print(status)
                    return
        if status != last:
            print(status)
            last = status
        time.sleep(15)
    raise TimeoutError("No verified desktop within 30 minutes")


def destroy(path):
    state = json.loads(path.read_text())
    stack = identify(state)
    if stack["StackStatus"] != "DELETE_COMPLETE":
        print("Deleting", state["stack"])
        aws(state["region"], "cloudformation", "delete-stack", "--stack-name", state["stack"])
        for _ in range(90):
            time.sleep(8)
            status = identify(state)["StackStatus"]
            if status == "DELETE_COMPLETE":
                break
            if status == "DELETE_FAILED":
                raise RuntimeError("Stack delete failed. Inspect CloudFormation events and retry destroy.")
        else:
            raise TimeoutError("Deletion not confirmed. Retain the state file and retry destroy.")
    print("DELETE_COMPLETE", state["stack"])
    path.unlink()


def create(args):
    region = args.region
    template = render(args.minutes)
    if args.render:
        print(template)
        return
    if not args.allow_desktop:
        raise ValueError("Review README.md and explicitly opt in with --allow-desktop")
    vpcs = aws(region, "ec2", "describe-vpcs", "--filters", "Name=is-default,Values=true")["Vpcs"]
    if len(vpcs) != 1:
        raise ValueError("Need one default VPC with public subnets")
    image = aws(region, "ssm", "get-parameter", "--name",
                "/aws/service/ami-windows-latest/Windows_Server-2025-English-Full-Base")["Parameter"]["Value"]
    token = secrets.token_hex(8)
    name = PREFIX + token
    print("Creating", name, region, image, "expiry in minutes", args.minutes)
    with args.state.open("x") as handle:
        try:
            result = aws(region, "cloudformation", "create-stack", "--stack-name", name,
                         "--capabilities", "CAPABILITY_IAM", "--on-failure", "DELETE",
                         "--timeout-in-minutes", "15", "--template-body", template,
                         "--parameters", f"ParameterKey=Vpc,ParameterValue={vpcs[0]['VpcId']}",
                         f"ParameterKey=Image,ParameterValue={image}",
                         "--tags", "Key=Purpose,Value=" + PURPOSE, "Key=Run,Value=" + token)
        except BaseException:
            print("Check CloudFormation for", name, "before retrying.")
            raise
        state = dict(region=region, token=token, stack=result["StackId"])
        json.dump(state, handle)
    print("Saved", args.state, state["stack"])
    try:
        wait_ready(state)
    except BaseException:
        print("Startup failed, removing this trial.")
        destroy(args.state)
        raise


def run_test(args):
    state = json.loads(args.state.read_text())
    node = instance(state, identify(state))["InstanceId"]
    if not command(state, node, READY).startswith("READY "):
        raise RuntimeError("Test desktop not ready")
    desktop.test(args, lambda script: command(state, node, script))


def run_once(args):
    # Validate scenarios and patch sizes before incurring any charges.
    desktop.prepare(args, "GUI" + "0" * 16)
    args.directory.mkdir(mode=0o700)
    args.state = args.directory / "stack.json"
    args.output = args.directory / "evidence"
    try:
        create(args)
        run_test(args)
    finally:
        if args.state.exists() and args.state.stat().st_size:
            destroy(args.state)


def interrupted(signum, _frame):
    raise SystemExit(128 + signum)


def main():
    signal.signal(signal.SIGTERM, interrupted)
    if signal.getsignal(signal.SIGHUP) != signal.SIG_IGN:
        signal.signal(signal.SIGHUP, interrupted)
    parser = argparse.ArgumentParser()
    actions = parser.add_subparsers(dest="action", required=True)
    launch = actions.add_parser("create")
    once = actions.add_parser("run")
    once.add_argument("directory", type=Path, help="new directory for state and test results")
    once.set_defaults(render=False)
    for action in (launch, once):
        action.add_argument("--region", default=os.environ.get("AWS_REGION", "eu-north-1"))
        action.add_argument("--minutes", type=int, default=120, choices=range(45, 241), metavar="45..240")
        action.add_argument("--allow-desktop", action="store_true", required=action is once,
                            help="permit single-use console auto-login")
    launch.add_argument("--render", action="store_true", help="print template without contacting AWS")
    run = actions.add_parser("test")
    run.add_argument("--reuse-build", help="previous GUI job ID on this VM, requires --revision")
    run.add_argument("--output", type=Path, required=True, help="new local artifact directory")
    desktop.options(run)
    desktop.options(once)
    for action in (launch, run, actions.add_parser("destroy")):
        action.add_argument("--state", required=True, type=Path)
    args = parser.parse_args()
    if args.action == "create":
        create(args)
    elif args.action == "destroy":
        destroy(args.state)
    elif args.action == "run":
        run_once(args)
    else:
        run_test(args)


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, ValueError, OSError, subprocess.SubprocessError) as err:
        sys.exit(str(err))
