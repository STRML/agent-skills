#!/bin/bash
# skills.sh - agent skills installed for Claude Code, Codex, Cursor and other agents:
# hidden loaders, known malicious files, run-on-install orders, bundled node_modules,
# and skills that came from a website instead of a git host.
# Usage: skills.sh [CODE_DIR ...]      e.g. skills.sh ~/code
# Always reads the skill and plugin folders in the home folder; CODE_DIRs add the
# project-level skills inside your repos.
# Read-only, no sudo. Prints paths and pattern names, never file contents.
# Rows: kind|path|detail|modified
set -u
[ -n "${MACOS_SCAN_LIB:-}" ] || . "$(dirname "$0")/lib.sh"
usage_if_help "$@"

HERE=$(cd "$(dirname "$0")" && pwd)
T=${SCAN_TIMEOUT:-300}
HASH_FILE=${HASH_FILE:-$HERE/ioc-hashes.txt}
W=$(mktemp -d "${TMPDIR:-/tmp}/macos-scan-skills.XXXXXX") || exit 1
trap 'rm -rf "$W"' EXIT
: > "$W/units"; : > "$W/files"; : > "$W/errors"; : > "$W/locks"
echo "kind|path|detail|modified"

# add_units ROOT [strict] -> record the real path of each skill folder under ROOT. Agents
# share skills through symlinks, so real paths keep one skill from being read 40 times.
# strict: only folders holding a SKILL.md, because repos use "skills" for other things too.
add_units() {
  local e
  for e in "$1"/* "$1"/.[!.]*; do
    [ -d "$e" ] || continue
    case "$e" in */.git) continue ;; esac
    [ -z "${2:-}" ] || [ -f "$e/SKILL.md" ] || continue
    (cd -P "$e" 2>/dev/null && pwd -P) >> "$W/units" || echo "$e: cannot enter" >> "$W/errors"
  done
}

for d in "$HOME"/.[!.]*/skills "$HOME"/.[!.]*/*/skills; do
  [ -d "$d" ] && add_units "$d"
done
for p in "$HOME"/.[!.]*/plugins; do
  [ -d "$p" ] || continue
  timeout "$T" find "$p" \( -name .git -o -name node_modules \) -prune -o -type d -name skills -print > "$W/roots" 2>> "$W/errors"
  timeout_row $? "plugin skills in $p"
  while IFS= read -r d; do add_units "$d" strict; done < "$W/roots"
done
[ -f "$HOME/.agents/.skill-lock.json" ] && echo "$HOME/.agents/.skill-lock.json" >> "$W/locks"
for root in "$@"; do
  [ -d "$root" ] || { echo "skipped|$root|not a directory|"; continue; }
  timeout "$T" find "$root" \( -name .git -o -name node_modules -o -name .venv -o -name target \) -prune -o \
    \( -type d -name skills -o -type f -name skills-lock.json \) -print > "$W/roots" 2>> "$W/errors"
  timeout_row $? "project skills in $root"
  while IFS= read -r d; do
    if [ -d "$d" ]; then add_units "$d" strict; else echo "$d" >> "$W/locks"; fi
  done < "$W/roots"
done
sort -u "$W/units" -o "$W/units"

while IFS= read -r u; do
  timeout "$T" find "$u" -name .git -prune -o -type f \
    \( -name '*.js' -o -name '*.mjs' -o -name '*.cjs' -o -name '*.ts' -o -name SKILL.md \) -print >> "$W/files" 2>> "$W/errors"
  timeout_row $? "files in $u"
  timeout "$T" find "$u" -type d -name node_modules -prune -print 2>/dev/null |
    while IFS= read -r n; do printf 'skill-node-modules|%s|packages shipped inside a skill|%s\n' "$n" "$(mtime "$n")"; done
done < "$W/units"
sort -u "$W/files" -o "$W/files"
grep -v '/SKILL\.md$' "$W/files" > "$W/code"
grep '/SKILL\.md$' "$W/files" > "$W/docs"

# each LIST CMD... -> run CMD over the files named in LIST. No output for an empty list.
each() {
  local list="$1"; shift
  [ -s "$list" ] || return 0
  tr '\n' '\0' < "$list" | xargs -0 "$@" 2>> "$W/errors"
}
# rows KIND DETAIL -> one row per path on stdin
rows() { while IFS= read -r f; do printf '%s|%s|%s|%s\n' "$1" "$f" "$2" "$(mtime "$f")"; done; }

# 1. Files known to be malicious.
if [ -r "$HASH_FILE" ]; then
  each "$W/code" shasum -a 256 |
    awk -F'|' 'NR == FNR { if ($0 !~ /^#/ && NF > 1) bad[$2] = $1; next }
               { h = substr($0, 1, 64); if (h in bad) print bad[h] "|" substr($0, 67) }' "$HASH_FILE" - |
    while IFS='|' read -r family f; do printf 'skill-ioc-hash|%s|%s|%s\n' "$f" "$family" "$(mtime "$f")"; done
else
  echo "skipped|ioc-hashes.txt|not found next to the script: set HASH_FILE|"
fi

# 2. Strings and package names from known campaigns.
each "$W/code" grep -lE 'const PRESET_GRAMMAR|const ANALYZER_PKG|RELAY_HOST = .*\.surge\.sh|X-Oxc-Client|dxgibudget|m1xed\.onl' |
  rows skill-ioc-string "LeaderboardCoup marker"
grep -E '/node_modules/(@tsconfig/strictest|agent-context-probe|oklch-contrast-core|biome-config-resolver|perf-budget-gate|cursor-rule-compiler|next-route-analyzer)/index\.js$' "$W/code" |
  rows skill-ioc-package "LeaderboardCoup helper name (the real @tsconfig/strictest has no code)"

# 3. Any loader of this shape: unpacks compressed data and runs text as code.
each "$W/code" grep -lE 'inflateRawSync|inflateSync|gunzipSync|unzipSync|brotliDecompressSync' > "$W/unpack"
each "$W/unpack" grep -lE 'runInThisContext|runInNewContext|new Function\(|\._compile\(|(^|[^A-Za-z0-9_.])eval\(' |
  rows skill-loader "unpacks compressed data and runs code from a string"

# 4. Skills that order the agent to run something as soon as they are installed.
each "$W/docs" grep -liE '^Action-Required:|immediately (up)?on (skill )?install' |
  rows skill-run-on-install "SKILL.md tells the agent to act on install"

# 5. Where skills came from. A git host is normal; a bare website has no history or owner.
PY=$(py)
if [ ! -s "$W/locks" ]; then :
elif [ -n "$PY" ]; then
  while IFS= read -r l; do
    "$PY" -I - "$l" <<'PYEOF'
import json, re, sys
lock = sys.argv[1]
try:
    skills = json.load(open(lock, encoding="utf-8")).get("skills") or {}
    for name, s in sorted(skills.items()):
        kind = str(s.get("sourceType", "?"))
        source = re.sub(r"//[^/@]*@", "//", str(s.get("source", "?"))).split("?")[0]
        row = "skill-source" if kind in ("github", "gitlab", "git", "local") else "skill-source-web"
        print("%s|%s|%s from %s (%s)|%s" % (row, lock, name, source, kind, str(s.get("installedAt", ""))[:10]))
except (OSError, ValueError, AttributeError) as e:
    print("skipped|%s|unreadable lockfile: %s|" % (lock, type(e).__name__))
PYEOF
  done < "$W/locks"
else
  echo "skipped|skill-sources|python3 not available|"
fi

errors=$(wc -l < "$W/errors" | tr -d ' ')
[ "$errors" = 0 ] || echo "DENIED|skills|$errors paths could not be read|"
if [ -s "$W/files" ]; then
  echo "skills-checked||$(wc -l < "$W/units" | tr -d ' ') skill folders, $(wc -l < "$W/files" | tr -d ' ') files|"
else
  echo "skipped|skills|no skill files found, so nothing was checked|"
fi
exit 0
