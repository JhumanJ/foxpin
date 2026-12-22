"""Find source candidates for ONE foxpin inspect JSON in the current project.

Run the installed copy with python3 -I -S, from a trusted project root. Only
stdlib, no imports from the workspace. All results are leads for manual review.
"""
import json
import os
import re
import stat
import sys
from bisect import bisect_right
from collections import defaultdict
from html.parser import HTMLParser


SENSITIVE = re.compile(
    r"token|secret|password|bearer|session|credential|cookie|authorization|private|(?:api|access|auth)[._-]?key"
    r"|[0-9a-f]{9}|[0-9]{5}|(?:^|[-_])(?:sk|ghp|jwt|otp|key|auth|api)(?:[-_.]|$)", re.I)
PART = re.compile(r"[A-Za-z0-9_@\[\]-][A-Za-z0-9._\[\]-]{0,80}")
COMPONENT = re.compile(r"[A-Z][A-Za-z0-9_]{0,79}")
EXTENSIONS = (".vue", ".jsx", ".tsx", ".js", ".ts", ".mjs", ".mts")
CSF = re.compile(r"\.stories\.(?:[cm]?[jt]sx?)$")
SKIP = {"node_modules", "vendor", "build", "dist", "coverage", "public", "storybook-static", "out"}
NUXT_TYPES = (".nuxt/components.d.ts", ".nuxt/types/components.d.ts")
NUXT_JSON = ".nuxt/components.json"
STORY_DIRS = ("", "storybook-static/", ".storybook/", "dist/storybook/", "build/storybook/")
CATALOGS = set(NUXT_TYPES) | {NUXT_JSON} | {
    base + name for base in STORY_DIRS for name in ("index.json", "manifests/components.json")
}
MAX_RESULTS = 24


def safe(value, pattern):
    return (isinstance(value, str) and pattern.fullmatch(value) and not SENSITIVE.search(value))


def source(path):
    return (isinstance(path, str) and len(path) <= 240 and path.endswith(EXTENSIONS)
            and path.split("/")[0].lower() not in ("users", "home", "var", "volumes")
            and not path.endswith(".d.ts") and ".." not in path
            and all(safe(part, PART) for part in path.split("/")))


class Repository:
    """Bounded reads relative to an open root. Never follow links, including directory links."""
    def __init__(self, root):
        self.root = root
        self.limited = False
        self.remaining = 24 * 1024 * 1024
        self.entries = 20000
        self.lookups = 12000
        self.files = {}

    def read(self, path):
        if path in self.files:
            return self.files[path]
        if path not in CATALOGS and not source(path):
            return None
        if not self.lookups or self.remaining <= 0:
            self.limited = True
            return None
        self.lookups -= 1
        self.files[path] = None
        directory = os.dup(self.root)
        try:
            parts = path.split("/")
            flags = os.O_RDONLY | os.O_NOFOLLOW
            for part in parts[:-1]:
                child = os.open(part, flags | os.O_DIRECTORY, dir_fd=directory)
                os.close(directory)
                directory = child
            flags |= os.O_NONBLOCK
            info = os.stat(parts[-1], dir_fd=directory, follow_symlinks=False)
            if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
                return None
            limit = min(self.remaining, 2097152 if path in CATALOGS else 524288)
            if info.st_size > limit:
                self.limited = True
                return None
            with os.fdopen(os.open(parts[-1], flags, dir_fd=directory), "rb") as stream:
                current = os.fstat(stream.fileno())
                if not os.path.samestat(info, current) or current.st_nlink != 1:
                    return None
                raw = stream.read(limit + 1)
                self.remaining -= len(raw)
                if len(raw) != info.st_size or b"\0" in raw:
                    return None
                self.files[path] = raw.decode("utf-8")
                return self.files[path]
        except (OSError, UnicodeError):
            return None
        finally:
            os.close(directory)

    def json(self, file):
        try:
            return json.loads(self.read(file) or "null")
        except (ValueError, RecursionError):
            return None

    def sources(self, parent="", directory=None):
        directory = self.root if directory is None else directory
        if parent.count("/") > 14:
            self.limited = True
            return
        try:
            with os.scandir(directory) as entries:
                for entry in entries:
                    if not self.entries:
                        self.limited = True
                        break
                    self.entries -= 1
                    if not safe(entry.name, PART) or entry.name in SKIP:
                        continue
                    path = parent + entry.name
                    if entry.is_dir(follow_symlinks=False):
                        fd = os.open(entry.name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=directory)
                        try:
                            yield from self.sources(path + "/", fd)
                        finally:
                            os.close(fd)
                    elif entry.is_file(follow_symlinks=False) and source(path):
                        yield path
        except OSError:
            self.limited = True

    def resolve(self, spec, parent="", root_relative=False):
        if not isinstance(spec, str) or not spec or len(spec) > 800 or "\0" in spec:
            return set()
        if spec.startswith("/"):
            # Nuxt's JSON normally contains absolute filePath values.
            root = os.getcwd() + "/"
            if not spec.startswith(root):
                return set()
            paths = [spec[len(root):]]
        elif spec.startswith(("@/", "~/")):
            paths = [base + spec[2:] for base in ("", "app/", "src/")]
        elif spec.startswith(("@@/", "~~/")):
            paths = [spec[3:]]
        elif spec.startswith(("./", "../")):
            paths = [os.path.join(os.path.dirname(parent), spec)]
        elif root_relative:
            paths = [spec]
        else:
            return set()
        found = set()
        for path in paths:
            path = os.path.normpath(path)
            choices = [path] if path.endswith(EXTENSIONS) else [
                path + base + ext for base in ("", "/index") for ext in EXTENSIONS
            ]
            for candidate in choices:
                if source(candidate) and self.read(candidate):
                    found.add(candidate)
        return found


def pascal(name):
    return "".join(part[:1].upper() + part[1:] for part in name.split("-"))


def nuxt_catalog(repo):
    # Nuxt emits different relative imports in .nuxt/ and .nuxt/types/.
    entries = defaultdict(set)
    declaration = re.compile(
        r"""^\s*(?:export\s+(?:declare\s+)?const\s+)?['"]?([A-Z]\w{0,79})['"]?\s*:\s*"""
        r"""(?:LazyComponent\s*<\s*)?(?:typeof\s+)?import\(\s*['"]([^'"]{1,800})['"]\s*\)""")
    for path in NUXT_TYPES:
        for line in (repo.read(path) or "").splitlines():
            match = declaration.match(line)
            if match and safe(match[1], COMPONENT):
                entries[match[1]].add((path, match[2]))
    values = repo.json(NUXT_JSON)
    if isinstance(values, list):
        for row in values:
            if isinstance(row, dict) and safe(row.get("pascalName"), COMPONENT) and isinstance(row.get("filePath"), str):
                entries[row["pascalName"]].add((NUXT_JSON, row["filePath"]))
    return entries


def story_index(repo, story):
    # Read only known local artifacts. Never fetch the Storybook routes or
    # follow paths to additional manifest shards.
    sites = defaultdict(set)
    for base in STORY_DIRS:
        index = repo.json(base + "index.json")
        entries = index.get("entries") if isinstance(index, dict) else None
        row = entries.get(story) if isinstance(entries, dict) else None
        if (isinstance(row, dict) and row.get("type") == "story" and row.get("id") == story
                and isinstance(row.get("importPath"), str) and CSF.search(row["importPath"])):
            for file in repo.resolve(row["importPath"], root_relative=True):
                sites[file].add("index")
        manifest = repo.json(base + "manifests/components.json")
        components = manifest.get("components") if isinstance(manifest, dict) else None
        if isinstance(components, dict):
            for item in components.values():
                if not isinstance(item, dict) or not isinstance(item.get("stories"), list):
                    continue
                path = item.get("path")
                if isinstance(path, str) and CSF.search(path) and any(
                        isinstance(s, dict) and s.get("id") == story for s in item["stories"]):
                    for file in repo.resolve(path, root_relative=True):
                        sites[file].add("manifest")
    return sites


def slug(value):
    return re.sub("[^a-z0-9]+", "-", value.lower()).strip("-")


def story_candidate(file, text, story, via):
    """Match the current CSF too. A stale title or a removed export invalidates an index hit."""
    prefix, _, suffix = story.partition("--")
    meta = re.search(r"\b(?:export\s+default|(?:const|let)\s+meta(?:\s*:[^=]{1,120})?\s*=)\s*"
                     r"(?:\w+\.meta\(\s*)?\{([^{}]{0,4096})", text)
    fields = meta[1] if meta else ""
    identity = re.search(r"""\bid\s*:\s*['"]([^'"\n]+)['"]""", fields)
    title = identity or re.search(r"""\btitle\s*:\s*['"]([^'"\n]+)['"]""", fields)
    if title and slug(title[1]) != prefix:
        return
    if not via and not title:
        # An auto-title depends on Storybook configuration. Even a matching
        # filename and named export are only a search hint in its absence.
        stem = slug(os.path.basename(file).split(".stories.")[0])
        if not stem or (prefix != stem and not prefix.endswith("-" + stem)):
            return
        via = {"filename"}
    component = re.search(r"\bcomponent\s*:\s*(\w+)", fields)
    for export in re.finditer(r"\bexport\s+(?:const|let|var|function)\s+(\w{1,80})\b", text):
        name = export[1]
        if slug(re.sub("([a-z0-9])([A-Z])", r"\1-\2", name)) != suffix or SENSITIVE.search(name):
            continue
        row = dict(file=file, line=text.count("\n", 0, export.start()) + 1, exportName=name, via=sorted(via | {"csf"}))
        if component and safe(component[1], COMPONENT):
            row["component"] = component[1]
        following = re.search(r"\bexport\s", text[export.end():])
        stop = export.end() + following.start() if following else len(text)
        yield row, (export.start(), stop)


# These are bounded lexical searches. Never promote matches to observed calls,
# parse JS expressions, evaluate decorators, or print source excerpts.
IMPORT = re.compile(r"""\bimport\s+(\w{1,80}|\{[^{}]{1,2048}\})\s+from\s+['"]([^'"\n]{1,800})['"]""")
TAG = re.compile(r"<([A-Za-z][A-Za-z0-9_-]{0,79})(?=[\s/>])([^<>]{0,2048})")
ATTRIBUTE = re.compile(r"""(?:^|\s)(data-testid|data-test|data-qa|data-cy|id|aria-label)\s*=\s*['"]([^'"]{1,80})['"]""")
ID = re.compile(r"[A-Za-z_][A-Za-z0-9_.:-]{0,79}")
STORY = re.compile(r"[a-z][a-z0-9]*(?:-[a-z0-9]+)*--[a-z][a-z0-9]*(?:-[a-z0-9]+)*")


def clean_source(text):
    """Mask comments and markup-looking JS strings. Keep line and column offsets."""
    def mask(match):
        value = match[0]
        if value[0] in "'\"\x60":
            before = text[max(0, match.start() - 48):match.start()]
            if re.search(r"\btemplate\s*:\s*$", before):
                return value
            if "<" not in value and "export " not in value and "import " not in value:
                return value
        return re.sub(r"[^\n]", " ", value)
    return re.sub(r"""<!--.*?(?:-->|\Z)|/\*.*?(?:\*/|\Z)|//[^\n]*|"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|\x60(?:\\.|[^\x60\\])*\x60""",
                  mask, text, flags=re.S)


def imports(text):
    result = {}
    for match in IMPORT.finditer(text):
        for part in match[1].strip("{}").split(","):
            names = re.split(r"\s+as\s+", part.strip())
            if safe(names[0], COMPONENT) and safe(names[-1], COMPONENT):
                result[names[-1]] = (names[0], match[2])
    return result


def tags(file, text):
    start, end = 0, len(text)
    if file.endswith(".vue"):
        template = re.search(r"<template(?:\s[^<>]*)?>", text)
        if not template:
            return
        start, end = template.end(), text.rfind("</template>")
    for m in TAG.finditer(text, start, end):
        alias = pascal(m[1]) if "-" in m[1] else m[1]
        if not SENSITIVE.search(alias):
            yield m, alias


def records(data):
    return [entry for entry in data[:16] if isinstance(entry, dict)] if isinstance(data, list) else []


def vue_file(item):
    definition = item.get("definition") or {}
    path = definition.get("file")
    if definition.get("via") == "type.__file" and source(path) and path.endswith(".vue"):
        return path


# The developer may open the frontend itself rather than the whole monorepo.
ROOT_NAME = os.path.basename(os.getcwd())


def matches_file(file, hint):
    return bool(hint) and (file == hint or file.endswith("/" + hint) or ROOT_NAME + "/" + file == hint)


class TemplateTags(HTMLParser):
    """Look for a literal host path in a Vue template, without evaluating directives."""
    void = set("area base br col embed hr img input link meta param source track wbr".split())

    def __init__(self, path, dom):
        super().__init__(convert_charrefs=False)
        self.tag = path[-1]
        self.path_parents = path[-2::-1]
        self.stack = []
        self.matches = {}
        self.parents = []
        parents = dom.get("ancestors")
        for parent in parents[:3] if isinstance(parents, list) else ():
            if not isinstance(parent, str) or not re.fullmatch(r"[a-z][a-z0-9]{0,30}(?:#[\w.-]+)?", parent):
                break
            self.parents.append(parent.split("#")[0])
        classes = dom.get("textClasses")
        self.classes = set()
        if isinstance(classes, list) and len(classes) <= 4 and all(safe(c, PART) for c in classes):
            self.classes.update(classes)
        label = dom.get("label")
        self.label = label if dom.get("labelSource") == "text" and isinstance(label, str) else None

    def handle_startendtag(self, tag, attrs):
        if tag != self.tag:
            return
        parents = [name for name, _ in reversed(self.stack[-3:])]
        if parents[:len(self.path_parents)] != self.path_parents:
            return
        hints = set()
        # A component can start inside the DOM ancestry. Compare only the
        # parents actually present in this template, nearest first.
        n = min(len(parents), len(self.parents))
        if n and parents[:n] == self.parents[:n]:
            hints.add("domAncestors")
        if self.classes and any(k == "class" and v and self.classes.issubset(v.split()) for k, v in attrs):
            hints.add("textClasses")
        self.matches[self.getpos()] = hints

    def handle_data(self, data):
        if not self.label or not self.stack:
            return
        hints = self.matches.get(self.stack[-1][1])
        if hints is None:
            return
        if " ".join(data.split()) == self.label:
            hints.add("literalText")
        elif "domAncestors" in hints and re.fullmatch(r"\s*\{\{\s*[\w$.]+\s*\}\}\s*", data):
            # A binding can distinguish a text span from an icon. Its value
            # is unknown. Never evaluate it or report it as a literal match.
            hints.add("textBinding")

    def handle_starttag(self, tag, attrs):
        if len(self.stack) >= 128:
            raise ValueError()
        self.handle_startendtag(tag, attrs)
        if tag not in self.void:
            self.stack.append((tag, self.getpos()))

    def handle_endtag(self, tag):
        if not self.stack or self.stack.pop()[0] != tag:
            raise ValueError()


def host_locations(text, dom):
    tag = dom.get("tag")
    if not safe(tag, re.compile(r"[a-z][a-z0-9]{0,30}")):
        return {}
    selector = dom.get("selector") or ""
    path = [tag]
    if (dom.get("unique") is True and re.fullmatch(r"[a-z][a-z0-9]{0,30}(?: > [a-z][a-z0-9]{0,30}){1,3}", selector)
            and selector.endswith(" > " + tag)):
        path = selector.split(" > ")
    start = re.search(r"<template\s*>", text)
    if not start or text.rfind("</template>") < start.end():
        return {}
    parser = TemplateTags(path, dom)
    try:
        parser.feed(re.sub(r"[^\n]", " ", text[:start.end()]) + text[start.end():text.rfind("</template>")])
        parser.close()
    except (ValueError, AssertionError):
        return {}
    if parser.stack:
        return {}
    # Prefer a strict superset of the same evidence. Keep ties and
    # conflicting clues, never break them by file order or sibling index.
    groups = {frozenset(hints) for hints in parser.matches.values()}
    if len(path) == 1 and len(parser.matches) > 1 and not any(groups):
        return {}
    return {(line, column + 1): hints for (line, column), hints in parser.matches.items()
            if not any(hints < other for other in groups)}


def resolve(repo, detail):
    result = dict(number=detail["number"], storyCandidates=[], definitionCandidates=[], tagCandidates=[], limited=False)
    storybook = detail.get("storybook")
    story = None
    if storybook is not None:
        if not isinstance(storybook, dict) or storybook.get("context") not in ("iframe", "preview"):
            return result
        story = storybook.get("id")
        if not isinstance(story, str) or len(story) > 34 or not safe(story, STORY):
            return result

    # Observed strings narrow the search and are never interpreted as paths.
    dom = detail.get("dom") or {}
    identifiers = dom.get("identifiers") or {}
    attrs = {(k, v) for k, v in identifiers.items() if k in ("data-testid", "data-test", "data-cy", "data-qa", "id")
             and safe(v, ID)}
    aria = identifiers.get("aria-label")
    if isinstance(aria, str) and 0 < len(aria) <= 65 and not SENSITIVE.search(aria):
        attrs.add(("aria-label", aria))
    ancestors = {("data-testid", v) for v in (dom.get("ancestorTestIDs") or [])[:4] if safe(v, ID)}
    components = records(detail.get("components"))
    names = {item["name"] for item in components if safe(item.get("name"), COMPONENT)}
    target = owner = None
    if detail.get("framework") == "vue" and components:
        target = vue_file(components[-1])
        owners = [item for item in components[:-1] if item.get("ownerCandidate") is True]
        if target and len(owners) == 1:
            owner = vue_file(owners[0])
    positions = [(key, detail.get(key)) for key in ("template", "usage")]
    for item in records(detail.get("sourceAnnotations")):
        position = item.get("source")
        if (type(item.get("depth")) is int and 0 <= item["depth"] <= 3 and isinstance(position, dict)
                and position.get("via") in ("data-tsd-source", "data-insp-path")):
            positions.append(("targetAnnotation" if item["depth"] == 0 else "ancestorAnnotation", item.get("source")))
    positions = [(kind, p) for kind, p in positions if isinstance(p, dict) and source(p.get("file"))
                 and type(p.get("line")) is int and 1 <= p["line"] <= 2000000]
    if not (attrs or ancestors or names or positions or story):
        return result

    catalog = nuxt_catalog(repo)
    sites = story_index(repo, story) if story else {}
    files = sorted(repo.sources(), key=lambda path: (
        not matches_file(path, target), not matches_file(path, owner),
        path not in sites, not bool(story and CSF.search(path)), path))
    definitions = defaultdict(set)
    resolved = {}

    def add_def(name, path, via):
        definitions[(name, path)].add(via)

    def bind(name, file, bindings):
        """An explicit local import shadows an auto-import of the same name."""
        symbol, spec = bindings.get(name, (name, "#components"))
        key = (symbol, spec, file if spec != "#components" else "")
        if key not in resolved:
            found = set()
            if spec != "#components":
                found = repo.resolve(spec, file)
                for path in found:
                    add_def(symbol, path, "import")
            else:
                target = symbol[4:] if symbol.startswith("Lazy") and symbol not in catalog else symbol
                for origin, value in sorted(catalog.get(target, ())):
                    for path in repo.resolve(value, origin, origin == NUXT_JSON):
                        add_def(target, path, origin)
                        found.add(path)
            resolved[key] = sorted(found)
        return resolved[key]

    for name in sorted(names):
        bind(name, "", {})
    file_hints = [(item["name"], p["file"]) for item in components
                  if item.get("name") in names for p in records([item.get("definition")]) if source(p.get("file"))]

    story_files = defaultdict(list)
    for file in files:
        if not story or not CSF.search(file):
            continue
        text = repo.read(file)
        if not text:
            continue
        text = clean_source(text)
        for row, bounds in story_candidate(file, text, story, sites.get(file, set())):
            story_files[file].append(bounds)
            result["storyCandidates"].append(row)
            if row.get("component"):
                bind(row["component"], file, imports(text))
            if len(result["storyCandidates"]) >= MAX_RESULTS:
                repo.limited = True
                break
        if len(result["storyCandidates"]) >= MAX_RESULTS:
            break

    # A matched story is a starting point. Other files need an independent
    # marker signal. In particular, never infer a nested control from meta.component.
    targets = result["tagCandidates"]
    for file in files:
        if CSF.search(file) and file not in story_files:
            continue
        if not (file.endswith((".vue", ".jsx", ".tsx")) or file in story_files):
            continue
        text = repo.read(file)
        if not text:
            continue
        for name, hint in file_hints:
            if matches_file(file, hint):
                add_def(name, file, "fileSuffix")
        stem = os.path.basename(file).rsplit(".", 1)[0]
        if stem in names:
            add_def(stem, file, "filename")
        lines = defaultdict(list)
        for kind, p in positions:
            if file == p["file"] or file.endswith("/" + p["file"]):
                lines[p["line"]].append((kind, p.get("column")))
        if not (names or attrs or ancestors or lines or file in story_files):
            continue
        text = clean_source(text)
        starts = [0] + [e.end() for e in re.finditer("\n", text)]
        bindings = imports(text)
        hosts = host_locations(text, dom) if matches_file(file, target) and not detail.get("template") else {}
        caller = matches_file(file, owner) and not detail.get("usage")
        for tag, alias in tags(file, text):
            if file in story_files and not any(a <= tag.start() < b for a, b in story_files[file]):
                continue
            props = set(ATTRIBUTE.findall(tag[2]))
            signal = set()
            for key, _ in props & attrs:
                signal.add("aria" if key == "aria-label" else "attribute")
            if props & ancestors:
                signal.add("ancestor")
            symbol = bindings.get(alias, (alias, ""))[0]
            if symbol in names or (symbol.startswith("Lazy") and symbol[4:] in names):
                signal.add("name")
            if file in story_files and safe(alias, COMPONENT):
                signal.add("csfExport")
            # A renamed import can connect the parent and child even when
            # neither the tag nor its binding has the observed component name.
            if caller and safe(alias, COMPONENT) and alias in bindings:
                paths = bind(alias, file, bindings)
                if any(matches_file(path, target) for path in paths):
                    signal.add("ownerImport")
            if not signal and not lines and not hosts:
                continue
            line = bisect_right(starts, tag.start())
            column = tag.start() - starts[line - 1] + 1
            if (line, column) in hosts and tag[1] == dom.get("tag"):
                signal.add("componentTag")
                signal.update(hosts[line, column])
            signal.update(kind for kind, col in lines.get(line, ()) if col is None or col == column)
            if not signal:
                continue
            row = dict(file=file, line=line, column=column, tag=tag[1], via=sorted(signal))
            if safe(alias, COMPONENT):
                paths = bind(alias, file, bindings)
                if paths:
                    row["possibleDefinitions"] = paths[:4]
                    if len(paths) > 4:
                        repo.limited = True
            if re.search(r"\bv-for\s*=", tag[2]):
                row["repeat"] = True
            targets.append(row)
            if len(targets) >= 512:
                repo.limited = True
                break
        if len(targets) >= 512:
            break

    def priority(item):
        via = item["via"]
        return ("targetAnnotation" not in via, "usage" not in via, "template" not in via,
                "ownerImport" not in via, "componentTag" not in via,
                "attribute" not in via, "csfExport" not in via, "aria" not in via, "ancestor" not in via)

    result["tagCandidates"] = sorted(targets, key=priority)[:MAX_RESULTS]
    result["definitionCandidates"] = [
        dict(name=name, file=file, via=sorted(via))
        for (name, file), via in sorted(definitions.items())[:MAX_RESULTS]
    ]
    result["limited"] = repo.limited or max(len(targets), len(definitions)) > MAX_RESULTS
    return result


def main():
    raw = sys.stdin.buffer.read(131073)
    if len(raw) > 131072 or len(sys.argv) != 1 or os.getcwd() in ("/", os.path.expanduser("~")):
        raise ValueError()
    item = json.loads(raw)
    if (not isinstance(item, dict) or type(item.get("number")) is not int or not 1 <= item["number"] <= 100000
            or not isinstance(item.get("warnings", []), list)
            or any(w in ("sensitive", "excluded", "privateWindow", "originDenied", "targetChanged", "crossOrigin")
                   for w in item.get("warnings", []))):
        raise ValueError()
    root = os.open(".", os.O_DIRECTORY | os.O_RDONLY)
    try:
        print(json.dumps(resolve(Repository(root), item), separators=(",", ":")))
    finally:
        os.close(root)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, RecursionError, TypeError, AttributeError, OSError):
        sys.exit("Unavailable")
