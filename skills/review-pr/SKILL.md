---
name: review-pr
description: Review incoming GitHub PRs — takes a PR number (`#N`) or prose (e.g. "review open PRs", a topic filter, or a PR queue) and delegates according to input size. Single PRs run in an isolated worktree (with a cold `v-deslop`/`v-chaos` swarm panel when non-trivial), fix simple issues, pass the merge gate, and publish/merge; multi-PR queues delegate to a headroom-aware read-only triage swarm (`SWARM.md`) before landing selected PRs.
---

# review-pr

Interactive maintainer workflow for incoming GitHub PRs. Reviews, verifies, and either posts directly on GitHub or fixes simple issues and lands the PR without bouncing a review essay back in chat — scaling execution to the input size and risk.

*(For automated, strictly read-only single-SHA webhook reviews, use [`pr-review`](../pr-review/SKILL.md) instead.)*

## Route by input size

If given prose instead of a PR number, first resolve matching open PR(s):
```bash
gh pr list --state open --json number,title,author,isDraft,labels | cat
```

- **1 PR** (`#N`, URL, or prose matching one PR): follow Sections 1–4 directly in a worktree. If `swarm panel check` flags signals or the diff is non-trivial (`>= 80` lines added or `>= 3` non-test files), load your `swarm` skill and run cold `v-deslop` + `v-chaos` (+ `v-executor`/`v-pentester`) lenses before fixing or posting.
- **2 PRs** (small/independent): handle sequentially with Sections 1–4, or use [SWARM.md](SWARM.md) if large or overlapping.
- **3+ PRs / PR queue / backlog triage / cross-PR overlap**: load **both** your `swarm` skill and [SWARM.md](SWARM.md) to run a persistent, strictly read-only triage swarm (using local capacity + `headroom`, plus `v-deslop`/`v-chaos` panels on non-trivial candidates), then return to Sections 1–4 for each PR the maintainer selects to verify, fix, or land.

*(If a `SWARM.md` triage card already exists for `#N` on the same head SHA, reuse its findings and go straight to worktree verification, tests, fixes, and landing.)*

---

## 1. Fetch, verify, and preflight in a worktree

1. Inspect PR metadata:
   ```bash
   gh pr view <N> --json number,title,body,author,headRefName,baseRefName,headRefOid,headRepository,headRepositoryOwner,maintainerCanModify,mergeable,mergeStateStatus,reviews,comments,files,statusCheckRollup | cat
   ```
2. Fetch `refs/pull/<N>/head` into a local branch and open an isolated worktree (e.g. `wt pr-<N> pr-<N>` or `git worktree add .claude/worktrees/pr-<N> pr-<N>`) so the live checkout stays untouched.
3. Read the full diff and surrounding code. Build and run the repo's test suite.
4. Run the zero-LLM deterministic preflight (when `swarm` is installed):
   ```bash
   swarm panel check --base <base> --workspace . --json
   ```
   - **Clean & small** (`< 80` lines added, `<= 2` non-test files, zero `slop_signals`/`chaos_signals`/`security_grep`): proceed directly to Section 2.
   - **Non-trivial or signals fired**: **load your `swarm` skill** and run a cold cross-vendor diff panel (`swarm panel spawn --room "$R" --workspace <wt> --base <base>`, using `--stage chaos-first` on stateful/concurrency/security/money-path PRs) so `v-deslop`, `v-chaos`, `v-executor` (and `v-pentester` on `security_grep`) audit the PR before you decide what to fix or post. Let `swarm` + `headroom` pick seats dynamically (never hardcode seats or models). Retire the room with `swarm done` once verdicts are collapsed.

## 2. Triage the verdict

Sort findings (including any `v-deslop` / `v-chaos` / `v-executor` findings) by severity and act on the right track:

| Outcome | Action |
|---|---|
| **Clean** | Run the merge gate, merge if requested, and post a short review/merge comment directly on GitHub. |
| **Simple fixes** (small edge-case bugs, slop/defensive guards, minor nits where a back-and-forth round wastes time) | Fix locally, run tests, and land — **don't** ask the contributor to bounce another round for tiny touch-ups. |
| **Substantive issues** (design flaws, chaos/edge-case breaks, missing tests for complex logic, large rework) | Post the review **directly on GitHub** (`gh pr review`). Don't dump the review in chat and wait unless there is a genuine product/scope fork for the maintainer. |
| **Product / scope fork** (unclear if the maintainer wants the feature or UX shape) | Summarize the fork in 2–3 lines and ask before posting or merging. |

## 3. Landing simple fixes on a contributor PR

- **Same-repo PR (maintainer's branch):** commit and push directly to the PR branch without asking.
- **External fork PR:** check `maintainerCanModify` from step 1, then **prompt the maintainer** with a quick choice:
  1. **Commit on top** (only if `maintainerCanModify: true`): push the fix commit directly to the contributor's PR branch (`git push https://github.com/<owner>/<repo>.git HEAD:<headRefName>`), then merge the PR so the contributor keeps merged PR attribution and base never gets a broken intermediate commit.
  2. **Supersede**: either merge the PR and push a follow-up fix commit to base, or land a clean replacement commit/PR with `Co-authored-by:` credit and close PR `#N` with a link.
  3. **Post review only**: post the findings via `gh pr review` and let the contributor push the fix.

If `maintainerCanModify` is `false`, note "(not available — maintainer edits disabled)" on option 1 and default to **Supersede** vs **Post review only**.

## 4. Merge gate, publish, and cleanup

1. Run your merge gate before merging (e.g. `~/.claude/scripts/headroom-inspector.sh high` + `~/.claude/scripts/codex-review.sh <base>` when installed) and address any real findings.
2. Apply your maintainer voice skill (e.g. `my-voice`, Maintainer register, if installed) to every public GitHub review, merge comment, and commit message — verdict first, concrete facts, no AI filler or sign-offs.
3. Post the review/merge note on GitHub, merge (if on the fix-and-merge or clean track), and remove the temporary worktree (`git worktree remove <path>`).
4. Reply in 2–4 lines with the outcome, merged/pushed SHA, and PR URL.
