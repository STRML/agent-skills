# Multi-PR Swarm Triage (`review-pr` queue mode)

Triage and audit a multi-PR queue (3+ open PRs, or overlapping PRs) with a **persistent, strictly read-only `thebees` room**. Combine local inference capacity for bulk diff reading with `headroom`-driven cloud seat selection and cold `v-deslop` / `v-chaos` panel verification — never hardcode which harness, account, or model to use.

## Prerequisites — load these skills first

Before creating a swarm, **MUST read**:
1. Your `thebees` skill (e.g. `~/.agents/skills/thebees/SKILL.md` or `~/.gemini/config/skills/thebees/SKILL.md`) — room lifecycle, `thebees panel check` / `thebees panel spawn`, local slot sizing, `thebees wait` presence rules, and cleanup.
2. Your `headroom` skill (e.g. `~/.agents/skills/headroom/SKILL.md`) — dynamic seat/subscription selection (`usage --scores`, `headroom-inspector.sh`, reserve floors, expiring windows).
3. Any repo-local extension skill matching `.agents/skills/review-pr-*/SKILL.md` (e.g. `.agents/skills/review-pr-perf/SKILL.md`): automatically run its security preflight/quorum and hardware perf gate on qualifying PRs before posting `APPROVE` or finalizing perf verdicts (or report `"regression gate not run: <reason>"` if a host/approval is unavailable).

## 1. Size local capacity and cloud headroom (never hardcode seats)

Run:
```bash
usage --scores
headroom-inspector.sh high     # or: usage --pick high
headroom-inspector.sh medium   # or: usage --pick medium
thebees local
thebees doctor
thebees rates
```

Use local and cloud capacity smartly instead of hardcoding any account, harness, or model ID:
- **First-pass readers (sharded by theme)**: check `thebees local` for free local slots (e.g. `omp-studio` or other `local: true` seats). Use `thebees --room "$R" local prefer` and size local reader shards to available free local slots (typically up to 8 concurrent workers when local inference is healthy and has capacity) so bulk diff reading costs $0 cloud quota. Spill overflow shards — or all shards if local is down/saturated — to cloud seats chosen dynamically by `thebees spawn --role simple` / `--role worker` (which weighs `usage --scores` and `thebees rates` automatically).
- **Verifiers / escalation desks (1–2 seats)**: let `thebees spawn` pick dynamically via `--role verifier` (for large/architectural/fixable PRs) and `--role verifier-lite` (optional on big queues, for small/UI/close candidates) against `usage --scores` + `config.yaml`, keeping verifiers cross-vendor from the readers and respecting configured headroom policies (reserve floors, draining expiring windows before freshly reset ones). Only pass `--harness` / `--model` if overriding a broken probe.
- **Cold panel lenses**: spawned via `thebees panel spawn` (Step 4 below), which selects lenses from the preflight and picks cross-vendor seats automatically from `usage --scores` and `config.yaml`.
- **Coordinator conservation**: route reader handoffs `--to <verifier>` (never `--to coordinator`) so the coordinator wakes only on verifier completions, unresolved escalations, or crashes.

If any seat fails auth or probe checks, see [Troubleshooting Seats](#troubleshooting-seats).

## 2. Snapshot PR refs & GitHub metadata

Single fast pass, read-only on the working tree (pass `--prs <N1> <N2> ...` when prose narrows the queue to a subset):
```bash
python3 ~/.agents/skills/review-pr/scripts/fetch-prs.py \
  --repo <owner>/<repo> --workspace "$PWD" --out-dir .tmp/pr-triage
```
Fetches `origin/<base>` + `refs/pr/<N>` and writes `.tmp/pr-triage/index.json` + `.tmp/pr-triage/pr-<N>.json` (including `maintainerCanModify`) so read-only verifiers and readers inspect diffs via `git diff origin/<base>...refs/pr/<N>` without touching the live checkout or hammering the GitHub API.

## 3. Shard PRs, write briefs, and launch the persistent room

1. **Shard by theme**: assign 2–5 related PRs per reader, keeping overlapping or potentially superseding PRs on the **same** worker so overlap/pairing checks happen in one context window.
2. **Write `.tmp/pr-triage/briefs/RUBRIC.md` + per-seat briefs**:
   - Enforce **strictly read-only** on GitHub and git working tree for workers/verifiers (workers never merge, close, comment, review, push, or checkout — only the coordinator submits verified GitHub PR reviews in Step 5).
   - Route reader handoffs `--to <verifier>` so the coordinator wakes only on verifier `--kind done`, unresolved `--kind question` escalations, or worker crashes (`--kind system` / `blocked`).
   - Draft review bodies in the PRBot persona (below) + plain, direct maintainer voice (applying your voice skill such as `my-voice` if installed — verdict first, concrete `file:line` facts, hyphens ` - ` not em dashes, no AI filler).
3. **Open persistent room & spawn seats**:
   ```bash
   R="pr-triage-<repo-slug>"
   thebees --room "$R" title "<repo> PR Triage & Review"
   thebees --room "$R" join --as coordinator --role coordinator --harness <harness> --model <model> --workspace "$PWD"
   thebees --room "$R" local prefer   # when local inference is healthy
   # Spawn dynamically picked verifier desk(s) first (--role verifier / --role verifier-lite),
   # then reader shards (--role simple / --role worker — omit --harness/--model so thebees + headroom route them).
   ```
   Print `thebees board --room "$R"` immediately and arm a background `thebees --room "$R" wait --as coordinator --wake-kinds question,verdict,done,system,blocked --timeout 1800`.

## 4. Cold `v-deslop` & `v-chaos` panel pass on non-trivial candidates

First-pass triage cards find scope, overlap, and obvious defects; before marking a **non-trivial** PR `MERGE_READY` or finalizing a `FIX_BEFORE_MERGE` list, run the `thebees` diff-verification lenses on it:
1. Check size & signals (for any PR that looks `MERGE_READY`, `MERGE_AFTER_HW_RUN`, or `FIX_BEFORE_MERGE` with `>= 80` lines added, `>= 3` non-test files, or security/stateful code):
   - Check out a detached worktree under your worktrees directory (`git worktree add --detach <worktrees-dir>/pr-<N> refs/pr/<N>`, or `wt pr-<N> refs/pr/<N>`) and run `thebees panel check --base <base> --workspace <wt> --json`, then:
     ```bash
     thebees panel spawn --room "$R" --workspace <wt> --base <base> --track "PR #<N>"
     ```
     For stateful, concurrency, security, or money-path PRs, pass `--stage chaos-first` to start `v-chaos` alone first (leaving the remaining `expected_lenses` pending in `thebees verdicts`); once `v-chaos` finishes (or after fixing breaks), re-run `thebees panel spawn` with the same flags (roster-idempotent) to start the remaining pending lenses.
   - `thebees panel spawn` re-runs headroom live via `picker:` / `thebees headroom` on every automatic spawn (omit `--harness`/`--model`), creates immutable per-SHA detached checkouts, and picks cold cross-vendor lenses from the preflight signals and diff size (`v-grounder` on docs-only diffs, with `deslop` only suggested unless `slop_signals` or `lines_added >= 60` fire; on code diffs, `v-executor` plus `v-deslop`, `v-chaos`, and `v-pentester` as required by the preflight).
   - If you also run a standalone merge-gate script in Section 4 after a long triage session, re-run `headroom-inspector.sh high` right before it and route to the winning vendor's gate rather than hardcoding one lane.
2. Skip the panel on tiny/obvious PRs (`< 80` lines added, `<= 2` non-test files, zero `panel check` signals) or clear `CLOSE` / `DRAFT` / `SUPERSEDED` PRs.
3. Fold panel lens findings (e.g. `v-deslop` / `v-chaos` / `v-executor` / `v-grounder`) into the PR's triage card (and downgrade `MERGE_READY` → `FIX_BEFORE_MERGE` if blockers surface). Clean up temporary detached worktrees afterward (`thebees panel clean --room "$R" --repo "$PWD"` when done with panels).

## 5. Synthesize, submit PRBot reviews, keep warm, and hand off to landing

- Merge verified cards (plus any `v-deslop` / `v-chaos` panel verdicts) into one actionable triage table grouped by decision (`MERGE_READY`, `MERGE_AFTER_HW_RUN`, `FIX_BEFORE_MERGE`, `MERGE_IF_WANTED`, `WAIT_AUTHOR`, `CLOSE`, `SUPERSEDED_BY_<M>`) with exact `file:line` findings, `maintainerCanModify` status for fixable external PRs, cross-PR overlap/pairing notes, and drafted PRBot review bodies.
- **Submit actual GitHub PR reviews** (`gh pr review --approve | --request-changes | --comment`, never plain `gh pr comment`) from the coordinator once verified (and after Step 4 `v-deslop`/`v-chaos` panels on non-trivial candidates) using the PRBot persona below. Skip any PR where your handle already posted an equivalent review on the exact same `headRefOid` with no new findings. Do **not** merge or close PRs unless the maintainer explicitly asked.
- **Leave the room alive** (do not run `thebees done` unless asked to retire it) so re-audits on pushed PR heads reuse warm context:
  ```bash
  python3 ~/.agents/skills/review-pr/scripts/fetch-prs.py --repo <owner>/<repo> --workspace "$PWD" --out-dir .tmp/pr-triage --prs <N1> <N2>
  thebees send --room "$R" --from coordinator --to <reader> "PR #<N> pushed new head <sha>; re-audit delta and hand off to <verifier>"
  ```
- **Landing handoff**: when the maintainer picks PRs from the table to test, fix, or merge, switch to the single-PR flow in [SKILL.md](SKILL.md) (Sections 1–4) and pass the verified triage card + head SHA so it checks out a worktree, runs tests, applies simple fixes (prompting commit-on-top vs. supersede on external forks), passes the merge gate, and publishes.

---

## Publishing GitHub Reviews (PRBot Persona)

Always create **actual GitHub PR reviews** (`gh pr review <N> --repo <owner>/<repo> --approve|--request-changes|--comment --body-file <file>`), never plain issue comments (`gh pr comment`). Only the coordinator publishes reviews after verifier + panel sign-off; reader/verifier seats stay strictly read-only on GitHub.

| Verdict | `gh pr review` flag | PRBot Header |
|---|---|---|
| `MERGE_READY` | `--approve` (`--comment` on self-authored PRs) | `## ✅ 🟢 APPROVED` + `🤖 **<handle>-PRBot** - reviewed at head \`<sha8>\`, no blockers found.` |
| `MERGE_AFTER_HW_RUN` | `--comment` | `## 🟡 APPROVED (PENDING HARDWARE RUN)` + `🤖 **<handle>-PRBot** - reviewed at head \`<sha8>\`, code clean; needs real-hardware verification.` |
| `MERGE_IF_WANTED` | `--comment` | `## ✅ 🟢 CLEAN (MAINTAINER CALL)` + `🤖 **<handle>-PRBot** - reviewed at head \`<sha8>\`, code clean; product/scope call for maintainer.` |
| `FIX_BEFORE_MERGE` | `--request-changes` (`--comment` on self-authored PRs) | `## ❌ 🔴 NEEDS WORK` + `🤖 **<handle>-PRBot** - code review at head \`<sha8>\`` |
| `WAIT_AUTHOR` | `--request-changes` (open code defects) or `--comment` (awaiting reply/screenshot/rebase) | `## ❌ 🔴 NEEDS WORK` or `## 🟡 WAITING ON AUTHOR` + `🤖 **<handle>-PRBot** - code review at head \`<sha8>\`` |
| `CLOSE` / `SUPERSEDED_BY_<M>` | `--request-changes` (declined code) or `--comment` (stale draft / superseded) | `## ⛔ 🔴 DECLINED` or `## 🧹 RECOMMEND CLOSE` + `🤖 **<handle>-PRBot** - code review at head \`<sha8>\`` |

Rules for every published review:
- Pin the exact reviewed commit (`<sha8>`) in the header so subsequent pushes are unambiguous.
- Apply your maintainer voice skill (`my-voice`, Maintainer register): verdict first, concrete numbered `file:line` findings (`1.`, `2.`, ...), hyphens (` - `) not em dashes, zero AI filler or sign-offs.
- Never `--approve` a non-trivial PR (`>= 80` lines added, `>= 3` non-test files, or stateful/security) without running Step 4 (`v-deslop`/`v-chaos`) first, or without green CI / required hardware run.
- Check `pr-<N>.json` `reviews` before posting: skip if your handle already submitted a review on the exact same `headRefOid` with no new findings.
- When posting inline line-level findings alongside a review summary, use `gh api repos/<owner>/<repo>/pulls/<N>/reviews` with `commit_id`, `event` (`APPROVE`/`REQUEST_CHANGES`/`COMMENT`), `body`, and `comments[]`.

---

## Verdict Taxonomy

- `MERGE_READY` - clean, tests/CI good, no blockers (and `v-deslop`/`v-chaos` passed if non-trivial).
- `MERGE_AFTER_HW_RUN` - code looks clean/approved partial, needs real-hardware verification.
- `MERGE_IF_WANTED` - clean small feature; pure product/scope call for maintainer.
- `FIX_BEFORE_MERGE` - concrete, fixable defects with exact `file:line` citations and minimal fix plan.
- `WAIT_AUTHOR` - open review comments, missing screenshot/evidence, or author mid-iteration.
- `CLOSE` - stale draft, declined design, or dead-end; include a 2–3 line plain, respectful close note.
- `SUPERSEDED_BY_<M>` - concrete file/symbol overlap confirms PR `#M` supersedes it.

## Per-PR Triage Card Template

Include in `.tmp/pr-triage/briefs/RUBRIC.md`:

```markdown
### PR #<N>: <title> (<author>, +<add>/-<del>)
- **Head SHA**: `<sha>` | **State**: open/draft | **Mergeable**: <status> | **MaintainerCanModify**: true/false | **CI**: pass/fail/pending (<details>)
- **Recommended Verdict**: <verdict> | **Panel (`v-deslop`/`v-chaos`)**: pass / changes_needed / skipped (small)
- **Confidence**: high | medium | low (escalated to verifier: yes/no)
- **Summary & Delta Since Snapshot**: 2-3 sentences + any commits/replies newer than prior notes.
- **Findings** (concrete `file:line` citations only; "None" if clean):
  - [BLOCKER|MAJOR|MINOR|NIT] `path/to/file:123` - <exact issue and impact>
- **Cross-PR Overlap / Pairing**: <conflicts, supersedes, or must-merge-with PR #s, or "None">
- **Action for Maintainer**: 1-2 lines (+ 2-3 line draft comment for CLOSE / FIX_BEFORE_MERGE).
```

## Troubleshooting Seats

1. **Local `omp-studio` returns 401 (`missing or invalid API key`)**:
   - Check `~/.omp/profiles/swarm-local/agent/models.yml`: local `mlx-serve` requires the Keychain key (`apiKey: "!security find-generic-password -s studio-mlx-serve -w"`).
   - Keep `compat:` (`thinkingFormat: qwen`, `reasoningDisableMode: qwen-enable-thinking-false`, `replayReasoningContent: true`, `qwenPreserveThinking: true`, `qwenTemplateReasoningEffort: true`) and `thinking: { mode: effort, efforts: [high], requiresEffort: false }` so prefix caching stays warm.
   - Keep GitHub write commands denied in `~/.omp/profiles/swarm-local/agent/config.yml` (`gh pr merge*`, `gh pr close*`, `gh pr review*`, `gh pr comment*` -> `approval: deny`).
   - `thebees` requires `seats.<local>.launcher` (if set) to be a single binary word, not `[env, ...]`; omit `launcher` on `omp-studio`.
2. **Claude seat blocked (`Not logged in · Please run /login`) when spawned from a custom-`HOME` wrapper**:
   - Wrappers that override `HOME` (e.g. secondary harness profiles) hash `CLAUDE_CONFIG_DIR="$HOME/.claude-*"` to a different macOS Keychain entry.
   - In `~/.config/thebees/config.yaml`, pin `HOME=/Users/<user>` in the Claude seat launchers (`env HOME=/Users/<user> ...`), then run `thebees unblock <seat> && thebees doctor`.
