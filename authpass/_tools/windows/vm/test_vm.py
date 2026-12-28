"""Offline checks. No AWS credentials, real accounts or network needed."""
import argparse
import base64
import gzip
import hashlib
import json
from pathlib import Path
import re
import tempfile
import unittest
from unittest.mock import patch

import desktop
import machine


class VmTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.state = {
            "region": "eu-north-1",
            "token": "1" * 16,
            "stack": "arn:aws:cloudformation:eu-north-1:123456789012:stack/AuthPass-GUI-" + "1" * 16 + "/abcd-1234",
        }
        self.path = self.root / "trial.json"
        self.path.write_text(json.dumps(self.state))
        self.args = argparse.Namespace(revision=None, patch=None, scenario=None,
                                      chrome=True, output=self.root / "out")

    def test_expiry_and_network(self):
        template = machine.render(82)
        self.assertIn("SecurityGroupIngress: []", template)
        self.assertIn("DeleteOnTermination: true", template)
        self.assertIn("InstanceInitiatedShutdownBehavior: terminate", template)
        self.assertIn("Encrypted: true", template)
        self.assertIn("AddMinutes(82)", template)
        self.assertIn("AuthPassClear", template)
        self.assertNotIn("@SHA@", template)
        self.assertNotIn("@ARCHIVE@", template)
        self.assertLess(template.index("AuthPassExpiry"), template.index("Installing Git"))

    def test_existing_state_is_not_overwritten(self):
        args = argparse.Namespace(region="eu-north-1", minutes=60, render=False,
                                  allow_desktop=True, state=self.path)
        with patch.object(machine, "aws", side_effect=[
            {"Vpcs": [{"VpcId": "vpc-1"}]}, {"Parameter": {"Value": "ami-1"}}
        ]) as aws:
            with self.assertRaises(FileExistsError):
                machine.create(args)
            self.assertEqual(aws.call_count, 2)
        self.assertEqual(json.loads(self.path.read_text()), self.state)

    def test_refuse_another_stack_or_missing_tags(self):
        with patch.object(machine, "aws") as aws:
            with self.assertRaises(ValueError):
                machine.identify(dict(self.state, stack="production"))
            aws.assert_not_called()
            aws.return_value = {"Stacks": [{"StackId": self.state["stack"], "Tags": []}]}
            with self.assertRaises(ValueError):
                machine.destroy(self.path)
            self.assertEqual(aws.call_count, 1)
        self.assertTrue(self.path.exists())

    @patch.object(machine, "aws")
    def test_create_requires_explicit_opt_in(self, aws):
        args = argparse.Namespace(minutes=60, region="eu-north-1", render=False,
                                  allow_desktop=False, state=self.path)
        with self.assertRaisesRegex(ValueError, "allow-desktop"):
            machine.create(args)
        aws.assert_not_called()

    @patch.object(machine, "aws")
    def test_no_commands_to_a_different_instance(self, aws):
        stack = {"Outputs": [{"OutputKey": "Instance", "OutputValue": "i-example"}]}
        tags = [{"Key": "Run", "Value": self.state["token"]},
                {"Key": "aws:cloudformation:stack-id", "Value": "another-stack"}]
        aws.return_value = {"Reservations": [{"Instances": [{"Tags": tags}]}]}
        with self.assertRaisesRegex(ValueError, "instance owner"):
            machine.instance(self.state, stack)
        aws.assert_called_once_with("eu-north-1", "ec2", "describe-instances",
                                    "--instance-ids", "i-example")

    @patch.dict(machine.os.environ, {"AWS_PROFILE": "tests"})
    @patch.object(machine.time, "sleep")
    @patch.object(machine.time, "time")
    @patch.object(machine, "aws")
    def test_commands_use_the_role_and_renew_it(self, aws, clock, _sleep):
        sent = []

        def reply(_region, _service, action, *args, env=None):
            if action == "assume-role":
                self.assertIsNone(env)
                self.assertIn("arn:aws:iam::123456789012:role/AuthPassTestMachineCommands", args)
                key = "key" + str(len(sent))
                return {"Credentials": {"AccessKeyId": key, "SecretAccessKey": "s", "SessionToken": "t"}}
            self.assertNotIn("AWS_PROFILE", env)
            sent.append((action, env["AWS_ACCESS_KEY_ID"]))
            return {"Command": {"CommandId": "1"}, "Status": "Success", "StandardOutputContent": "ok"}

        aws.side_effect = reply
        with patch.object(machine, "commands_role", machine.CommandsRole()):
            for now in (1000, 2000, 1000 + 46 * 60):
                clock.return_value = now
                self.assertEqual(machine.command(self.state, "i-example", "date"), "ok")
        self.assertEqual([key for _, key in sent], ["key0"] * 4 + ["key4"] * 2)

    @patch("builtins.print")
    @patch.object(machine, "aws")
    def test_commands_without_the_role(self, aws, _print):
        aws.side_effect = RuntimeError("An error occurred (AccessDenied) when calling AssumeRole")
        role = machine.CommandsRole()
        self.assertIsNone(role.environment(self.state))
        self.assertIsNone(role.environment(self.state))
        self.assertEqual(aws.call_count, 1)
        aws.side_effect = RuntimeError("Could not connect to the endpoint")
        with self.assertRaisesRegex(RuntimeError, "connect"):
            machine.CommandsRole().environment(self.state)

    @patch.object(machine, "wait_ready", side_effect=TimeoutError("no desktop"))
    @patch.object(machine, "destroy")
    @patch.object(machine, "aws")
    def test_cleanup_if_vm_never_becomes_ready(self, aws, destroy, _wait):
        args = argparse.Namespace(minutes=60, region="eu-north-1", render=False,
                                  allow_desktop=True, state=self.root / "failed.json")
        aws.side_effect = [{"Vpcs": [{"VpcId": "vpc-1"}]}, {"Parameter": {"Value": "ami-1"}},
                           {"StackId": self.state["stack"]}]
        with self.assertRaisesRegex(TimeoutError, "no desktop"):
            machine.create(args)
        destroy.assert_called_once_with(args.state)
        self.assertEqual(json.loads(args.state.read_text())["stack"], self.state["stack"])

    @patch.object(machine.time, "sleep")
    def test_deletion_must_be_confirmed(self, _sleep):
        current = {"StackStatus": "CREATE_COMPLETE"}
        with patch.object(machine, "identify", side_effect=[
            current, {"StackStatus": "DELETE_FAILED"}, current, {"StackStatus": "DELETE_COMPLETE"}
        ]), patch.object(machine, "aws") as aws:
            with self.assertRaises(RuntimeError):
                machine.destroy(self.path)
            self.assertTrue(self.path.exists())
            machine.destroy(self.path)
            self.assertFalse(self.path.exists())
            aws.assert_called_with("eu-north-1", "cloudformation", "delete-stack",
                                   "--stack-name", self.state["stack"])

    @patch.object(machine, "create")
    def test_invalid_revision_precedes_launch(self, create):
        self.args.directory = self.root / "trial"
        self.args.revision = "main"
        with self.assertRaises(ValueError):
            machine.run_once(self.args)
        create.assert_not_called()
        self.assertFalse(self.args.directory.exists())

    @patch.object(machine, "destroy")
    @patch.object(machine, "run_test", side_effect=RuntimeError("failed scenario"))
    @patch.object(machine, "create")
    def test_one_shot_cleans_up_on_test_failure(self, create, run, destroy):
        self.args.directory = self.root / "trial"
        create.side_effect = lambda args: args.state.write_text(json.dumps(self.state))
        with self.assertRaisesRegex(RuntimeError, "failed scenario"):
            machine.run_once(self.args)
        run.assert_called_once_with(self.args)
        destroy.assert_called_once_with(self.args.directory / "stack.json")
        # A retry cannot take over an existing directory.
        with self.assertRaises(FileExistsError):
            machine.run_once(self.args)
        self.assertEqual(create.call_count, 1)
        self.assertEqual(destroy.call_count, 1)

    def test_validate_sources(self):
        self.args.revision = "main; unexpected"
        with self.assertRaises(ValueError):
            desktop.prepare(self.args, "GUI123")
        self.args.revision = None
        self.args.patch = self.path
        with self.assertRaises(ValueError):
            desktop.prepare(self.args, "GUI123")

    def test_replay_is_limited_to_a_prior_build(self):
        self.args.revision = "a" * 40
        self.args.reuse_build = "../another-folder"
        with self.assertRaises(ValueError):
            desktop.prepare(self.args, "GUI123")
        self.args.reuse_build = "GUI" + "b" * 16
        dispatch, source = desktop.prepare(self.args, "GUI123")
        self.assertEqual(source, {"revision": self.args.revision, "reuse_build": self.args.reuse_build})
        data = re.search(r"FromBase64String\('(.+?)'\)", dispatch)[1]
        code = gzip.decompress(base64.b64decode(data)).decode()
        self.assertIn("rev-parse HEAD", code)
        self.assertIn("RootAt($x,$y)", code)
        self.assertNotIn("flutter build windows", code)
        self.args.patch = self.path
        with self.assertRaises(ValueError):
            desktop.prepare(self.args, "GUI123")

    def test_only_interactive_limited_task_runs_payload(self):
        self.args.revision = "f" * 40
        self.args.patch = self.path
        dispatch, source = desktop.prepare(self.args, "GUI123")
        self.assertEqual(source["patch_sha256"], hashlib.sha256(self.path.read_bytes()).hexdigest())
        self.assertIn("-LogonType Interactive -RunLevel Limited", dispatch)
        self.assertNotIn("git.exe", dispatch)
        data = re.search(r"FromBase64String\('(.+?)'\)", dispatch)[1]
        job = gzip.decompress(base64.b64decode(data)).decode()
        self.assertIn("Git-Checked apply --check", job)
        self.assertIn("$session -eq 0", job)
        self.assertIn("Capture selection", job)
        self.assertIn("AuthPass GUI clicked", job)

    def test_verify_multichunk_evidence_and_reject_corruption(self):
        content = b"abc" * 7100
        digest = hashlib.sha256(content).hexdigest()
        path = self.root / "example.png"

        def send(script):
            offset, length = map(int, re.search(r"ToBase64String\(\$b,(\d+),(\d+)\)", script).groups())
            return base64.b64encode(content[offset:offset+length]).decode()

        desktop.download(send, path, len(content), digest)
        self.assertEqual(path.read_bytes(), content)
        with self.assertRaises(ValueError):
            desktop.download(send, self.root / "broken.png", len(content), "0" * 64)
        self.assertFalse((self.root / "broken.png").exists())

    @patch.object(desktop.time, "sleep")
    def test_pass_requires_verified_evidence(self, _sleep):
        png = b"\x89PNG\r\n\x1a\n"
        valid = {"run.log": b"log", "onboarding.png": png, "selection.png": png, "chrome.png": png}
        for case, artifacts, error in [
            ("reserved", {"Result.json": b"{}"}, "Invalid artifact name"),
            ("missing-log", {"chrome.png": png}, "Missing run.log"),
            ("broken", {**valid, "chrome.png": b"broken"}, "Invalid screenshot"),
            ("valid", valid, None),
        ]:
            with self.subTest(case=case):
                self.args.output = self.root / case
                result = self.args.output / "result.json"
                files = sorted(artifacts.items(), key=lambda pair: len(pair[1]))
                manifest = [dict(name=name, size=len(data), sha=hashlib.sha256(data).hexdigest())
                            for name, data in files]
                replies = iter(["dispatched", "Running: PASS", "PASS", json.dumps(manifest)] +
                               [base64.b64encode(data).decode() for _, data in files])

                def command(script):
                    if "Get-ScheduledTask -TaskName" in script:
                        self.assertIn("'Running: ' +", script)
                    return next(replies)

                if error:
                    with self.assertRaisesRegex(ValueError, error):
                        desktop.test(self.args, command)
                    self.assertFalse(result.exists())
                else:
                    desktop.test(self.args, command)
                    self.assertEqual(json.loads(result.read_text())["status"], "PASS")

    @patch.object(desktop.time, "sleep")
    def test_failure_retains_run_log(self, _sleep):
        data = b"test failed"
        replies = iter(["dispatched", "Running", "FAIL",
                        json.dumps([dict(name="run.log", size=len(data),
                                         sha=hashlib.sha256(data).hexdigest())]),
                        base64.b64encode(data).decode()])
        with self.assertRaisesRegex(RuntimeError, "GUI test failed"):
            desktop.test(self.args, lambda _: next(replies))
        self.assertEqual((self.args.output / "run.log").read_bytes(), data)
        self.assertEqual(json.loads((self.args.output / "result.json").read_text())["status"], "FAIL")


if __name__ == "__main__":
    unittest.main()
