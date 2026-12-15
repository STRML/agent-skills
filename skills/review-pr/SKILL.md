---
name: review-pr
description: Review incoming GitHub PRs — takes a PR number (`#N`) or prose (e.g. "review open PRs", a topic filter, or a PR queue) and delegates according to input size. Single PRs run in an isolated worktree (with a cold `v-deslop`/`v-chaos` thebees panel when non-trivial), fix simple issues, pass the merge gate, and publish/merge; multi-PR queues delegate to a headroom-aware read-only triage swarm (`SWARM.md`) before landing selected PRs.
---

# review-pr

Interactive maintainer workflow for incoming GitHub PRs. Reviews, verifies, and either posts directly on GitHub or fixes simple issues and lands the PR without bouncing a review essay back in chat — scaling execution to the input size and risk.

*(For automated, strictly read-only single-SHA webhook reviews, use [`pr-review`](../pr-review/SKILL.md) instead.)*

*(Repo-local extensions: if the active repo contains `.agents/skills/review-pr-*/SKILL.md` — e.g. `review-pr-perf` — load and apply it automatically alongside this skill whenever the PR touches its trigger paths, before approving or posting perf verdicts.)*

## Route by input size

If given prose instead of a PR number, first resolve matching open PR(s):
```bash
gh pr list --state open --json number,title,author,isDraft,labels | cat
```

- **1 PR** (`#N`, URL, or prose matching one PR): follow Sections 1–4 directly in a worktree. If `thebees panel check` flags signals or the diff is non-trivial (`>= 80` lines added or `>= 3` non-test files), load your `thebees` skill and run a cold preflight-driven diff panel (e.g. `v-executor`/`v-deslop`/`v-chaos`, `v-grounder` on docs-only diffs, `v-pentester` on `security_grep`) before fixing or posting.
- **2 PRs** (small/independent): handle sequentially with Sections 1–4, or use [SWARM.md](SWARM.md) if large or overlapping.
- **3+ PRs / PR queue / backlog triage / cross-PR overlap**: load **both** your `thebees` skill and [SWARM.md](SWARM.md) to run a persistent, strictly read-only triage swarm (using local capacity + `headroom`, plus `v-deslop`/`v-chaos` panels on non-trivial candidates), then return to Sections 1–4 for each PR the maintainer selects to verify, fix, or land.

*(If a `SWARM.md` triage card already exists for `#N` on the same head SHA, reuse its findings and go straight to worktree verification, tests, fixes, and landing.)*

---

## 1. Fetch, verify, and preflight in a worktree

1. Inspect PR metadata:
   ```bash
   gh pr view <N> --json number,title,body,author,headRefName,baseRefName,headRefOid,headRepository,headRepositoryOwner,maintainerCanModify,mergeable,mergeStateStatus,reviews,comments,files,statusCheckRollup | cat
   ```
2. Fetch `refs/pull/<N>/head` into a local branch and open an isolated worktree (e.g. `wt pr-<N> pr-<N>` or `git worktree add <worktrees-dir>/pr-<N> pr-<N>`) so the live checkout stays untouched.
3. Read the full diff and surrounding code. Build and run the repo's test suite.
4. Run the zero-LLM deterministic preflight (when `thebees` is installed):
   ```bash
   thebees panel check --base <base> --workspace . --json
   ```
   - **Clean & small** (`< 80` lines added, `<= 2` non-test files, zero `slop_signals`/`chaos_signals`/`security_grep`): proceed directly to Section 2.
   - **Non-trivial or signals fired**: **load your `thebees` skill** and run a cold cross-vendor diff panel (`thebees panel spawn --room "$R" --workspace <wt> --base <base>`). The CLI picks lenses from the preflight signals and diff size (`v-grounder` on docs-only diffs, with `deslop` only suggested unless `slop_signals` or `lines_added >= 60` fire; on code diffs, `v-executor` plus `v-deslop`, `v-chaos`, and `v-pentester` as required). On stateful, concurrency, security, or money-path PRs, pass `--stage chaos-first` to start `v-chaos` alone first (leaving the remaining `expected_lenses` pending in `thebees verdicts`), fix or triage any breaks, then re-run `thebees panel spawn` (roster-idempotent) to launch the remaining pending lenses. Let `thebees` + `headroom` pick seats dynamically (never hardcode seats or models). Retire the room with `thebees done` once verdicts are collapsed.

## 2. Triage the verdict

Sort findings (including any panel lens findings from `v-deslop` / `v-chaos` / `v-executor` / `v-grounder`) by severity and act on the right track:

| Outcome | Action |
|---|---|
| **Clean** | Run the merge gate, submit an actual GitHub PR review (`gh pr review --approve`, or `--comment` on self-authored PRs) using the PRBot persona + maintainer voice, and merge if requested. |
| **Simple fixes** (small edge-case bugs, slop/defensive guards, minor nits where a back-and-forth round wastes time) | Fix locally, run tests, and land — **don't** ask the contributor to bounce another round for tiny touch-ups. |
| **Substantive issues** (design flaws, chaos/edge-case breaks, missing tests for complex logic, large rework) | Submit an actual GitHub PR review (`gh pr review --request-changes`, never a plain `gh pr comment`) using the PRBot persona + maintainer voice. Don't dump the review in chat and wait unless there is a genuine product/scope fork for the maintainer. |
| **Product / scope fork** (unclear if the maintainer wants the feature or UX shape) | Summarize the fork in 2–3 lines and ask before posting or merging (or submit a `--comment` review flagging the open call when triaging for another maintainer). |

## 3. Landing simple fixes on a contributor PR

- **Same-repo PR (maintainer's branch):** commit and push directly to the PR branch without asking.
- **External fork PR:** check `maintainerCanModify` from step 1, then **prompt the maintainer** with a quick choice:
  1. **Commit on top** (only if `maintainerCanModify: true`): push the fix commit directly to the contributor's PR branch (`git push https://github.com/<owner>/<repo>.git HEAD:<headRefName>`), then merge the PR so the contributor keeps merged PR attribution and base never gets a broken intermediate commit.
  2. **Supersede**: either merge the PR and push a follow-up fix commit to base, or land a clean replacement commit/PR with `Co-authored-by:` credit and close PR `#N` with a link.
  3. **Post review only**: post the findings via `gh pr review` and let the contributor push the fix.

If `maintainerCanModify` is `false`, note "(not available — maintainer edits disabled)" on option 1 and default to **Supersede** vs **Post review only**.

## 4. Merge gate, publish, and cleanup

1. **Re-run headroom before the merge gate** (e.g. `headroom-inspector.sh high` or `usage --pick high` when installed) — do not reuse an earlier check from the start of a long session, and **route on its verdict** rather than hardcoding one vendor: use the winning seat's review-gate wrapper (e.g. `omp-review.sh <base> --model <claude-model>` when Claude has more headroom, `codex-review.sh <base>` when Codex wins or Claude is tight, and `acpx-review.sh deepseek <base>` only when both are capped). Address any real findings before merging.
2. **Submit actual GitHub PR reviews (PRBot persona + maintainer voice)**: always create a real GitHub review via `gh pr review <N> --approve | --request-changes | --comment --body-file <file>` — never plain `gh pr comment` (GitHub forbids `--approve`/`--request-changes` on self-authored PRs; use `--comment` there). Use the PRBot header format matching the repo's review bot (`## ✅ 🟢 APPROVED` / `## ❌ 🔴 NEEDS WORK` / `## ⛔ 🔴 DECLINED` / `## 🟡 REVIEW NOTES`, then `🤖 **<handle>-PRBot** - reviewed at head \`<sha8>\``; full mapping in [SWARM.md](SWARM.md#publishing-github-reviews-prbot-persona)) and apply your maintainer voice skill (e.g. `my-voice`, Maintainer register, if installed) to the body — verdict first, concrete `file:line` facts, hyphens (` - `) not em dashes, zero AI filler or sign-offs.
3. Submit the GitHub review, merge (if on the fix-and-merge or clean track), and remove the temporary worktree (`git worktree remove <path>`).
4. Reply in 2–4 lines with the outcome, merged/pushed SHA, and PR URL.
