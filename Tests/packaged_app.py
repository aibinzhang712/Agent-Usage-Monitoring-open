"""Relocate the distribution ZIP and exercise the bundled app without source/build paths.

Usage: python3 Tests/packaged_app.py dist/installers/Usage-Assistant-1.5.6-arm64.zip
Only isolated temporary state and session files are used; no account query is made.
"""
from pathlib import Path
import datetime
import json
import os
import plistlib
import subprocess
import sys
import tempfile
import time

archive = Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory(prefix="pulse-portable-") as folder:
    root = Path(folder)
    relocated = root / "Relocated app"
    relocated.mkdir()
    subprocess.run(["ditto", "-x", "-k", str(archive), str(relocated)], check=True)
    app = relocated / "用量助手.app"
    contents = app / "Contents"
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    assert info["CFBundleIdentifier"] == "com.codex.traffic-light-mxp"
    assert (contents / "Resources/AppIcon.icns").is_file()
    assert info["CFBundleDisplayName"] == "用量助手"
    artwork_notices = list(contents.rglob("CodexBar-artwork-LICENSE.txt"))
    assert len(artwork_notices) == 1 and "Copyright (c) 2026 Peter Steinberger" in artwork_notices[0].read_text()
    subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True)
    binary = contents / "MacOS" / info["CFBundleExecutable"]
    cli = contents / "Helpers/codex-light-mxp"
    dependencies = subprocess.check_output(["otool", "-L", str(binary)], text=True).splitlines()[1:]
    assert all(line.strip().startswith(("/usr/lib/", "/System/Library/")) for line in dependencies)
    logs = root / "sessions"
    logs.mkdir()
    state = root / "state.json"
    # GUI-style minimal environment: no compiler, build, account or custom CLI variables.
    env = {name: os.environ[name] for name in ["HOME", "USER", "LOGNAME", "TMPDIR"] if name in os.environ}
    env.update(PATH="/usr/bin:/bin:/usr/sbin:/sbin", CODEX_PULSE_SESSION_ROOT=str(logs),
               CODEX_TRAFFIC_LIGHT_STATE_PATH=str(state))
    with (root / "runtime.log").open("w") as output:
        process = subprocess.Popen([str(binary), "-trackCodexActivity", "YES", "-usageDisplayMode", "menuBar"], cwd=root, env=env, stdout=output, stderr=output)
        def wait_for(expected):
            deadline = time.monotonic() + 5
            while time.monotonic() < deadline:
                assert process.poll() is None, ("app exited", (root / "runtime.log").read_text())
                try:
                    if json.loads(state.read_text())["aggregate_state"] == expected:
                        return
                except (FileNotFoundError, json.JSONDecodeError):
                    pass
                time.sleep(0.05)
            raise AssertionError(f"Did not reach {expected}")
        def emit(payload):
            record = {"timestamp": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                      "type": "event_msg", "payload": payload}
            with (logs / "packaged-test.jsonl").open("a") as stream:
                stream.write(json.dumps(record) + "\n")
        try:
            time.sleep(0.3)
            emit({"type": "task_started"})
            wait_for("working")
            emit({"type": "task_complete"})
            wait_for("done")
            subprocess.run([str(cli), "quit"], env=env, cwd=root, check=True, stdout=subprocess.DEVNULL)
            assert process.wait(timeout=5) == 0
            # The activity toggle must disable the actual watcher, not just hide its badge.
            process = subprocess.Popen([str(binary), "-trackCodexActivity", "NO", "-usageDisplayMode", "menuBar"],
                                       cwd=root, env=env, stdout=output, stderr=output)
            time.sleep(0.5)
            baseline = state.read_bytes()
            emit({"type": "task_started"})
            time.sleep(1.3)
            assert process.poll() is None
            assert state.read_bytes() == baseline, "disabled activity still reconciled task logs"
            subprocess.run([str(cli), "quit"], env=env, cwd=root, check=True, stdout=subprocess.DEVNULL)
            assert process.wait(timeout=5) == 0
        finally:
            if process.poll() is None:
                process.terminate()
                process.wait(timeout=5)
            # A GUI binary can register itself even from an isolated temp folder.
            # Remove that registration before the temporary bundle disappears.
            subprocess.run([
                "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister",
                "-u", str(app)
            ], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    print("PASS relocated signed bundle, bundled resources/icon/helpers, system-only dependencies, isolated launch, activity on/off, working/done/quit")
