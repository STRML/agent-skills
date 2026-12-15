# PR-watch v1 setup

Scope: start with 1-2 active public repositories.

1. **Make the skill reachable.** The routine clones its repos, so list `<your-org>/agent-skills` (or `STRML/agent-skills`) as one of the routine's repos, or copy `skills/pr-review/` into each watched repo's skills directory. The skill reads repo rules from the base ref, but confirm that the routine loads `SKILL.md` itself from `main` and never from a PR branch. Merge this skill to `main` first.
2. **Install the Claude GitHub App** (https://github.com/apps/claude) on the watched repos so `pull_request` events reach the routine.
3. **Create one routine** at claude.ai/code/routines.
   - Repos: `<owner>/<repo-a>`, `<owner>/<repo-b>`, plus the repo containing `skills/pr-review/`.
   - Prompt: contents of `routine-prompt.md` (with `<your-org>` filled in).
   - Triggers (GitHub event, per repo): `pull_request.opened`, `pull_request.reopened`, `pull_request.synchronize`, `pull_request.ready_for_review`. Filters: Is draft = false; Author is not one of `dependabot[bot]`, `app/dependabot`. The skill skips fork PRs itself.
   - Connectors and secrets: none. Notifications: push to phone (skipped events notify as a single `SKIPPED:` line).
4. **Check routine limits**: confirm whether one routine can hold triggers for multiple repos and check hourly GitHub-event caps. If not, create one routine per repo with the same prompt.
5. **Smoke test** on a throwaway PR:
   - One session starts, a review arrives, and nothing is posted to the PR (no commit, label, or comment).
   - Push a second commit: a second review arrives at the new SHA. Resolved/still-open lines read `n/a` because reviews are not stored.
   - Push two commits quickly: the first event's review is `SKIPPED: stale head`.
   - Open a PR as a draft, then mark it ready: a review starts.

## What "read-only" means here

Read-only is enforced by the prompt, the skill's rules, and the routine having no connectors or secrets. It is **not** enforced by a scoped token: the Claude GitHub App normally holds write permissions on installed repos, and this skill cannot strip git credentials from the session. Treat the guarantee as prompt-level until confirmed in the routine's permission settings.

## Not stored

Reviews are returned to you, not written anywhere. There is no ledger: the "already reviewed" guard only catches reviews you paste into a PR comment, and Resolved/Still open appears only if a prior review is in the event or PR comments.

Deferred on purpose: multi-repo event relay, persistent ledger repo, persistent per-repo sessions, comment posting, private repos, and fork PRs.
