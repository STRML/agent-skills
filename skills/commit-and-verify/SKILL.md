---
name: commit-and-verify
description: Pre-commit verification workflow. Use before any commit to ensure tests pass, linting is clean, and the commit message is meaningful. Replaces manual "commit" requests with a verified workflow. Triggers - "commit", "push", "ship it", "ship", "commit and push", "ready to commit/push". Invoke on intent to ship, not at commit time.
version: "1.3.0"
---

# Commit and Verify

Never commit blind. Always verify quality first.

## First: which repo?

The session working directory is often not the repo being committed, and in many agent harnesses shell `cwd` resets after each command. Verify you are in the target repo; if not, set `REPO` to its absolute path and prefix **every** git command with `git -C "$REPO"`:

```bash
git -C "$REPO" rev-parse --show-toplevel
```

Do not skip this workflow if the launch directory is not a git repo, and do not rely on `cd` persisting across tool calls.

## Workflow

1. **Check for pre-commit hooks** (`.git/hooks/`, Husky, lint-staged, `pre-commit`).
   - If hooks run tests and lint on commit, skip redundant manual runs.
   - Otherwise run tests and lint in parallel before staging.

2. **Review changes and match commit style:**
   ```bash
   git status -sb
   git diff HEAD | head -n 200
   git log --oneline -5
   ```
   Check for debug leftovers (`console.log`, `debugger`, `breakpoint()`), secrets/credentials, and unintended files.

3. **Fix failures before committing:**
   - Tests fail -> fix, re-run, confirm green.
   - Lint fails -> run auto-fix, resolve remainder, confirm clean.
   - Never commit broken code.

4. **Stage selectively and commit** (this skill owns the commit; do not hand back for a manual commit):
   ```bash
   git add <specific-files>   # never `git add .`
   git commit -m "<type>: <description>" -m "<optional body: why, not what>"
   ```
   Use repeated `-m` flags (one per paragraph) instead of shell heredocs (`<<EOF`) or `/tmp` message files, which some sandboxes block.

5. **Push only if explicitly requested.**

## Commit message types

`feat` · `fix` · `refactor` · `style` · `docs` · `test` · `chore`

- Good: `fix: prevent crash when user has no profile photo`
- Bad: `update`, `fix stuff`, `WIP`

## Anti-patterns

- Committing without verification
- Blanket staging (`git add .`)
- Vague commit messages
- Committing secrets or debug leftovers
- Force-pushing to `main` without explicit request
