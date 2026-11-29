#!/usr/bin/env bash
#
# bump-mac-build.sh — setzt Build-Nummer (und auf Wunsch die Version) in
# BEIDEN Mac-Targets zugleich: «SetCraft» (DMG) und «SetCraft DJ» (App Store),
# je Debug und Release. iOS bleibt unberührt, es zählt eigenständig.
#
# Erkannt werden die Mac-Konfigurationen an ihrer Info.plist
# (SetCraft/Info.plist bzw. SetCraft/Info-MAS.plist). Es müssen genau vier
# sein, sonst bricht das Skript ab, statt zu raten.
#
# Usage:
#   scripts/bump-mac-build.sh            # nächste Build-Nummer (höchste + 1)
#   scripts/bump-mac-build.sh 33         # diese Build-Nummer
#   scripts/bump-mac-build.sh 33 1.8     # dazu MARKETING_VERSION
#
# Danach committen und pushen; veröffentlicht wird mit scripts/release-mac.sh.

set -euo pipefail

readonly PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# PBXPROJ nur für Tests überschreiben.
readonly PBXPROJ="${PBXPROJ:-$PROJECT_ROOT/SetCraft.xcodeproj/project.pbxproj}"

case "${1:-}" in
    -h|--help) sed -n '3,17p' "$0"; exit 0 ;;
esac

python3 - "$PBXPROJ" "${1:-}" "${2:-}" <<'PY'
import re, sys

path, build_arg, version_arg = sys.argv[1], sys.argv[2], sys.argv[3]
text = open(path, encoding="utf-8").read()

MAC_PLISTS = ("INFOPLIST_FILE = SetCraft/Info.plist;",
              'INFOPLIST_FILE = "SetCraft/Info-MAS.plist";')
block_re = re.compile(
    r"\t\t[0-9A-F]{24} /\* [^*]+ \*/ = \{\n\t\t\tisa = XCBuildConfiguration;.*?\n\t\t\};\n",
    re.S)
blocks = [m for m in block_re.finditer(text) if any(p in m.group(0) for p in MAC_PLISTS)]
if len(blocks) != 4:
    sys.exit(f"✖ Erwartet 4 Mac-Konfigurationen (2 Targets × Debug/Release), gefunden {len(blocks)}.")

def value(block, key):
    m = re.search(rf"\n\t\t\t\t{key} = ([^;]+);", block)
    if not m:
        sys.exit(f"✖ {key} fehlt in einer Mac-Konfiguration.")
    return m.group(1).strip('"')

builds = [int(value(b.group(0), "CURRENT_PROJECT_VERSION")) for b in blocks]
versions = [value(b.group(0), "MARKETING_VERSION") for b in blocks]
highest = max(builds)

new_build = int(build_arg) if build_arg else highest + 1
if new_build < highest:
    sys.exit(f"✖ Build {new_build} ist kleiner als die höchste vorhandene ({highest}) – Nummern steigen nur.")
new_version = version_arg or versions[0]
if not re.fullmatch(r"\d+(\.\d+){0,2}", new_version):
    sys.exit(f"✖ Version «{new_version}» ist keine gültige MARKETING_VERSION.")
if not version_arg and len(set(versions)) > 1:
    sys.exit(f"✖ Die Mac-Konfigurationen tragen verschiedene Versionen ({sorted(set(versions))}) – "
             "Version ausdrücklich angeben: scripts/bump-mac-build.sh <build> <version>.")

if set(builds) == {new_build} and set(versions) == {new_version}:
    print(f"Nichts zu tun: beide Mac-Targets stehen schon auf {new_version} ({new_build}).")
    sys.exit(0)

# Von hinten ersetzen, damit die Positionen der vorderen Blöcke stimmen.
for m in reversed(blocks):
    block = m.group(0)
    block = re.sub(r"(\n\t\t\t\tCURRENT_PROJECT_VERSION = )[^;]+;", rf"\g<1>{new_build};", block)
    block = re.sub(r"(\n\t\t\t\tMARKETING_VERSION = )[^;]+;", rf"\g<1>{new_version};", block)
    text = text[:m.start()] + block + text[m.end():]
open(path, "w", encoding="utf-8").write(text)

before = ", ".join(sorted({f"{v} ({b})" for v, b in zip(versions, builds)}))
print(f"Mac-Targets: {before} → {new_version} ({new_build}), in allen vier Konfigurationen.")
print("Jetzt committen und pushen; veröffentlicht wird mit ./scripts/release-mac.sh.")
PY
