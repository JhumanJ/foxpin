"""Force quit a disposable debug process and verify its journal in a fresh launch."""

import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import time

root = Path(os.environ["FOXPIN_HOME"])
assert root.parent.parent == Path.cwd() / "build" and root.parent.name.startswith(".ui-check.")
binary = Path("build/development/Foxpin.app/Contents/MacOS/Foxpin")
fixture = root / "sessions/70c45c31-3ecd-49e1-9af0-b44e139783f8/captures/2.png"


def ready(home, mode):
    for manifest in (home / "recovery").glob("*/session.json"):
        take = json.loads(manifest.read_bytes())
        if [m["number"] for m in take["markers"]] != [1, 3] or len(take["actions"]) != 1:
            continue
        if mode == "speech" and take["transcript"] != "Première phrase.":
            continue
        pcm = manifest.parent.with_suffix(".pcm")
        if mode == "silent" or pcm.stat().st_size >= 420 * 16_000 * 4:
            return True
    return False


for scenario in ("record", "speech", "silent"):
    home = root.parent / scenario
    home.mkdir(mode=0o700)
    shutil.copyfile(fixture, home / "example.png")
    env = dict(os.environ, FOXPIN_HOME=str(home))
    args = [binary, "--recovery-check"]
    with subprocess.Popen([*args, scenario], env=env) as proc:
        try:
            deadline = time.monotonic() + 20
            while not ready(home, scenario):
                if proc.poll() is not None or time.monotonic() >= deadline:
                    raise RuntimeError(f"No durable checkpoint for {scenario}")
                time.sleep(0.03)
        finally:
            proc.kill()
        assert proc.wait(timeout=5) == -signal.SIGKILL
    for _ in range(2):
        subprocess.run([*args, "restore-" + scenario], env=env, check=True, timeout=20)
        assert not list((home / "recovery").iterdir())
