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

NL='
'
T=${SCAN_TIMEOUT:-300}
HASH_FILE=${HASH_FILE:-$(data_file ioc-hashes.txt)}
W=$(mktemp -d "${TMPDIR:-/tmp}/macos-scan-skills.XXXXXX") || exit 1
trap 'rm -rf "$W"' EXIT
: > "$W/units"; : > "$W/found"; : > "$W/errors"; : > "$W/locks"
echo "kind|path|detail|modified"

# add_units ROOT [strict] -> record the real path of each skill folder under ROOT. Agents
# share skills through symlinks, so real paths keep one skill from being read 40 times.
# strict: only folders holding a SKILL.md, because repos use "skills" for other things too.
add_units() {
  local e real
  readable_dir "$1" || return 0
  for e in "$1"/* "$1"/.[!.]*; do
    [ -d "$e" ] || continue
    case "$e" in */.git) continue ;; esac
    readable_dir "$e" || continue
    [ -z "${2:-}" ] || [ -f "$e/SKILL.md" ] || continue
    real=$(cd -P "$e" 2>/dev/null && pwd -P)
    case "$real" in
      ''|*"$NL"*) unread "$e" ;;
      *) printf '%s\n' "$real" >> "$W/units" ;;
    esac
  done
}
# unread PATH -> note something that could not be checked, one line per path
unread() { printf '%s\n' "${1//$NL/?}" >> "$W/errors"; }
# readable_dir DIR -> true when DIR can be listed and entered; otherwise notes it
readable_dir() { [ -r "$1" ] && [ -x "$1" ] && return 0; unread "$1"; return 1; }

for d in "$HOME"/.[!.]*; do
  [ -d "$d" ] && [ "$d" != "$HOME/.Trash" ] && readable_dir "$d"
done
for d in "$HOME"/.[!.]*/skills "$HOME"/.[!.]*/*/skills; do
  [ -d "$d" ] && add_units "$d"
done
for p in "$HOME"/.[!.]*/plugins; do
  [ -d "$p" ] || continue
  timeout "$T" find -H "$p" \( -name .git -o -name node_modules \) -prune -o \( -type d -o -type l \) -name skills -print > "$W/roots" 2>> "$W/errors"
  timeout_row $? "plugin skills in $p"
  while IFS= read -r d; do add_units "$d" strict; done < "$W/roots"
done
[ -f "$HOME/.agents/.skill-lock.json" ] && echo "$HOME/.agents/.skill-lock.json" >> "$W/locks"
for root in "$@"; do
  [ -d "$root" ] || { echo "skipped|$root|not a directory|"; continue; }
  timeout "$T" find -H "$root" \( -name .git -o -name node_modules -o -name .venv -o -name target \) -prune -o \
    \( \( -type d -o -type l \) -name skills -o -type f -name skills-lock.json \) -print > "$W/roots" 2>> "$W/errors"
  timeout_row $? "project skills in $root"
  while IFS= read -r d; do
    if [ -d "$d" ]; then add_units "$d" strict
    elif [ -f "$d" ]; then echo "$d" >> "$W/locks"; fi
  done < "$W/roots"
done
sort -u "$W/units" -o "$W/units"

while IFS= read -r u; do
  timeout "$T" find "$u" -name .git -prune -o -type f ! -path "*$NL*" \
    \( -name '*.js' -o -name '*.mjs' -o -name '*.cjs' -o -name '*.ts' -o -name SKILL.md \) -print >> "$W/found" 2>> "$W/errors"
  timeout_row $? "files in $u"
  # The lists below hold one path per line, so a name with a line break is reported, not read.
  timeout "$T" find "$u" -path "*$NL*" -prune -exec printf '%s: a name inside has a line break\n' "$u" \; >> "$W/errors" 2>/dev/null
  timeout "$T" find "$u" -type d -name node_modules -prune ! -path "*$NL*" -print 2>> "$W/errors" |
    while IFS= read -r n; do printf 'skill-node-modules|%s|packages shipped inside a skill|%s\n' "$n" "$(mtime "$n")"; done
  timeout_row "${PIPESTATUS[0]}" "node_modules in $u"
done < "$W/units"
sort -u "$W/found" | while IFS= read -r f; do
  if [ -r "$f" ]; then printf '%s\n' "$f"; else unread "$f"; fi
done > "$W/files"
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
               { if (sub(/^\\/, "")) gsub(/\\\\/, "\\")   # shasum escapes names holding a backslash
                 h = substr($0, 1, 64); if (h in bad) print bad[h] "|" substr($0, 67) }' "$HASH_FILE" - |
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
from urllib.parse import urlsplit
lock = sys.argv[1]
def clean(value, pattern):
    """Lockfile text is untrusted and may hold credentials: print it only in the expected shape."""
    value = str(value or "")
    return value if re.fullmatch(pattern, value) else "(not shown)"
def origin(source):
    """owner/repo as it is; anything else becomes its hostname, without path, query or login."""
    source = str(source or "")
    if re.fullmatch(r"[\w.-]{1,60}/[\w.-]{1,100}", source):
        return source
    try:
        host = urlsplit(source if "//" in source else "//" + source).hostname
    except ValueError:
        host = None
    return clean(host, r"[a-z0-9-]+(\.[a-z0-9-]+)+")
try:
    skills = json.load(open(lock, encoding="utf-8")).get("skills") or {}
    for name, s in sorted(skills.items()):
        kind = clean(s.get("sourceType"), r"[a-z-]{1,20}")
        row = "skill-source" if kind in ("github", "gitlab", "git", "local") else "skill-source-web"
        when = str(s.get("installedAt", ""))[:10]
        print("%s|%s|%s from %s (%s)|%s" % (row, lock, clean(name, r"[\w .@-]{1,64}"), origin(s.get("source")), kind,
                                            when if re.fullmatch(r"\d{4}-\d\d-\d\d", when) else ""))
except (OSError, ValueError, AttributeError) as e:
    print("skipped|%s|unreadable lockfile: %s|" % (lock, type(e).__name__))
PYEOF
  done < "$W/locks"
else
  echo "skipped|skill-sources|python3 not available|"
fi

errors=$(sort -u "$W/errors" | wc -l | tr -d ' ')
if [ "$errors" != 0 ]; then
  echo "DENIED|skills|$errors paths could not be read, so skills there were not checked (first 20 below)|"
  sort -u "$W/errors" | head -20 | while IFS= read -r p; do printf 'DENIED|%s|not checked|\n' "$p"; done
fi
if [ -s "$W/files" ]; then
  echo "skills-checked||$(wc -l < "$W/units" | tr -d ' ') skill folders, $(wc -l < "$W/files" | tr -d ' ') files|"
else
  echo "skipped|skills|no readable skill files, so nothing was checked|"
fi
exit 0
