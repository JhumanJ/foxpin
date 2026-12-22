"""Verify the bundled CLI via a symlink with ten synthetic configurations."""
from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile

binary, fixtures = (Path(arg).resolve() for arg in sys.argv[1:])
resources = binary.parents[1] / "Resources"
session = "22222222-2222-4222-8222-222222222222"
profile = dict(
    engine="gpt-transcribe", dictationLanguage="ja", metadataLanguage="pt-BR",
    glossary="", requireControl=False, undoKey="Z", navigation=False, imageMode="crop",
    keepAudio=True, retention=1, chrome=False, localSites=True,
    strict=False, origins=[], excludedDomains="", excludedApps="", hasSeenGuide=True,
)

with tempfile.TemporaryDirectory(prefix="Foxpin langues ") as tmp:
    home = Path(tmp)
    link = home / "foxpin"
    link.symlink_to(binary)
    shutil.copytree(fixtures / "sessions" / session, home / "sessions" / session)
    original = (home / "sessions" / session / "prompt.md").read_bytes()
    manifest = home / "sessions" / session / "session.json"
    archived = json.loads(manifest.read_bytes())
    now = datetime.now(timezone.utc)
    archived["createdAt"] = now.strftime("%Y-%m-%dT%H:%M:%SZ")
    manifest.write_text(json.dumps(archived))
    env = dict(os.environ, FOXPIN_HOME=str(home))
    env.pop("FOXPIN_LANGUAGE", None)
    outputs = set()
    footer_titles = set()
    filters = "Filtres combinables · `--components` sources · `--dom` structure · `--css` styles · `--ax` accessibilité"
    stable = {}

    def run(*args):
        return subprocess.check_output([link, *args], env=env)

    for language in ("fr", "en", "es", "de", "zh-Hans", "ja", "pt-BR", "it", "ko", "ru"):
        (home / "preferences.json").write_text(json.dumps(dict(profile, interfaceLanguage=language)))
        strings = plistlib.loads((resources / (language + ".lproj") / "Localizable.strings").read_bytes())
        footer_titles.add(strings["Contexte supplémentaire facultatif"])
        for flag in ("--components", "--dom", "--css", "--ax"):
            assert strings[filters].count(f"`{flag}`") == 1, (language, flag)
        help_text = run("--help").decode()
        outputs.add(help_text)
        batch = strings["inspect accepte plusieurs numéros (ex. 2 5) ou --all pour tous."]
        assert batch in help_text and "--all" in batch, language
        inspect_help = run("inspect", "--help").decode()
        assert batch in inspect_help
        assert strings["Combinez les filtres. Avec --json, plusieurs numéros ou --all renvoient un tableau."] in inspect_help
        assert "{numeroRepere}" in help_text and "foxpin inspect" in help_text
        assert strings["Aligné sur un mot"] in run("inspect", session, "2", "--dom").decode()
        assert strings["Aligné sur un mot"] in run("timeline", session).decode()
        assert run("show", session) == original
        for args in [("show", session), ("timeline", session), ("inspect", session, "3"),
                     ("inspect", session, "--all", "--css"), ("inspect", session, "4", "2", "--dom")]:
            payload = run(*args, "--json")
            assert json.loads(payload)
            assert payload == stable.setdefault(args, payload)
    assert len(outputs) == len(footer_titles) == 10
    # The CLI must stop exposing text, images and context before the app next runs.
    archived["createdAt"] = (now - timedelta(days=2)).strftime("%Y-%m-%dT%H:%M:%SZ")
    manifest.write_text(json.dumps(archived))
    for args in [("show", session), ("show", session, "--json"), ("timeline", session),
                 ("inspect", session, "2"), ("screenshot", session, "2")]:
        result = subprocess.run([link, *args], env=env, capture_output=True, timeout=10)
        assert result.returncode == 3 and not result.stdout, (args, result)
    assert manifest.exists()
    (home / "preferences.json").write_text(json.dumps(dict(profile, retention=3)))
    assert run("show", session) == original
    print("10 langues du CLI · aide, temps et pied d’export localisés · JSON et recopie identiques")
