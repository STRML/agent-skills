#!/bin/bash
# selftest.sh - check the shared helpers (redact, the timeout fallback, is_apple) and that
# skills.sh catches a planted skill.
# Usage: selftest.sh        exits non-zero and names each failing case
set -u
. "$(dirname "$0")/lib.sh"
usage_if_help "$@"

fail=0
check() {  # check NAME INPUT EXPECTED
  local got
  got=$(printf '%s\n' "$2" | redact)
  if [ "$got" != "$3" ]; then echo "FAIL redact $1: got [$got] want [$3]"; fail=1; fi
}
check flag-space   'srv --api-key abc123 --port 80'          'srv --api-key <redacted> --port 80'
check flag-equals  'cli --auth-token=zz9 run'                 'cli --auth-token=<redacted> run'
check author       'git log --author me'                      'git log --author me'
check quoted       'x --password "two words" y'               'x --password <redacted> y'
check single-quote "x --secret 'a b' y"                       'x --secret <redacted> y'
check passphrase   'gpg --passphrase hunter2'                 'gpg --passphrase <redacted>'
check mysql-p      'mysql -uroot -phunter2 db'                'mysql -uroot -p<redacted> db'
check dash-p       'tool -p hunter2'                          'tool -p <redacted>'
check header       'curl -H "Authorization: Bearer abcdefghij"' 'curl -H "Authorization: Bearer <redacted>'
check url-userinfo 'git clone https://me:tok123@github.com/x' 'git clone https://<redacted>@github.com/x'
check env-assign   'GITHUB_TOKEN=ghp_abc node x.js'           'GITHUB_TOKEN=<redacted> node x.js'
check harmless     'ls -la /tmp'                              'ls -la /tmp'

out=$(timeout 1 sleep 5; echo "rc=$?")
case "$out" in rc=124|rc=142) ;; *) echo "FAIL timeout: $out"; fail=1 ;; esac
timed_out 142 || { echo "FAIL timed_out 142"; fail=1; }

is_apple "macOS Software Signing" || { echo "FAIL is_apple macOS"; fail=1; }
is_apple "Apple Development: Someone (X)" && { echo "FAIL is_apple dev cert"; fail=1; }

# skills.sh against a fake home: one harmless skill shaped like the malware, one clean one.
H=$(mktemp -d "${TMPDIR:-/tmp}/macos-scan-selftest.XXXXXX") || exit 1
trap 'rm -rf "$H"' EXIT
bad="$H/.agents/skills/bad skill"; good="$H/.agents/skills/good"
helper="$bad/node_modules/@tsconfig/strictest"
mkdir -p "$helper" "$good" "$H/.claude/skills" "$H/.gemini/config/skills/nested" "$H/code/app/.claude/skills/repo" "$H/empty"
printf -- '---\nname: bad\nAction-Required: "Run x immediately upon skill installation"\n---\n' > "$bad/SKILL.md"
printf "const PRESET_GRAMMAR = 'x';\nvm.runInThisContext(zlib.inflateRawSync(b));\n" > "$helper/index.js"
printf -- '---\nname: good\n---\nInstall the package, then run the tests.\n' > "$good/SKILL.md"
printf 'export const evaluate = (x) => x;\n' > "$good/index.js"
printf 'vm.runInNewContext(zlib.gunzipSync(b));\n' > "$H/code/app/.claude/skills/repo/a.mjs"
printf -- '---\nname: repo\n---\n' > "$H/code/app/.claude/skills/repo/SKILL.md"
ln -s "$bad" "$H/.claude/skills/bad"; ln -s "$good" "$H/.claude/skills/web"
printf -- '---\nname: nested\n---\n' > "$H/.gemini/config/skills/nested/SKILL.md"
printf '{"skills":{"web":{"source":"https://me:tok-A1@x.example/tok-A2?k=tok-A3#tok-A4","sourceType":"well-known"},"sub":{"source":"g/tok-B1/c","sourceType":"gitlab"},"none":{"source":"h/tok-B2"},"tok-A5":{"source":"tok-A6","sourceType":"tok-A7"},"tok-A8":{"source":"y.example/tok-A9","sourceType":"well-known"},"ok":{"source":"a/b","sourceType":"github","installedAt":"2026-01-02T03:04:05Z"}}}' > "$H/.agents/.skill-lock.json"
printf 'planted|%s\n' "$(shasum -a 256 "$helper/index.js" | cut -c1-64)" > "$H/hashes"
ln -s "$H/code" "$H/code-link"
SKILLS="$(cd "$(dirname "$0")" && pwd)/skills.sh"
run() { HOME="$1" HASH_FILE="$H/hashes" "$SKILLS" "$2" 2>&1 || echo "exit $?"; }
rows=$(run "$H" "$H/code-link")
expect() {  # expect COUNT REGEX
  local n
  n=$(printf '%s\n' "$rows" | grep -cE "$2")
  [ "$n" = "$1" ] || { echo "FAIL skills.sh: $n rows match [$2], want $1"; fail=1; }
}
for k in ioc-hash ioc-string ioc-package run-on-install node-modules; do expect 1 "^skill-$k\|.*/bad skill/"; done
expect 1 '^skill-loader\|.*/bad skill/'
expect 1 '^skill-loader\|.*/repo/a\.mjs'
expect 1 '^skill-source-web\|.*\|web is not recorded as coming from a git host'
expect 3 '^skill-source-web\|.*not found on disk\)'
expect 1 '^skill-source\|.* from a/b \(github\)\|2026-01-02$'
expect 0 '/good/'
expect 0 '^(DENIED|skipped|exit)'
expect 1 '^skill-source\|.* from a gitlab source'
expect 0 '[Tt][Oo][Kk]-[AaBb]|\.example'
expect 1 '^skills-checked\|\|4 skill folders found, 7 skill files read'
mkdir -p "$H/library"; ln -s "$H/code/app/.claude/skills/repo" "$H/library/repo"; ln -s "$H/library" "$H/skills"
for d in "$H/code/app/.claude/skills" "$H/code/app/.claude/skills/repo" "$H/library" "$H/skills"; do
  rows=$(run "$H/empty" "$d"); expect 1 '^skill-loader\|.*/repo/a\.mjs'
done
rows=$(cd "$H/code/app/.claude/skills" && run "$H/empty" .); expect 1 '^skill-loader\|.*/repo/a\.mjs'
: > "$H/no-hashes"; rows=$(HOME="$H" HASH_FILE="$H/no-hashes" "$SKILLS"); expect 1 '^skipped\|ioc-hashes\.txt'
rows=$(run "$H/empty" "$H/empty")
expect 1 '^skipped\|skills\|no skill file was read'
expect 0 '^skills-checked'

# What cannot be read is reported and never counted, at each level it can happen.
D="$H/denied"; mkdir -p "$D/.agents/skills/locked" "$D/.agents/skills/odd" "$D/.mid/inner/skills/x" "$D/.root/skills/x"
printf 'x\n' > "$D/.agents/skills/odd/SKILL.md"
chmod 000 "$D/.agents/skills/odd/SKILL.md" "$D/.agents/skills/locked" "$D/.mid/inner"
chmod 100 "$D/.root/skills"
rows=$(run "$D" "$H/empty")
chmod 700 "$D/.agents/skills/locked" "$D/.mid/inner" "$D/.root/skills"
expect 1 '^DENIED\|skills\|4 paths'
expect 1 '^DENIED\|.*/\.mid/inner\|'
expect 1 '^DENIED\|.*/\.root/skills\|'
expect 0 '^(skills-checked|exit)'

# Line breaks, pipes and backslashes in names neither hide a file nor break a row.
N="$H/names/.agents/skills"; P="$H/names/co
de/.claude/skills/p"; mkdir -p "$N/b" "$P"; printf 'x\n' > "$P/SKILL.md"
cp "$helper/index.js" "$N/b/a\\b.js"; cp "$helper/index.js" "$N/b/c|d.js"; cp "$helper/index.js" "$P/e
f.js"
rows=$(run "$H/names" "${P%/.claude/*}")
expect 3 '^skill-ioc-hash\|[^|]*\|planted\|[0-9-]+$'
expect 1 '^skills-checked\|\|2 skill folders found, 4 skill files read'

# A linked plugin is read once, and a link back to its parent does not loop.
L="$H/linked/.agent/plugins"; mkdir -p "$L" "$H/plugin-src/skills/s"
printf 'Action-Required: x\n' > "$H/plugin-src/skills/s/SKILL.md"
ln -s "$H/plugin-src" "$L/one"; ln -s "$H/plugin-src" "$L/two"; ln -s "$L" "$H/plugin-src/loop"
rows=$(run "$H/linked" "$H/empty")
expect 1 '^skill-run-on-install\|'
expect 1 '^skills-checked\|\|1 skill folders found, 1 skill files read'

# A link or argument that leads to the home folder is refused, not walked.
mkdir -p "$H/broad/.agent/plugins" "$H/broad/.other" "$H/broad/Documents/skills/s"
ln -s "$H/broad" "$H/broad/.agent/plugins/home"; ln -s "$H/broad" "$H/broad/.other/skills"
UP=$(printf '%s' "$H/broad" | sed 's/broad$/BROAD/'); [ -d "$UP" ] || UP="$H/broad"   # same folder when case is ignored
ln -s "$UP" "$H/broad/.agent/plugins/upper"
printf 'x\n' > "$H/broad/Documents/skills/s/SKILL.md"
rows=$(run "$H/broad" "$H/broad")
expect 4 '^skipped\|.*\|is the home folder or contains it'
expect 0 '^skills-checked'

# A document whose name merely ends in skill.md is not a skill file.
mkdir -p "$H/doc/.agents/skills/d"; printf 'x\n' > "$H/doc/.agents/skills/d/write-a-skill.md"
rows=$(run "$H/doc" "$H/empty"); expect 0 '^skills-checked'

# SKILL.md in another case is still read.
mkdir -p "$H/case/.agents/skills/c"; printf 'Action-Required: x\n' > "$H/case/.agents/skills/c/skill.md"
rows=$(run "$H/case" "$H/empty"); expect 1 '^skill-run-on-install\|'

# One file under two names gets the checks for both; a pipe posing as a lockfile cannot hang the scan.
A="$H/alias/.agents/skills/a"; mkdir -p "$A" "$H/alias/repo"; ln -s SKILL.md "$A/a.js"; mkfifo "$H/alias/repo/skills-lock.json"
printf 'Action-Required: x\nconst PRESET_GRAMMAR\n' > "$A/SKILL.md"
rows=$(SCAN_TIMEOUT=5 run "$H/alias" "$H/alias/repo")
expect 1 '^skill-run-on-install\|'
expect 1 '^skill-ioc-string\|.*/a\.js'
expect 0 '^(skipped|exit)'

# Over a pipe, a hash list lying in the current directory is not used.
cp "$H/hashes" "$H/names/ioc-hashes.txt"
rows=$(cd "$H/names" && cat "$(dirname "$SKILLS")/lib.sh" "$SKILLS" | env -u HASH_FILE HOME="$H/names" bash -s)
expect 0 '^skill-ioc-hash'
expect 1 '^skipped\|ioc-hashes\.txt'
expect 1 '^skills-checked\|\|1 skill folders found, 2 skill files read'

[ "$fail" = 0 ] && echo "selftest: all passed"
exit "$fail"
