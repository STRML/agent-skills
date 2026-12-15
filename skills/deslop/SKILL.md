---
name: deslop
description: >-
  Strip AI slop, dead code, comment noise, session diary artifacts, and defensive/abstraction
  bloat from a diff, PR, file, or doc without breaking invariants. Use when the user invokes
  /deslop, asks to "deslop this", "tighten this diff", "clean up AI slop", or wants a surgical
  pass to make code or docs minimal, idiomatic, and reviewable.
---

# Deslop

Enforce **tight, minimal, reviewable diffs and docs**: strip AI slop, dead code, comment noise,
and session artifacts without breaking invariants.

Default scope is the current diff (`git diff HEAD` or `<base>...HEAD`). If the user names
specific files, a directory, or a doc (such as `README.md`), scope strictly to those targets.

## Preflight (fast, deterministic)

1. Check the scope (`git diff --stat`, `git status -sb`, or the named files).
2. If `thebees` is installed and you are auditing a git diff, run the zero-LLM preflight first:
   ```bash
   thebees panel check --base <base> --workspace . --json
   ```
   Read `slop_signals` (`ai_tell_comment`, `excuse_comment`, `debug_leftover`, `swallowed_error`)
   and comment density before scanning manually.
3. Otherwise scan the target directly for:
   - AI-tell comments (`Step 1:`, `Now we`, `lessons learned`, `fix round`, `per review`) and buzzwords (`delve`, `seamless`, `streamline`, `comprehensive`, `leverage`, `robust`, `tapestry`, `pivotal`, `crucial`, `showcase`, `unlock`, `elevate`)
   - Excuse comments (`TODO`, `FIXME`, `HACK`, `XXX`, `for now`, `workaround`, `temporary`)
   - Debug leftovers (`breakpoint()`, `pdb.set_trace`, `console.log(`, `var_dump(`, `dd(`)
   - Swallowed errors (bare `except: pass`, `except Exception: pass`, empty `catch () {}`)
   - Prose/doc tells: em dashes (`—`), throat-clearing openers, sign-offs, rule-of-three padding, bolded-lead bullet lists, prose that repeats an adjacent table or diagram

## Five buckets to strip

1. **AI tells & prose bloat:** tutorial/narrated comments (`# Step 1`, `# Validate input`), conversational filler, buzzwords, LLM-template doc or PR prose, and foreign style that breaks surrounding repo idioms.
2. **Comments (delete by default, keep only high-signal):** empirical studies show stale/inaccurate comments cut LLM code-reasoning accuracy by 12-23 pts and ~20% of AI-authored comments contain factual errors, while "what" docstrings add attention tax with zero signal. Delete:
   - Function docstrings and inline comments that paraphrase identifiers, types, or the next line of code (`# Increment counter`, `"""Gets user by id."""`).
   - Duplicated literals, timeouts, or schema values restated in prose (guaranteed to rot).
   - Excuse comments (`TODO`, `FIXME`, `HACK`, `for now`, `temporary`) and lint suppressions that only hide slop.
   - **Any unverified or stale comment in touched code** (especially near loops, conditionals, error paths, and returns): verify against the code or delete it rather than leaving a plausible lie.
   - **Keep (and keep terse):** genuine non-obvious *why* invariants (ordering, locking, external quirks), non-obvious algorithmic/implementation mechanics, public API boundary contracts not captured by types, and machine-enforced pragmas (shebangs, license headers, `# type: ignore`, `eslint-disable`, `SAFETY:`, test-asserted strings).
3. **"Lessons learned" & diary artifacts:** review-round markers (`# Fix round 2`), changelog/post-mortem prose in code comments, or speculative rules dumped into `CLAUDE.md` / `AGENTS.md` / docs that an engineer could reconstruct by reading the code. Keep genuinely durable, non-obvious repo invariants within reason.
4. **Unused code & iteration leftovers:** unreferenced imports, dead helpers, unreachable branches, abandoned trial paths, unused flags/fields/return values, reinvented repo utilities, and leftover debug/scratch files.
5. **Defensive & abstraction bloat:** speculative `try/catch` or null checks for states already prevented upstream, single-use pass-through wrappers, test-only production seams, unrelated churn outside the goal, and mock-tautology tests that stay green if real wiring is deleted.

## Rules

1. **Verify before cutting.** Grep callers and read surrounding repo files before calling any symbol unused or non-idiomatic; verify every deletion preserves edge-case, security, and fail-closed invariants.
2. **Net reduction only.** Never suggest or introduce abstractions that merely move lines around; every edit must cut code, noise, or review burden.
3. **Report or apply cleanly:**
   - **Audit mode** (reviewing a PR or asked for findings): cite exact `file:line` ranges with concrete lines to delete or inline, tagged `P1` (must tighten before merge) or `P2` (optional polish).
   - **Edit mode** (default when asked to deslop a file/branch): apply the cuts directly, run the repo's tests/linters on touched code, and report net lines removed plus any `P1`/`P2` items intentionally left alone.
