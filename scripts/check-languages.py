"""Verify the shipped Apple catalogs and every statically extracted Swift key."""
import collections
import json
from pathlib import Path
import plistlib
import re
import sys

root = Path(__file__).resolve().parents[1]
languages = set("fr en es de zh-Hans ja pt-BR it ko ru".split())
plural_names = {
    "ru": {"one", "few", "many", "other"},
    **{lang: {"other"} for lang in ("zh-Hans", "ja", "ko")},
}
plural_keys = {"%lld repères", "%lld jours"}
errors = []


def check(ok, *message):
    if not ok:
        errors.append(" · ".join(map(str, message)))


def read(name):
    catalog = json.loads(Path(root, "Resources", name + ".xcstrings").read_text())
    check(catalog["sourceLanguage"] == "fr", name, "sourceLanguage")
    return catalog["strings"]


def parameters(value):
    """Only supported C arguments are accepted. Allow positional reordering."""
    params = []
    position = 1
    for match in re.finditer(r"%(?:(\d+)\$)?(@|lld|ld|d|(?:\.\d+)?f|%|.)?", value):
        index, kind = match.groups()
        if kind == "%":
            continue
        params.append((int(index or position), kind))
        position += 1
    return collections.Counter(params)


def verify(key, language, unit, source):
    text = unit["stringUnit"]["value"]
    check(unit["stringUnit"]["state"] == "translated" and text.strip(), key, language, "translation")
    check(parameters(text) == parameters(source), key, language, "arguments", parameters(text), parameters(source))
    for token in ("{numeroRepere}", "--full", "--local", "--json", "--components", "--dom", "--css", "--ax", "--all"):
        check(text.count(token) == source.count(token), key, language, token)


strings = read("Localizable")
info = read("InfoPlist")
info_plist = plistlib.loads(Path(root, "Resources/Info.plist").read_bytes())
check(set(info) == {k for k in info_plist if k.endswith("UsageDescription")}, "Info.plist")
keys = set()
for filename in Path(root, "Sources").glob("**/*.swift"):
    source = filename.read_text()
    matches = re.findall(r'\blocalizedText\(\s*("(?:\\.|[^"\\])*")', source)
    check(len(matches) == len(re.findall(r'(?<!func )\blocalizedText\(', source)), filename, "nonliteral key")
    keys.update(json.loads(s) for s in matches)
for key in sorted(keys | plural_keys | set(strings)):
    check(key in strings and key in (keys | plural_keys), key, "missing or obsolete key")

for name, catalog in (("InfoPlist", info), ("Localizable", strings)):
    for key, entry in catalog.items():
        localized = entry["localizations"]
        check(set(localized) == languages, key, languages ^ set(localized))
        for language, value in localized.items():
            if key in plural_keys:
                forms = value["variations"]["plural"]
                check(set(forms) == plural_names.get(language, {"one", "other"}), key, language, "plural rules")
                for form in forms.values():
                    verify(key, language, form, key)
            else:
                verify(key, language, value, info_plist[key] if name == "InfoPlist" else key)
    if len(sys.argv) > 1:
        for language in languages:
            path = Path(sys.argv[1], language + ".lproj", name)
            result = plistlib.loads(path.with_suffix(".strings").read_bytes())
            check(set(result) == set(catalog) - plural_keys, language, name, "compiled keys")
            if name == "Localizable":
                rules = plistlib.loads(path.with_suffix(".stringsdict").read_bytes())
                check(set(rules) == plural_keys, language, "compiled plurals")

if errors:
    sys.exit("\n".join(errors))
print(f"{len(strings)} chaînes, {len(info)} autorisations, {len(languages)} langues vérifiées.")
