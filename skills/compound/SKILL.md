---
name: compound
description: Use when a problem has been solved to document a durable solution for future reference. Invoke manually with /compound after confirming a fix works. Records reusable solutions in the repo's AGENTS.md / CLAUDE.md or docs/adr/ (or global agent rules for cross-repo gotchas); past debugging sessions are already indexed verbatim in search-sessions.
argument-hint: "[optional: brief context about the fix]"
---

# /compound

Document a recently solved non-trivial problem as a durable note where future sessions across coding-agent harnesses (Claude Code, OMP, Codex, agy) will find it. Raw debugging sessions are already searchable verbatim via `search-sessions`, so `/compound` only distills standing gotchas and fixes into repo `AGENTS.md` / `CLAUDE.md`, `docs/adr/`, or global agent rules.

## Usage

```bash
/compound                    # Document the most recent fix
/compound [brief context]    # Provide additional context hint
```

This skill is manual-only. Do not auto-invoke on conversational phrases.

## Preconditions

- Problem has been solved and the fix is verified (passing test or command output in the conversation).
- Non-trivial problem (not a typo, one-off mistake, or obvious framework convention).

If preconditions are not met, say so and stop.

## Where notes go

- **Project-specific root cause, non-obvious command, or guardrail**: check `ls AGENTS.md CLAUDE.md .claude/CLAUDE.md 2>/dev/null` and update whichever file the repo already uses (create `AGENTS.md` at the root only if none exists), or write a short ADR under `docs/adr/` if it is an architectural decision.
- **Cross-repo tool or runtime gotcha**: append to your global agent rules file (for example `~/.agents/AGENTS.md`, `~/.claude/CLAUDE.md`, or `~/.gemini/GEMINI.md`).
- Do not write to retired per-project scratchpad files (`~/.claude/projects/*/memory/MEMORY.md`).

### Filter (what earns a line vs. what to skip)

- **Keep:** user corrections, commands that differ from defaults, generated/legacy directory traps, non-obvious invariants that cost a retry.
- **Skip:** generic advice ("write clean code"), obvious framework defaults, temporary debugging notes, or content duplicated from `README.md`.

## Execution

Run in the main session. The conversation is the source, and a fresh subagent cannot see it.

1. **Check for duplicates:** search existing `AGENTS.md` / `CLAUDE.md` / `docs/adr/` and, if installed, run `search-sessions fts "<symptom>"` to see if earlier sessions already hit this class of bug. Update an existing rule rather than adding a duplicate.
2. **Extract only durable facts:**
   - **Symptom**: exact error string or observable failure mode.
   - **Root cause**: the wrong assumption or boundary mismatch (specific `file::Symbol` or mechanism).
   - **Fix / rule**: the invariant or exact command that prevents recurrence.
3. **Write the tightest note that prevents recurrence:**
   - For `AGENTS.md` / `CLAUDE.md`: 1-3 lines, imperative, concrete symbol/command cited, no session narration or PR diary.
   - For `docs/adr/NNNN-<slug>.md`: Context, Decision, Consequences, References (related files/commits/issues).
4. **Verify:** re-read the edited section to confirm every cited file path, flag, and symbol exists and does not contradict nearby rules.

## Common mistakes

| Wrong | Correct |
|---|---|
| Vague rule: "be careful with timeouts" | Specific: "Pass `--timeout 1800` to `wait`; exit 10 is timeout, not failure" |
| Dumping session play-by-play into `AGENTS.md` | One-line root cause + invariant |
| Adding a duplicate bullet | Update or tighten the existing rule |
| Documenting an unverified theory | Confirm with passing test/command output first |
