"""Send one interactive test and retrieve its evidence via SSM, without S3."""
import base64
from concurrent.futures import ThreadPoolExecutor
import gzip
import hashlib
import json
from pathlib import Path
import re
import secrets
import time

HERE = Path(__file__).resolve().parent


def options(parser):
    parser.add_argument("--revision", help="full public AuthPass commit SHA instead of portable 2385")
    parser.add_argument("--patch", type=Path, help="small reviewed git diff against --revision")
    parser.add_argument("--scenario", type=Path, help="trusted PowerShell test replacing the default smoke test")
    parser.add_argument("--chrome", action="store_true", help="also test a local page in headed Chrome")


def prepare(args, job):
    if args.revision and not re.fullmatch("[0-9a-f]{40}", args.revision):
        raise ValueError("Expected a complete lowercase commit SHA")
    if args.patch and not args.revision:
        raise ValueError("--patch requires --revision")
    patch = args.patch.read_bytes() if args.patch else b""
    scenario = (args.scenario or HERE / "smoke.ps1").read_text()
    steps = (HERE / "build.ps1").read_text() if args.revision else r"""
    $dir = "$work\portable"
    Expand-Archive -LiteralPath C:\AuthPassLab\portable.zip -DestinationPath $dir
    $exe = "$dir\App\AuthPass\authpass.exe"
"""
    previous = getattr(args, "reuse_build", None)
    if previous:
        if not re.fullmatch(r"GUI[0-9a-f]{16}", previous) or not args.revision or args.patch:
            raise ValueError("--reuse-build needs a valid job and its --revision, without --patch")
        steps = fr"""
    $source = "$env:USERPROFILE\{previous}"
    $head = & 'C:\Program Files\Git\cmd\git.exe' -C $source rev-parse HEAD
    if ($LASTEXITCODE -or $head -ne $revision) {{ throw 'Previous checkout mismatch' }}
    $dir = "$work\replay"
    New-Item -ItemType Directory -Path "$dir\runner" -Force | Out-Null
    Copy-Item "$source\authpass\build\windows\x64\runner\Debug" "$dir\runner" -Recurse
    $exe = "$dir\runner\Debug\authpass.exe"
    Write-Host "Replaying executable from {previous} with fresh app data"
"""
    code = "\n".join([
        f"$job = '{job}'", f"$revision = '{args.revision or ''}'",
        # Compressed before base64, or twice as much of it would remain.
        f"$diff = '{base64.b64encode(gzip.compress(patch)).decode() if patch else ''}'",
        (HERE / "run.ps1").read_text(),
        steps,
        "if (!(Test-Path $exe)) { throw 'Missing AuthPass executable' }",
        (HERE / "chrome.ps1").read_text() if args.chrome else "",
        "& {\n" + scenario + "\n}",
        r"""
    'PASS' | Set-Content "$out\status"
} catch {
    Write-Host "$($_.Exception.Message) at $($_.InvocationInfo.ScriptLineNumber)"
    'FAIL' | Set-Content "$out\status"
    exit 1
} finally {
    Stop-Transcript | Out-Null
}
"""])
    data = base64.b64encode(gzip.compress(code.encode("utf-8"))).decode()
    if len(data) > 55000:
        raise ValueError("Patch/scenario too large for this SSM runner. Use a public commit.")
    dispatch = (HERE / "dispatch.ps1").read_text().replace("@JOB@", job).replace("@DATA@", data)
    source = {"revision": args.revision}
    if previous:
        source["reuse_build"] = previous
    elif patch:
        source["patch_sha256"] = hashlib.sha256(patch).hexdigest()
    return dispatch, source


def download(send, path, size, digest):
    # GetCommandInvocation truncates stdout at 24,000 characters.
    if not 0 <= size <= 3_000_000 or not re.fullmatch(r"[a-zA-Z0-9_-]+\.(png|jpg|log|json)", path.name):
        raise ValueError(f"Unexpected artifact: {path.name}")

    def chunk(pos):
        data = send(fr"""
$b = [IO.File]::ReadAllBytes("$out\{path.name}")
[Convert]::ToBase64String($b,{pos},{min(16500, size-pos)})
""")
        return base64.b64decode(data, validate=True)

    with ThreadPoolExecutor(max_workers=3) as pool:
        buf = b"".join(pool.map(chunk, range(0, size, 16500)))
    if len(buf) != size or hashlib.sha256(buf).hexdigest() != digest.lower():
        raise ValueError(f"Corrupt artifact: {path.name}")
    path.write_bytes(buf)


def test(args, command):
    job = "GUI" + secrets.token_hex(8)
    script, source = prepare(args, job)
    args.output.mkdir(parents=True, exist_ok=False)
    print(job, args.revision or "portable 2385", args.output)
    print(command(script))
    preamble = fr"""
$ErrorActionPreference = 'Stop'
$out = 'C:\Users\AuthPassTest\AppData\Local\{job}\out'
"""
    end = time.monotonic() + 3000
    last = None
    while time.monotonic() < end:
        time.sleep(5)
        status = command(preamble + fr"""
$task = Get-ScheduledTask -TaskName '{job}'
if ($task.State -eq 'Running' -or $task.State -eq 'Queued') {{
    if (Test-Path "$out\phase") {{ 'Running: ' + (Get-Content "$out\phase" -Raw) }} else {{ 'Starting' }}
}} elseif (Test-Path "$out\status") {{ Get-Content "$out\status" }}
else {{ "ERROR: task exited without evidence, result=$((Get-ScheduledTaskInfo '{job}').LastTaskResult)" }}
""")
        if status != last:
            print(status)
            last = status
        if status.startswith("ERROR:"):
            raise RuntimeError(status)
        if status in ("PASS", "FAIL"):
            break
    else:
        raise TimeoutError("Test did not finish in 50 minutes")
    files = json.loads(command(preamble + r"""
$files = @(Get-ChildItem -LiteralPath $out -File | Where-Object Extension -in '.log','.png','.jpg','.json' |
    ForEach-Object { @{name=$_.Name; size=$_.Length; sha=(Get-FileHash -LiteralPath $_.FullName).Hash} })
ConvertTo-Json -Compress -InputObject $files
"""))
    if not files or len(files) > 20:
        raise ValueError("Missing or excessive artifacts")
    for item in sorted(files, key=lambda f: f["size"]):
        name = item["name"]
        if Path(name).name != name or name.lower() == "result.json":
            raise ValueError("Invalid artifact name")
        download(lambda s: command(preamble + s), args.output / name, item["size"], item["sha"])
        print(name, item["size"], item["sha"])
    # Only publish a passing result after verifying all required evidence.
    if status == "PASS":
        if not (args.output / "run.log").is_file():
            raise ValueError("Missing run.log")
        expected = [] if args.scenario else ["onboarding.png", "selection.png"]
        if args.chrome:
            expected.append("chrome.png")
        for name in expected:
            if not (args.output / name).read_bytes().startswith(b"\x89PNG\r\n\x1a\n"):
                raise ValueError(f"Invalid screenshot: {name}")
    (args.output / "result.json").write_text(json.dumps(
        dict(status=status, job=job, files=files, **source), indent=2))
    if status != "PASS":
        raise RuntimeError(f"GUI test failed. See {args.output}/run.log")
