<p align="center">
  <img src="assets/logo.png" alt="agent-skills" width="100%" />
</p>

18 coding-agent skills and 2 slash commands I actually use across Claude Code, Codex, OMP, and agy. Everything here is MIT-licensed. Symlink what earns its keep; ignore the rest.

## Install

```bash
git clone git@github.com:STRML/agent-skills.git

# Skills -> ~/.agents/skills/ (or your harness's skills directory)
ln -s "$(pwd)/agent-skills/skills/deslop" ~/.agents/skills/deslop

# Slash commands -> ~/.claude/commands/ (or your harness's commands directory)
ln -s "$(pwd)/agent-skills/commands/code-cleanup.md" ~/.claude/commands/code-cleanup.md
```

Slash commands load immediately. Most harnesses pick up new skills after a session restart.

<p align="center">
  <img src="assets/overview.png" alt="agent-skills architecture and workflow overview" width="100%" />
</p>

## Review and PRs

| Name | Type | What it does | Needs |
|---|---|---|---|
| [`review-pr`](skills/review-pr/SKILL.md) | skill | Interactive maintainer PR workflow: single-PR worktree verify/fix/merge loop, or multi-PR `thebees` triage room ([`SWARM.md`](skills/review-pr/SWARM.md)) | `gh`, `python3` (`thebees` optional) |
| [`pr-review`](skills/pr-review/SKILL.md) | skill | Read-only single-SHA PR review for webhook routines: prompt-injection guards, four lenses, one structured verdict ([setup](skills/pr-review/SETUP.md)) | `gh` |
| [`cr-check`](skills/cr-check/SKILL.md) | skill | Fetch, wait on, or re-trigger a CodeRabbit review; strips analysis chains and prompt blocks down to <5 KB of findings | `gh`, `jq` |
| [`coderabbit-new`](skills/coderabbit-new/SKILL.md) | skill | Take a PR to CodeRabbit `APPROVED` by clearing actionable comments, nitpicks, and duplicates round after round via `cr-check` | `cr-check` |
| [`/check-pr-reviews`](commands/check-pr-reviews.md) | command | Read every human and bot comment on the current branch's PR, verify against current code, fix valid items, report skips | `gh` |

## Code quality and deep work

| Name | Type | What it does | Needs |
|---|---|---|---|
| [`deslop`](skills/deslop/SKILL.md) | skill | Strip AI tells, dead code, comment noise, diary prose, and defensive/abstraction bloat from a diff, file, or doc | `git` (`thebees` optional) |
| [`ambition`](skills/ambition/SKILL.md) | skill | Measurement-ratcheted campaigns on a real repo: `100x` speedups, `halve` a subsystem, `bug-properties`, or `invariants` | `git` |
| [`fanout`](skills/fanout/SKILL.md) | skill | Map the repo once, launch staggered forked lenses from a preset (`review`, `cleanup`, `simplify`, `security`), triage in one place | forked subagents |
| [`/code-cleanup`](commands/code-cleanup.md) | command | Run `fanout`'s 8-lens `cleanup` preset and apply fixes one verified commit per concern | `fanout` |
| [`scan-diff`](skills/scan-diff/SKILL.md) | skill | Cheap Haiku first-pass bug and security scan of the current git diff; skips style and formatting | `git` |
| [`commit-and-verify`](skills/commit-and-verify/SKILL.md) | skill | Check repo hooks, secrets, and debug leftovers, stage selectively, write a Conventional Commit; pushes only when asked | `git` |
| [`visual-css-refinement`](skills/visual-css-refinement/SKILL.md) | skill | Before/after screenshot loop for CSS and UI work across responsive breakpoints | browser screenshot tool |

## Memory and session lifecycle

| Name | Type | What it does | Needs |
|---|---|---|---|
| [`update-codemaps`](skills/update-codemaps/SKILL.md) | skill | Generate or incrementally refresh token-lean architecture maps in `codemaps/` (<=120-line router, <=40 KB total) with 11 language references | `git` (`graphify` optional) |
| [`recall`](skills/recall/SKILL.md) | skill | Search past Claude Code, OMP, Codex, and agy sessions via local SQLite + FTS5 (`list`, `fts`, `read`, `sql`) | [`search-sessions`](https://github.com/sinzin91/search-sessions) |
| [`compound`](skills/compound/SKILL.md) | skill | Distill a hard-won fix's root cause into `AGENTS.md` / `CLAUDE.md`, `docs/adr/`, or global rules | none |
| [`session-learnings`](skills/session-learnings/SKILL.md) | skill | Capture non-obvious session gotchas into `AGENTS.md` / `CLAUDE.md` before `/clear` or compaction | none |
| [`session-close-sweep`](skills/session-close-sweep/SKILL.md) | skill | End-of-session audit: check open GitHub issues against `origin/main` and prod, inspect git state and worktrees, flag drifted docs | `gh`, `git` |
| [`progress-dashboard`](skills/progress-dashboard/SKILL.md) | skill | Live local HTML status page (`dash.py`, 10s refresh) for long runs: tasks, dependency flow, open questions with defaults, blockers | `python3` (stdlib) |
| [`migrate-to`](skills/migrate-to/SKILL.md) | skill | Fork a live Claude Code session (repo, dirty files, `.env`, transcript) onto another host over SSH + tmux + cmux | `cmux`, `jq`, `tmux`, `rsync` |

## Host audit

| Name | Type | What it does | Needs |
|---|---|---|---|
| [`macos-scan`](skills/macos-scan/SKILL.md) | skill | Read-only Mac audit: autostart persistence, TCC permissions, browser extensions, network listeners, 55 malware paths, offline OSV/KEV package checks, unused apps, allocated disk space | macOS, `bash`, `python3` |

## Under the hood

Notes on the skills with real architecture, hard budgets, or measured benchmarks.

### `deslop`

Targets five buckets: AI-tell prose and narrated comments, low-signal/stale comments (delete "what" docstrings and unverified control-flow comments by default; keep only terse *why* invariants, non-obvious mechanics, boundary contracts, and load-bearing pragmas), review-round diary artifacts, unused code and debug leftovers, and speculative `try/catch` or 1:1 wrapper bloat. When `thebees` is installed, it starts from `thebees panel check --json` (`slop_signals`). Every edit must be a net reduction in lines or review burden and verify callers before cutting.

### `ambition`

| Mode | Goal | Ratchet |
|---|---|---|
| `100x` | Compute the physics floor on production-sized workloads and delete whole layers of work | Regression test asserting the new ceiling |
| `halve` | Cut >=50% of non-test LOC across atomic green commits | E2E/contract tests locked before deleting |
| `bug-properties` | Mine `git log --grep="fix"` into generalized property/differential tests | Mutation proof that reverting the fix fails the test |
| `invariants` | Hunt counterexamples to unstated cross-boundary assumptions | Ledger: Fixed, Proven in types, or Guarded |

With no mode argument, it inspects the repo and proposes the top 2-3 bets with rough ceilings before editing.

### `fanout` and `/code-cleanup`

```
your session: recon -> map of the repo in context (cached prefix)
                +-> fork 1          (warms prompt cache)
                +-> forks 2..N      (read shared prefix, write $TMPDIR/fanout/<run>/)
your session: deduplicate -> verify against code -> rank, or apply one concern per commit
```

Measured on `react-grid-layout` (~70K tokens, Sonnet 5.5 medium) against reverted historical fixes ([`skills/fanout/bench/README.md`](skills/fanout/bench/README.md)):

| Configuration | Real issues / run | Cost / run | $ / issue |
|---|---:|---:|---:|
| Single agent, all lenses | 11 | $0.79 | $0.072 |
| 4 fresh agents, method lenses | 23 | $3.08 | $0.134 |
| **4 staggered forks, method lenses** | **30** | **$1.82** | **$0.061** |

Launching fork 1 first and forks 2..N in the next message dropped each later fork's first-request cache write from ~154K tokens to <1K (6.4x reduction, cutting an identical 4-fork run from $3.78 to $1.71). Across presets on ~70K tokens, `cleanup` (8 forks) produced 45 valid proposals per run vs. 1.5 for one agent at a third of the cost per proposal. Below roughly 30K tokens (`DVNA` ~17K tokens, a 1,206-line diff), forks still find more issues at 1.8-3x the cost per issue, so the skill defaults to one agent unless you want maximum recall.

### `update-codemaps`

Enforces hard size caps so agents actually read the maps on turn 1: `codemaps/architecture.md` stays <=120 lines (~5 KB), subsystem maps stay <=180 lines (~8 KB), and the directory stays <=40 KB (<=80 KB for monorepos). Every file carries a `Base commit: <sha>` header so incremental runs only re-scan subsystems touched in `git diff <sha>..HEAD`.

### `macos-scan`

```
/macos-scan security -> posture  persistence  browsers  apps  network  history  packages
                          | one phase per area, fans out across subagents
                          v
                scripts/*.sh -> *.tsv -> verify leads -> ranked report + exact fix commands
```

Package and malware matching runs offline against pinned OSV/OpenSSF/CISA KEV data and a SHA-256-pinned `osv-scanner` binary. Nothing is uploaded, modified, or deleted without approval. Disk totals use allocated size so sparse VM images and cloud placeholders do not distort the list.

### `progress-dashboard` and `migrate-to`

- `progress-dashboard`: `scripts/dash.py` is the single locked, atomic writer (`<repo>/.dashboard/`, kept out of git) so a main session and subagents update safely at once. Answers typed in the browser flow back on the next `dash.py` call.
- `migrate-to`: `cmux session move` refuses a running Claude Code session, so `scripts/migrate-to.sh` forks the transcript under a new ID cut right before `/migrate-to`, moves the fork with dirty files, touched sibling repos, and gitignored loose files (`.env`), and resumes it in a shared `migrate` tmux session with Remote Control on. Requires identical home paths and the same Claude Code account on both hosts.

## Contributing

One skill or command per PR. Include a short rationale in the PR description covering what problem it solves and what it does not try to do.

## License

MIT
