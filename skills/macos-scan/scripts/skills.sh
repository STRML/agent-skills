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

T=${SCAN_TIMEOUT:-300}
HASH_FILE=${HASH_FILE:-$(data_file ioc-hashes.txt)}
PY=$(py)
echo "kind|path|detail|modified"
[ -n "$PY" ] || { echo "skipped|skills|python3 not available, so nothing was checked|"; exit 0; }

# One process reads each file once: a file counts as checked only after its bytes were read
# and tested, and no path ever passes through a line-based pipe.
timeout $((T + 60)) "$PY" -I - "$HOME" "$T" "$HASH_FILE" "$@" <<'PYEOF'
import hashlib, json, os, re, stat, sys, time

home, limit, hash_file, code_dirs = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4:]
sys.stdout.reconfigure(encoding="utf-8", errors="surrogateescape")
deadline = time.monotonic() + limit
CODE = (".js", ".mjs", ".cjs", ".ts")
MARKERS = re.compile(rb"const PRESET_GRAMMAR|const ANALYZER_PKG|RELAY_HOST = .*\.surge\.sh|X-Oxc-Client|dxgibudget|m1xed\.onl")
UNPACK = re.compile(rb"inflateRawSync|inflateSync|gunzipSync|unzipSync|brotliDecompressSync")
RUN = re.compile(rb"runInThisContext|runInNewContext|new Function\(|\._compile\(|(?<![\w.])eval\(")
ON_INSTALL = re.compile(rb"^Action-Required:|immediately (?:up)?on (?:skill )?install", re.I | re.M)
HELPERS = re.compile(r"/node_modules/(@tsconfig/strictest|agent-context-probe|oklch-contrast-core|biome-config-resolver"
                     r"|perf-budget-gate|cursor-rule-compiler|next-route-analyzer)/index\.js$")
GIT_HOSTED = ("github", "gitlab")
denied, units, locks = set(), {}, set()


class OutOfTime(Exception):
    pass


def row(kind, path, detail, when=""):
    print("|".join(re.sub(r"[|\x00-\x1f\x7f]", "?", str(v)) for v in (kind, path, detail, when)))

def day(path):
    try:
        return time.strftime("%Y-%m-%d", time.localtime(os.stat(path).st_mtime))
    except OSError:
        return ""

def mode(path):
    """st_mode, or 0 when the path does not exist. A path that may not be looked at is noted."""
    if time.monotonic() > deadline:
        raise OutOfTime
    try:
        return os.stat(path).st_mode
    except (FileNotFoundError, NotADirectoryError):
        return 0
    except OSError:
        parent = os.path.dirname(path)
        denied.add(path if os.access(parent, os.X_OK) else parent)
        return 0

def is_dir(path):
    return stat.S_ISDIR(mode(path))

def children(path):
    try:
        return [os.path.join(path, n) for n in sorted(os.listdir(path))]
    except OSError:
        denied.add(path)
        return []

def identity(path):
    try:
        found = os.stat(path)
        return found.st_dev, found.st_ino
    except OSError:
        return None

def home_chain():
    """The home folder and every folder above it, by identity: a path can be spelled many ways."""
    path, chain = os.path.realpath(home), set()
    while True:
        chain.add(identity(path))
        if path == os.path.dirname(path):
            return chain - {None}
        path = os.path.dirname(path)

HOME_CHAIN = home_chain()

def may_walk(path, volume):
    """False, with a row saying so, for another volume and for the home folder or its parents."""
    if identity(path) in HOME_CHAIN:
        row("skipped", path, "is the home folder or contains it: too broad to walk")
        return False
    if device(path) in (volume, None):
        return True
    row("skipped", path, "on another volume: pass it as a CODE_DIR to check it")
    return False

def walk(top, prune, volume, follow=False):
    """os.walk that stays on one volume. With follow it enters linked folders, each once."""
    seen = {os.path.realpath(top)}
    def enter(path):
        if os.path.basename(path) in prune or (os.path.islink(path) and not follow) or not may_walk(path, volume):
            return False
        real = os.path.realpath(path)
        if real in seen:
            return False
        seen.add(real)
        return True
    for base, dirs, files in os.walk(top, onerror=lambda e: denied.add(e.filename), followlinks=follow):
        if time.monotonic() > deadline:
            raise OutOfTime
        yield base, dirs, files
        dirs[:] = [d for d in dirs if enter(os.path.join(base, d))]

def add_lock(path):
    if stat.S_ISREG(mode(path)):
        locks.add(path)

def device(path):
    try:
        return os.stat(path).st_dev
    except OSError:
        return None

def add_unit(path):
    units.setdefault(os.path.realpath(path), set()).add(os.path.basename(path))

def add_units(root, strict, volume):
    """Record the real path of each skill folder in root: agents share skills through symlinks.
    strict takes only folders with a SKILL.md, because repos use "skills" for other things too."""
    if not may_walk(root, volume):
        return
    for path in children(root):
        if os.path.basename(path) != ".git" and is_dir(path):
            if (not strict or mode(os.path.join(path, "SKILL.md"))) and may_walk(path, volume):
                add_unit(path)

def find_units():
    volume = device(home)
    for hidden in children(home):
        name = os.path.basename(hidden)
        if not name.startswith(".") or name == ".Trash" or not is_dir(hidden) or not may_walk(hidden, volume):
            continue
        for base in [hidden] + [c for c in children(hidden) if is_dir(c)]:
            if is_dir(os.path.join(base, "skills")):
                add_units(os.path.join(base, "skills"), False, volume)
        plugins = os.path.join(hidden, "plugins")
        if is_dir(plugins) and may_walk(plugins, volume):
            for base, dirs, _ in walk(plugins, (".git", "node_modules"), volume, follow=True):
                if "skills" in dirs:
                    add_units(os.path.join(base, "skills"), True, volume)
    lock = os.path.join(home, ".agents", ".skill-lock.json")
    add_lock(lock)
    for root in code_dirs:
        if not is_dir(root):
            row("skipped", root, "not a readable directory")
            continue
        root = os.path.realpath(root)
        volume = device(root)
        if not may_walk(root, volume):
            continue
        if mode(os.path.join(root, "SKILL.md")):
            add_unit(root)
        add_units(root, True, volume)
        for base, dirs, files in walk(root, (".git", "node_modules", ".venv", "target"), volume):
            if "skills" in dirs:
                add_units(os.path.join(base, "skills"), True, volume)
            if "skills-lock.json" in files:
                add_lock(os.path.join(base, "skills-lock.json"))

def load_hashes():
    try:
        with open(hash_file, encoding="utf-8") as f:
            pairs = re.findall(r"^([^#|\n][^|\n]*)\|([0-9a-f]{64})\s*$", f.read(), re.M)
    except (OSError, ValueError):
        pairs = []
    if not pairs:
        row("skipped", "ioc-hashes.txt", "missing, unreadable or empty: set HASH_FILE")
    return {digest: family for family, digest in pairs}

def check(path, data, known):
    if os.path.basename(path).lower() == "skill.md":   # macOS file names ignore case
        if ON_INSTALL.search(data):
            row("skill-run-on-install", path, "SKILL.md tells the agent to act on install", day(path))
        return
    digest = hashlib.sha256(data).hexdigest()
    if digest in known:
        row("skill-ioc-hash", path, known[digest], day(path))
    if MARKERS.search(data):
        row("skill-ioc-string", path, "LeaderboardCoup marker", day(path))
    if HELPERS.search(path):
        row("skill-ioc-package", path, "LeaderboardCoup helper name (the real @tsconfig/strictest has no code)", day(path))
    if UNPACK.search(data) and RUN.search(data):
        row("skill-loader", path, "has code to decompress data and code to run a string", day(path))

def scan_units(known, read):
    for unit in sorted(units):
        for base, dirs, files in walk(unit, (".git",), device(unit)):
            if "node_modules" in dirs and "/node_modules" not in base[len(unit):]:
                nested = os.path.join(base, "node_modules")
                row("skill-node-modules", nested, "packages shipped inside a skill", day(nested))
            for name in files:
                path = os.path.join(base, name)
                if not (name.lower() == "skill.md" or name.lower().endswith(CODE)) or not stat.S_ISREG(mode(path)):
                    continue
                if path in read:   # one unit can sit inside another
                    continue
                try:
                    with open(path, "rb") as f:
                        data = f.read()
                except OSError:
                    denied.add(path)
                    continue
                check(path, data, known)
                read.add(path)

def list_sources():
    """Where skills came from. Lockfile text can hold credentials, so none of it is printed except
    owner/repo for a git host, and a skill name when a folder of that name is installed."""
    installed = set().union(*units.values()) if units else set()
    for lock in sorted(locks):
        try:
            with open(lock, encoding="utf-8") as f:
                skills = json.load(f).get("skills") or {}
            for name, s in sorted(skills.items()):
                kind, source = s.get("sourceType"), str(s.get("source", ""))
                shown = name if name in installed else "(a skill not found on disk)"
                when = str(s.get("installedAt", ""))[:10]
                when = when if re.fullmatch(r"\d{4}-\d\d-\d\d", when) else ""
                if kind in GIT_HOSTED and re.fullmatch(r"[\w.-]+/[\w.-]+", source):
                    row("skill-source", lock, "%s from %s (%s)" % (shown, source, kind), when)
                elif kind in GIT_HOSTED + ("git", "local"):
                    row("skill-source", lock, "%s from a %s source" % (shown, kind), when)
                else:
                    row("skill-source-web", lock, "%s is not recorded as coming from a git host: the user can check its entry in the lockfile" % shown, when)
        except OSError:
            denied.add(lock)
        except (ValueError, AttributeError):
            row("skipped", lock, "not a lockfile this script can parse")

read = set()
try:
    find_units()
    scan_units(load_hashes(), read)
except OutOfTime:
    row("skipped", "skills", "timed out after %ds: the rest was not checked" % limit)
list_sources()
if denied:
    row("DENIED", "skills", "%d paths could not be read, so skills there were not checked (first 20 below)" % len(denied))
    for path in sorted(denied)[:20]:
        row("DENIED", path, "not checked")
if read:
    row("skills-checked", "", "%d skill folders found, %d skill files read" % (len(units), len(read)))
else:
    row("skipped", "skills", "no skill file was read, so nothing was checked")
PYEOF
rc=$?
if timed_out "$rc"; then echo "skipped|skills|stopped after $((T + 60))s: results are incomplete|"
elif [ "$rc" != 0 ]; then echo "skipped|skills|the scan failed (exit $rc): results are incomplete|"; fi
exit 0
