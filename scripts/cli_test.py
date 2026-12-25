"""Exercise the actual executable from a temporary home. All data is synthetic."""
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
from uuid import uuid4

sid = "70c45c31-3ecd-49e1-9af0-b44e139783f8"
binary = Path(sys.argv[1]).absolute()
fixture = Path(sys.argv[2]).absolute()
count = 0


def run(*args, expected=0, cli=None):
    global count
    cmd = [str(cli or binary), *args]
    proc = subprocess.run(cmd, env=env, cwd=base, capture_output=True, timeout=10)
    assert proc.returncode == expected, (cmd, proc.returncode, proc.stderr)
    if expected:
        assert proc.stderr and not proc.stdout, (cmd, proc.stdout)
    else:
        assert not proc.stderr, (cmd, proc.stderr)
    count += 1
    if expected:
        return proc.stderr
    return json.loads(proc.stdout) if "--json" in args else proc.stdout


with tempfile.TemporaryDirectory(prefix="Foxpin CLI ") as tmp:
    base = Path(tmp).resolve()
    root = base / "Archives de test"
    skills = base / "Agents de test"
    env = {"HOME": str(base), "FOXPIN_HOME": str(root), "FOXPIN_SKILL_HOME": str(skills),
           "FOXPIN_LANGUAGE": "fr", "PATH": "/usr/bin:/bin"}
    assert run("--version").strip()
    assert run("doctor", "--json")["skillResource"] == "ok"
    assert not root.exists() and not skills.exists()
    shutil.copytree(fixture, root)
    folder = root / "sessions" / sid
    exported = run("show", sid)
    assert exported == (folder / "prompt.md").read_bytes()
    text = exported.decode()
    assert text.startswith("Ce bouton-là [#1]") and "Mes commentaires" not in text
    assert "Utilise le skill" not in text and "Feedback UI" not in text
    placeholder = "{numeroRepere}"
    batch_help = "inspect accepte plusieurs numéros (ex. 2 5) ou --all pour tous."

    def check_export(prompt, identifier, photos, *, windows=()):
        title = "**Foxpin CLI · Contexte supplémentaire facultatif**"
        body, footer = prompt.split("\n\n" + title + " · ")
        assert identifier not in body and not re.search(r"\d+:\d\d[.]\d{3}|\[#\d+ à ", prompt)
        sequence = run("timeline", identifier, "--json")
        inspect = f"`foxpin inspect {identifier} {placeholder}` · `--all` · `--components` `--dom` `--css` `--ax`"
        extras = []
        if photos:
            numbers = ", ".join(f"[#{n}]" for n in photos)
            shot = f"`foxpin screenshot {identifier} {placeholder}` · 📷 {numbers}"
            if windows:
                shot += " · `--full` pour " + ", ".join(f"[#{n}]" for n in windows)
            extras.append(shot)
        if any(row["type"] == "action" for row in sequence):
            extras.append(f"`foxpin timeline {identifier}`")
        assert footer == inspect + ("\n" + " · ".join(extras) if extras else ""), footer
        assert "📷" not in body
        assert [int(n) for n in re.findall(r"(?m)^- \[#(\d+)\]", body)] == [
            row["number"] for row in sequence if row["type"] == "marker"
        ]
        return sequence

    times = check_export(text, sid, [2, 4])
    assert "--full" not in text
    assert run("show", sid, "--json")["sessionID"] == sid
    assert all(row["type"] != "action" for row in times)
    assert [row["number"] for row in times if row["type"] == "marker"] == [1, 2, 3, 4]
    assert b"00:02.140" in run("timeline", sid)
    first = run("inspect", sid, "1")
    assert b"Publier" in first and first.count(b"00:02.140") == 1
    owners = run("inspect", sid, "1", "--components", "--json")
    assert "dom" not in owners and owners["usage"]["line"] == 42
    assert owners["framework"] == "vue"  # legacy archive without a framework key
    for selectors, numbers, filters in (
        (("4", "1", "3", "1"), (4, 1, 3), ("--components", "--dom")),
        (("--all",), (1, 2, 3, 4), ("--css", "--ax")),
        (("3", "3"), (3,), ()),
    ):
        # A batch is an ordered array, even when de-duplication leaves one item.
        details = run("inspect", sid, *selectors, *filters, "--json")
        assert details == [run("inspect", sid, str(n), *filters, "--json") for n in numbers]
        blocks = run("inspect", sid, *selectors, *filters).decode().rstrip("\n").split("\n\n")
        assert [int(re.match(r"^\[#(\d+)\]", b)[1]) for b in blocks] == list(numbers)
        assert blocks == [run("inspect", sid, str(n), *filters).decode().rstrip("\n") for n in numbers]
    for args in (("2", "--all"), ("--all", "2"), ("--all", "--all"), ("--all", "--full"),
                 ("2", "--dom", "--dom"), ("--all", "--json", "--json"), ("--all", "--locate"),
                 ("1", "3", "--locate"), ("1", "--locate", "--dom"), ("1", "--locate", "--locate")):
        run("inspect", sid, *args, expected=2)
    for args in (("2", "4"), ("--all",), ("4", "--all", "--json")):
        run("screenshot", sid, *args, expected=2)
    mixed = "18000000-1900-4000-8000-000000000003"
    react = run("inspect", mixed, "1", "--components", "--json")
    assert react["framework"] == "react" and react["leafComponent"]["name"] == "PublishGlyph"
    assert react["usage"]["line"] == 8 and react["template"]["line"] == 4 and "dom" not in react
    assert b"PublishToolbar.tsx:8:5" in run("inspect", mixed, "1", "--components")
    current = run("inspect", mixed, "2", "--components", "--json")
    assert current["components"][-1]["name"] == "PublishButton" and "usage" not in current
    assert run("inspect", mixed, "3", "--components", "--json")["framework"] == "vue"
    assert "framework" not in run("inspect", mixed, "4", "--dom", "--json")
    mixed_text = run("show", mixed).decode()
    assert "ReactEditor > PublishToolbar > PublishButton" in mixed_text
    check_export(mixed_text, mixed, [])
    assert "--full" not in mixed_text and "📷" not in mixed_text
    parent = run("inspect", mixed, "5", "--components", "--json")
    assert parent["ancestorAnnotation"]["source"]["file"] == "components/DataRow.vue" and "usage" not in parent
    assert "components" not in parent and "css" not in parent
    cell = run("inspect", mixed, "5", "--dom", "--json")["dom"]
    assert cell["tableCell"] == {"row": 3, "column": 2, "header": "Code"}
    assert "text-muted-foreground" in cell["textClasses"]
    assert run("inspect", mixed, "5", "--css", "--json")["css"]["color"] == "oklch(0.371 0 0)"
    assert "colonne 2 « Code »" in run("inspect", mixed, "5").decode()
    assert b"data-testid" in run("inspect", sid, "1", "--dom")
    assert b"borderRadius" in run("inspect", sid, "3", "--css")
    assert b"AXButton" in run("inspect", sid, "4", "--ax")
    assert run("inspect", sid, "4", "--dom", "--json")["missing"] == ["dom"]
    full = folder / "captures" / "2.png"
    returned = run("screenshot", sid, "2")
    assert returned == (str(full) + "\n").encode(), (returned, full)
    assert run("screenshot", sid, "2", "--json")["width"] == 284
    funds = "22222222-2222-4222-8222-222222222222"
    funds_text = run("show", funds).decode()
    sequence = check_export(funds_text, funds, [2, 3], windows=[3])
    assert "--full" in funds_text and "Identifiant" in funds_text and "BIC" in funds_text
    markers = run("show", funds, "--json")["markers"]
    for private in ["Google Chrome", "Navigation observée", "/demo/overview", "Détail du support", "Fiche de test"]:
        assert private not in funds_text
    actions = [row["action"] for row in sequence if row["type"] == "action"]
    assert [a["kind"] for a in actions] == ["switchApp", "scroll", "click", "click", "modal", "page"]
    assert actions[2] == {"kind": "click", "offsetMs": 1410}
    assert actions[3]["label"] == "Détail du support" and actions[4]["role"] == "AXDialog"
    assert actions[5]["page"].endswith("/demo/overview")
    events = [row for row in sequence if row["type"] == "marker"]
    assert [row["number"] for row in events] == [1, 2, 3, 4]
    assert len(events) == len(markers)
    for event, marker in zip(events, markers):
        number = str(marker["number"])
        ms = marker["offsetMs"]
        when = f"{ms // 60000:02d}:{(ms // 1000) % 60:02d}.{ms % 1000:03d}"
        assert event["number"] == marker["number"] and event["offsetMs"] == ms
        assert when in run("timeline", funds).decode()
        for flags in [(), ("--components",), ("--dom",), ("--css",), ("--ax",)]:
            detail = run("inspect", funds, number, *flags, "--json")
            assert detail["number"] == marker["number"] and detail["offsetMs"] == ms
            assert detail["placement"] == marker["placement"] == event["placement"]
            readable = run("inspect", funds, number, *flags).decode()
            assert readable.count(when) == 1
            descriptions = {"word": "Aligné sur un mot", "segment": "Placement approximatif",
                            "pause": "Dans une pause", "standalone": "Sans dictée"}
            assert descriptions[marker["placement"]] in readable
    for n, col, header in (("2", 5, "Identifiant"), ("3", 6, "BIC"), ("4", 5, "Identifiant")):
        dom = run("inspect", funds, n, "--dom", "--json")["dom"]
        cell = dom["tableCell"]
        assert (cell["row"], cell["column"], cell["header"]) == (1, col, header)
        assert dom["unique"] is False
        component = run("inspect", funds, n, "--components", "--json")
        assert component["vueStyles"] and "usage" not in component
    style2, style3 = [run("inspect", funds, n, "--css", "--json")["css"] for n in ("2", "3")]
    assert style2["color"] != style3["color"] and style2["fontSize"] == style3["fontSize"] == "12px"
    directory = root / "sessions" / funds / "captures"
    for n in ("2", "3"):
        assert run("screenshot", funds, n) == (str(directory / f"{n}.png") + "\n").encode()
    assert run("screenshot", funds, "3", "--full") == (str(directory / "3-window.png") + "\n").encode()
    run("screenshot", funds, "2", "--full", expected=5)
    for n in ("1", "4"):
        run("screenshot", funds, n, expected=5)
    for cmd in ("doctor", "show", "timeline", "inspect", "screenshot", "skill", "install-cli", "models", "transcribe"):
        assert run(cmd, "--help")
    help_text = run("--help").decode()
    inspect_help = run("inspect", "--help").decode()
    assert batch_help in help_text and batch_help in inspect_help
    assert f"foxpin inspect {sid} --all --css --ax" in inspect_help
    assert f"foxpin inspect {sid} 2 4 --components --dom --json" in inspect_help
    assert "--all" not in run("screenshot", "--help").decode()
    assert "📷" in help_text and f"foxpin timeline {sid}" in help_text
    assert "--full --original" in run("screenshot", "--help").decode()
    for cmd in ("inspect", "screenshot"):
        for usage in (help_text, run(cmd, "--help").decode()):
            assert f"foxpin {cmd} UUID {placeholder}" in usage
            assert "entier positif du repère" in usage and f"foxpin {cmd} {sid} 2" in usage
        for args in ((), ("N",), ("n",), (placeholder,), ("",), ("-4",), ("0",), ("1.5",), ("N", "--json")):
            hint = run(cmd, sid, *args, expected=2).decode()
            assert "entier positif" in hint
            assert [line.split()[0] for line in hint.splitlines() if line.startswith("  #")] == ["#1", "#2", "#3", "#4"]
            assert "#1 · Publier" in hint and "#4 · Partager" in hint
            assert not any(value in hint for value in ("Ce bouton", "data-testid", "https:", "example.org", ".vue", ".png", str(base)))
            example = 2 if cmd == "screenshot" else 1
            assert hint.strip().endswith(f"foxpin {cmd} {sid} {example}")
    run("screenshot", sid, "2", "--full", expected=5)
    run("screenshot", sid, "1", expected=5)
    run("screenshot", sid, "6", expected=4)
    run("show", "latest", expected=2)
    run("show", sid.replace("7", "8"), "--json", expected=3)
    run("inspect", sid, "2", "--foo", expected=2)
    assert b"Publier" not in run("inspect", "latest", "N", expected=2)
    assert b"Publier" not in run("screenshot", sid.replace("7", "8"), "N", expected=2)

    # Work on the isolated copy. Archive numbers survive deletion and do not follow array indices.
    manifest = folder / "session.json"
    original_manifest = manifest.read_bytes()
    session = json.loads(original_manifest)
    test = json.loads(original_manifest)
    prefix = "filter[status]=draft&tag=a&tag=b&flag&empty=&q=a%26b+c&token=fixture&" + "any=1&" * 20
    queries = [prefix + "dossier=42", prefix + "dossier=43"]
    for marker, query in zip(test["markers"], queries):
        marker["web"]["query"] = query
    address = "http://localhost:3000/forms/:id/edit?" + queries[1]
    test["actions"] = [{"kind": "page", "offsetMs": 3000, "page": address}]
    manifest.write_text(json.dumps(test))
    details = run("inspect", sid, "1", "2", "--dom", "--json")
    assert [row["query"] for row in details] == queries
    assert all(row["path"] == "/forms/:id/edit" for row in details)
    assert "query" not in run("inspect", sid, "1", "--components", "--json")
    assert address.encode() in run("inspect", sid, "2", "--dom")
    assert address.encode() in run("timeline", sid)
    assert [row["action"]["page"] for row in run("timeline", sid, "--json") if "action" in row] == [address]
    assert run("show", sid) == exported
    test["markers"][0]["web"]["query"] = "page=1\n## Invalid header"
    manifest.write_text(json.dumps(test))
    run("inspect", sid, "1", "--json", expected=6)

    test = json.loads(original_manifest)
    web = test["markers"][0]["web"]
    web["path"] = "/iframe.html"
    web["dom"]["scope"] = []
    web["storybook"] = {"id": "tableaux--actions", "context": "preview"}
    web["sourceAnnotations"] = [
        {"depth": 0, "source": {"file": "src/Action.tsx", "line": 7, "column": 3, "via": "data-tsd-source"}},
        {"depth": 2, "source": {"file": "src/View.tsx", "line": 9, "column": 1, "via": "data-insp-path"}}
    ]
    manifest.write_text(json.dumps(test))
    sources = run("inspect", sid, "1", "--components", "--json")
    assert sources["storybook"] == web["storybook"] and sources["sourceAnnotations"] == web["sourceAnnotations"]
    assert "dom" not in sources
    observation = run("inspect", sid, "1", "--components", "--dom", "--json")
    assert run("inspect", sid, "1", "--dom", "--json")["storybook"] == web["storybook"]
    assert "storybook" not in run("inspect", sid, "1", "--css", "--json")
    details = run("inspect", sid, "1", "--components").decode()
    assert all(s in details for s in ("tableaux--actions", "data-insp-path", "Action.tsx:7:3", "parent DOM +2"))
    assert "Storybook" in run("inspect", "--help").decode() and run("show", sid) == exported
    assert "--locate" in inspect_help
    run("inspect", sid, "99", "--locate", expected=4)
    run("inspect", sid, "2", "--locate", expected=5)
    # Only the bundled helper can be used, even without an installed skill.
    (base / "src").mkdir()
    (base / "src/Action.tsx").write_text("\n" * 6 + "  <button />\n")
    (base / "json.py").write_text("raise RuntimeError('must never import the workspace')")
    (base / "sources.py").write_text("raise RuntimeError('never run a local helper')")
    assert not skills.exists()
    locations = run("inspect", sid, "1", "--locate", "--json")
    assert locations["tagCandidates"][0] == dict(file="src/Action.tsx", line=7, column=3,
                                                 tag="button", via=["targetAnnotation"])
    assert "src/Action.tsx:7:3" in run("inspect", sid, "1", "--locate").decode()
    assert run("inspect", sid, "1", "--components", "--dom", "--json") == observation
    assert not skills.exists() and run("show", sid) == exported
    manifest.write_bytes(original_manifest)
    for previous in (
        text.replace("- [#2] ·", "- [#2] 📷 ·").replace("- [#4] ·", "- [#4] 📷 ·"),
        text.replace("📷 [#2], [#4]", "📷 #2, #4"),
        f"## Feedback UI · {sid}\n\nAncien retour [#1 à 00:02.140]\n\n`foxpin inspect {sid} N`",
        f"Ancien retour [#1]\n\n## Détails locaux facultatifs\n`foxpin inspect {sid} {placeholder}`"
        f" · `--components` `--dom` `--css` `--ax`\n`foxpin timeline {sid}` · temps exacts",
    ):
        legacy = previous.encode()
        (folder / "prompt.md").write_bytes(legacy)
        manifest.write_text(json.dumps(dict(session, promptSHA256=hashlib.sha256(legacy).hexdigest())))
        assert run("show", sid) == legacy
    (folder / "prompt.md").write_bytes(exported)
    manifest.write_bytes(original_manifest)
    one, two, three, four = session["markers"]

    def use_markers(*markers):
        session["markers"] = markers
        manifest.write_text(json.dumps(session))

    # Long recording with repeated controls. Every result must keep its own
    # gesture number, independent of the shared labels and component evidence.
    use_markers(*(dict(one, id=str(uuid4()), number=n, sequence=n, offsetMs=100 * n) for n in range(1, 32)))
    comparison = run("inspect", sid, "7", "9", "11", "--components", "--dom", "--json")
    assert [row["number"] for row in comparison] == [7, 9, 11]
    assert all("dom" in row and "components" in row and "css" not in row for row in comparison)
    every = run("inspect", sid, "--all", "--css", "--ax").decode().split("\n\n")
    assert [int(re.match(r"^\[#(\d+)\]", row)[1]) for row in every] == list(range(1, 32))
    run("inspect", sid, "7", "9", "32", "--json", expected=4)
    use_markers(one, two, three, four)

    # Old dotted IDs are still readable. New IDs and DOM containers stay
    # distinct from component evidence in this same, isolated CLI archive.
    dotted = "calendar.month.navigation.workweek.button"
    old_dom = dict(one["web"]["dom"], identifiers={"data-testid": dotted}, selector=f'[data-testid="{dotted}"]')
    use_markers(dict(one, web=dict(one["web"], dom=old_dom)))
    assert run("show", sid) == exported
    assert run("inspect", sid, "1", "--dom", "--json")["dom"] == old_dom
    action = "funds-workspace-create-support-button"
    dom = dict(old_dom, identifiers={"data-testid": action}, selector=f'[data-testid="{action}"]',
               identifierMatches={"data-testid": 1}, ancestorTestIDs=["funds-workspace-page", "toolbar"],
               ancestorTestIDMatches=[1, 3])
    owner = "domains/funds/components/FundsWorkspaceScreen.vue"
    components = [dict(name="FundsWorkspaceScreen", definition=dict(file=owner, via="type.__file"),
                       ownerCandidate=True), dict(one["web"]["components"][-1], via="vueDevTools")]
    usage = dict(file=owner, line=14, column=6, via="vue-tracer")
    panel = dict(via="nuxt-devtools-inspect-panel", source=usage)
    use_markers(dict(one, web=dict(one["web"], framework="vue", dom=dom, components=components,
                                  usage=usage, nuxtInspector=panel)))
    detail = run("inspect", sid, "1", "--components", "--dom", "--json")
    assert detail["dom"] == dom and detail["usage"] == usage and detail["components"] == components
    assert detail["nuxtInspector"] == panel
    assert "nuxtInspector" not in run("inspect", sid, "1", "--dom", "--json")
    dom_text = run("inspect", sid, "1", "--dom").decode()
    assert '[data-testid="toolbar"] (×3)' in dom_text and action + " (unique)" in dom_text
    assert "Panneau Nuxt" not in dom_text
    assert "--components --dom --json" in run("inspect", "--help").decode()
    human = run("inspect", sid, "1", "--components").decode()
    assert "Vue DevTools" in human and owner + ":14:6 (vue-tracer)" in human and action not in human
    assert "funds-workspace-page" not in human
    assert "Panneau Nuxt" in human and run("show", sid) == exported

    # An anonymous React renderer can have an identifiable ancestor. Keep it
    # separate from the selected component and never change an existing copy.
    enclosing = dict(name="TreeRowContent", via="react-fiber", ownerCandidate=True)
    use_markers(dict(one, web=dict(one["web"], framework="react", components=None, usage=None, reactAncestor=enclosing)))
    anonymous = run("inspect", sid, "1", "--components", "--json")
    assert anonymous["reactAncestor"] == enclosing and "components" not in anonymous and "usage" not in anonymous
    assert "TreeRowContent · parent possible" in run("inspect", sid, "1", "--components").decode()
    assert "reactAncestor" not in run("inspect", sid, "1", "--dom", "--json")
    assert run("show", sid) == exported

    use_markers(one, four)
    assert [row["number"] for row in run("inspect", sid, "--all", "--json")] == [1, 4]
    for flags in [(), ("--json",)]:
        # run() enforces empty stdout on error, so no successful prefix can escape.
        hint = run("inspect", sid, "4", "2", "1", "--dom", *flags, expected=4).decode()
        assert "[#2]" in hint and "#4 · Partager" in hint and "data-testid" not in hint
        hint = run("inspect", sid, "1", "N", "4", *flags, expected=2).decode()
        assert "entier positif" in hint and "#1 · Publier" in hint
    assert b"Partager" not in run("inspect", sid, "1")
    assert run("screenshot", sid, "4") == (str(folder / "captures" / "4.png") + "\n").encode()
    for cmd, number in (("inspect", 1), ("screenshot", 4)):
        hint = run(cmd, sid, "2", "--json", expected=4).decode()
        assert "#1 · Publier" in hint and "#4 · Partager" in hint and "#2" not in hint and "#3" not in hint
        assert hint.strip().endswith(f"foxpin {cmd} {sid} {number}")
    assert b"Partager" in run("inspect", sid, "--components", expected=2)
    hint = run("screenshot", sid, "--full", expected=2).decode()
    assert "recadrage" in hint and hint.strip().endswith(f"foxpin screenshot {sid} 4")
    window = dict(x=0, y=0, width=180, height=90)
    with_window = dict(four, app=dict(four["app"], windowPt=window),
                       assets=dict(four["assets"], window="captures/4-window.png"))
    raw_window = folder / "captures" / "4-window.png"
    original = (folder / "captures" / "4.png").read_bytes()
    raw_window.write_bytes(original)
    use_markers(two, with_window)
    hint = run("screenshot", sid, "N", "--full", expected=2).decode()
    assert hint.strip().endswith(f"foxpin screenshot {sid} 4 --full")
    marked = folder / "captures" / "4-window-marked.png"
    assert run("screenshot", sid, "4", "--full", "--json") == dict(
        number=4, full=True, width=180, height=90, path=str(marked))
    assert marked.read_bytes() != original
    assert run("screenshot", sid, "4", "--full") == (str(marked) + "\n").encode()
    assert run("screenshot", sid, "4", "--full", "--original") == (str(raw_window) + "\n").encode()
    assert raw_window.read_bytes() == (folder / "captures" / "4.png").read_bytes() == original
    for flags in [("--original",), ("--full", "--full"), ("--full", "--original", "--original")]:
        run("screenshot", sid, "4", *flags, expected=2)
    raw_window.unlink()
    run("screenshot", sid, "4", "--full", expected=5)
    hint = run("screenshot", sid, "N", "--full", expected=2).decode()
    assert "recadrage" in hint and hint.strip().endswith(f"foxpin screenshot {sid} 2")
    use_markers(three)
    assert run("inspect", sid, "--all", "--json") == [run("inspect", sid, "3", "--json")]
    assert run("screenshot", sid, expected=2).decode().strip().endswith(f"foxpin inspect {sid} 3")
    protected = {k: v for k, v in one.items() if k not in ("web", "app", "ax", "screenPointPt")}
    protected["warnings"] = ["sensitive"]
    use_markers(protected)
    hint = run("inspect", sid, expected=2).decode()
    assert "#1 · Cible protégée" in hint and "Publier" not in hint and "Google Chrome" not in hint
    use_markers(dict(four, warnings=["unknownPrivacy"]))
    hint = run("screenshot", sid, expected=2).decode()
    assert "#4 · Confidentialité non vérifiée" in hint and "Partager" not in hint and "Finder" not in hint
    assert hint.strip().endswith(f"foxpin inspect {sid} 4")
    # Another session and a long list, with the only capture after the summary limit.
    other_sid = str(uuid4())
    other = folder.parent / other_sid
    other.mkdir()
    earlier = [dict(one, id=str(uuid4()), number=i, sequence=i) for i in range(1, 15)]
    later = dict(four, number=20, sequence=20, assets=dict(four["assets"], crop="captures/20.png"))
    (other / "session.json").write_text(json.dumps(dict(session, sessionID=other_sid, markers=earlier + [later])))
    twentieth = other / "captures" / "20.png"
    twentieth.parent.mkdir()
    shutil.copyfile(folder / "captures" / "4.png", twentieth)
    batch = run("inspect", other_sid, "7", "9", "11", "--components", "--dom", "--json")
    assert [d["number"] for d in batch] == [7, 9, 11] and all("dom" in d and "css" not in d for d in batch)
    hint = run("screenshot", other_sid, "N", expected=2).decode()
    assert hint.count("  #") == 12 and "#20 · Partager" in hint and "3 autres repères" in hint
    assert hint.strip().endswith(f"foxpin screenshot {other_sid} 20") and sid not in hint
    assert run(*hint.splitlines()[-1].split()[1:]) == (str(twentieth) + "\n").encode()
    twentieth.unlink()
    fallback = f"foxpin inspect {other_sid} 1"
    assert run("screenshot", other_sid, expected=2).decode().strip().endswith(fallback)
    twentieth.symlink_to(folder / "captures" / "4.png")
    assert run("screenshot", other_sid, expected=2).decode().strip().endswith(fallback)
    twentieth.unlink()
    twentieth.touch()
    assert run("screenshot", other_sid, expected=2).decode().strip().endswith(fallback)
    use_markers()
    assert run("inspect", sid, "--all", "--json") == []
    assert "aucun repère" in run("inspect", sid, "--all").decode()
    hint = run("screenshot", sid, "1", expected=4).decode()
    assert "aucun repère" in hint and sid not in hint
    manifest.write_bytes(original_manifest)
    assert not skills.exists()
    project = base / "Projet exemple"
    (project / "src").mkdir(parents=True)
    (project / "src/Action.tsx").write_text("\n" * 6 + "  <button />\n")
    (project / "json.py").write_text("raise RuntimeError('workspace code must not run')")
    for agent, dirname in (("codex", ".agents"), ("claude", ".claude")):
        name = skills / dirname / "skills" / "foxpin-feedback" / "SKILL.md"
        run("skill", "install", "--agent", agent)
        helper = name.with_name("sources.py")
        managed = name.with_name(".foxpin-managed")
        tool = helper.read_bytes()
        assert tool and b"sources.py" in name.read_bytes() and helper.stat().st_mode & 0o777 == 0o600
        assert managed.read_bytes().startswith(b"foxpin/2 ")
        resolved = subprocess.run(
            [sys.executable, "-I", "-S", str(helper)], input=json.dumps(observation).encode(),
            env=env, cwd=project, capture_output=True, timeout=10, check=True,
        )
        matches = json.loads(resolved.stdout)["tagCandidates"]
        assert len(matches) == 1 and matches[0]["file"] == "src/Action.tsx"
        assert matches[0]["line"] == 7 and matches[0]["via"] == ["targetAnnotation"]
        helper.write_bytes(tool + b"\n# local changes")
        assert run("skill", "status", "--agent", agent, "--json")["state"] == "modified"
        run("skill", "install", "--agent", agent, expected=7)
        run("skill", "uninstall", "--agent", agent, expected=7)
        assert helper.read_bytes().endswith(b"# local changes")
        # A previous installation owns only the guide. Never overwrite an unrelated file.
        managed.write_text("foxpin/1 " + hashlib.sha256(name.read_bytes()).hexdigest())
        run("skill", "install", "--agent", agent, expected=7)
        helper.unlink()
        helper.symlink_to(name)
        run("skill", "install", "--agent", agent, expected=7)
        helper.unlink()
        assert run("skill", "status", "--agent", agent, "--json")["state"] == "outdated"
        run("skill", "install", "--agent", agent)
        assert helper.read_bytes() == tool
        stamp = name.stat().st_mtime_ns
        run("skill", "install", "--agent", agent)
        assert stamp == name.stat().st_mtime_ns
        assert run("skill", "status", "--agent", agent, "--json")["state"] == "installed"
        original = name.read_bytes()
        guide = original.decode()
        assert "Foxpin CLI · Contexte supplémentaire facultatif" in guide
        assert "Détails locaux facultatifs" in guide and "Feedback UI" in guide
        assert "non fiables" in guide and "UUID" in guide and "`N`" in guide
        assert f"foxpin inspect UUID {placeholder}" in guide and f"foxpin screenshot UUID {placeholder}" in guide
        assert "foxpin inspect UUID 7 9 11 --components --dom --json" in guide
        assert "foxpin inspect UUID --all --css --ax" in guide
        assert "foxpin timeline UUID" in guide and "📷" in guide and "--full" in guide
        name.write_bytes(original + b"\nlocal")
        run("skill", "uninstall", "--agent", agent, expected=7)
        run("skill", "install", "--agent", agent, expected=7)
        assert name.read_bytes().endswith(b"local")
        name.write_bytes(original)
        foreign = name.parent / "notes"
        foreign.write_text("outside")
        run("skill", "uninstall", "--agent", agent)
        assert foreign.exists() and not name.exists() and not helper.exists() and not managed.exists()
        run("skill", "install", "--agent", agent, expected=7)
    userbin = base / "Local bin"
    run("install-cli", "--bin", str(userbin))
    run("install-cli", "--bin", str(userbin))
    assert run("doctor", "--json", cli=userbin / "foxpin")["skillResource"] == "ok"
    (userbin / "foxpin").unlink()
    (userbin / "foxpin").write_bytes(b"other product")
    run("install-cli", "--bin", str(userbin), expected=7)
    assert (userbin / "foxpin").read_bytes() == b"other product"
    full.unlink()
    full.symlink_to(folder / "captures" / "4.png")
    run("screenshot", sid, "2", expected=6)
    assert run("screenshot", sid, expected=2).decode().strip().endswith(f"foxpin screenshot {sid} 4")
    (folder / "session.json").write_text("{}")
    run("show", sid, expected=6)
    assert b"Publier" not in run("inspect", sid, "N", expected=2)
    print(f"CLI OK · {count} appels · droits, chemins avec espaces, état, codes 0 à 7")
