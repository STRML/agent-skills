---
name: recall
description: Use when searching past Claude Code, OMP, Codex, or agy (Antigravity/Gemini) session history to recall previous work, decisions, context, errors, files touched, generated images, or anything discussed in earlier conversations — backed by a unified SQLite + FTS5 event log via search-sessions (`sync`, `list`, `fts`, `read`, `sql`).
---

# recall — Unified Session Memory (SQLite + FTS5)

Searches every **Claude Code** (`~/.claude*`), **OMP** (`~/.omp`), **Codex** (`~/.codex*`), and **agy** (`~/.gemini/antigravity-cli`) session via a single local SQLite 3 + FTS5 index (`~/Library/Caches/search-sessions/sessions.sqlite` on macOS / `~/.cache/search-sessions/sessions.sqlite` on Linux) exposed by [`search-sessions`](https://github.com/sinzin91/search-sessions).

Mirrors the Bitter Lesson raw-log pattern: **zero LLM compression at ingest time**, incremental byte-offset sync, and closed-loop retrieval via four read-only commands (`list`, `fts`, `read`, `sql`).

## Agent Retrieval Loop

1. **Query directly** — `list`, `fts`, `read`, and `sql` automatically run an incremental sync (~1–1.5s) when the default index is >5 min stale (override via `SEARCH_SESSIONS_SYNC_TTL` or skip with `--no-sync`). Prefer plain text output (2 lines per hit, cleanest for agents); pass `--json` only when piping to `jq` or a script:
   - **Isolated-`$HOME` profiles (e.g. `agy-*`):** if `$HOME` points to a profile subdirectory rather than the user's real home, pass `--db <real-home>/Library/Caches/search-sessions/sessions.sqlite --no-sync` (or run with `HOME=<real-home>`) and call `<real-home>/.cargo/bin/search-sessions` when `~/.cargo/bin` is omitted from `PATH`.
   ```bash
   search-sessions fts "wal checkpoint" --limit 10
   search-sessions fts "prose:migration tool:SQLSTATE" --since "7 days ago"
   search-sessions list --project swarm --since "last week"
   ```
2. **Read surrounding verbatim turns** around a hit's `seq`:
   ```bash
   search-sessions read <session_id> --from-seq 12 --to-seq 30
   ```
3. **Run read-only SQL** when you need chronology, counting, joins across subagents, or `LIKE` scans:
   ```bash
   search-sessions sql "SELECT harness, COUNT(*) AS n FROM sessions GROUP BY harness"
   ```

## Subcommands

### `sync` — incremental byte-offset sync ($0 LLM cost)
```bash
search-sessions sync                        # all harnesses (~/.claude*, ~/.omp, ~/.codex*, agy)
search-sessions sync --harness claude       # one harness only (claude | omp | codex | agy)
search-sessions sync --rebuild              # full rebuild from scratch
```
- Default layout: `fts_mode=weighted` (`bm25(turns_fts, 10.0, 2.0, 1.0)` over `prose`/`tool`/`thinking`) and `tool_result_cap=16384`.

### `list` — browse sessions chronologically
```bash
search-sessions list --since yesterday
search-sessions list --harness codex --project my-app --limit 20
search-sessions list --include-subagents --date today --json
```

### `fts` — SQLite FTS5 full-text search
```bash
search-sessions fts "oauth refresh token"
search-sessions fts '"database is locked"' --harness claude --since "30 days ago"
search-sessions fts "prose:benchmark" --role assistant --limit 10
search-sessions fts "tool:EADDRINUSE" --project swarm
search-sessions fts "metal kernel" --include-subagents --all
```
- Full FTS5 `MATCH` syntax: quoted phrases, `AND`, `OR`, `NOT`, `prefix*`, and column filters (`prose:`, `tool:`, `thinking:`).
- Defaults for high signal: hides subagents (`--include-subagents` to include), caps to 1 hit per session (`--per-session N`), ranks prose above tool dumps, and trims low-signal `tool_result` backfill once prose matches (`--all` to keep everything; tool-only needles still match 100%).
- Lower `score` (more negative BM25) ranks higher. Pass `--json` for compact 1-line-per-hit JSON (`--verbose` adds `resume_cmd`).

### `read` — verbatim turn window
```bash
search-sessions read claude:<uuid> --from-seq 40 --to-seq 70
search-sessions read <bare-uuid-or-prefix> --role assistant --limit 30 --json
```

### `sql` — read-only SQLite `SELECT` / `WITH`
```bash
search-sessions sql "
  SELECT s.harness, s.project_path, s.updated_at, s.title, s.session_id
  FROM sessions s
  WHERE s.updated_at >= '2026-12-01' AND s.is_subagent = 0
  ORDER BY s.updated_at DESC
  LIMIT 20
" --json
```

### `stats` & `prune` — archive summary and cleanup
```bash
search-sessions stats              # fast index-only summary (<200ms)
search-sessions stats --detailed   # full content byte scan (slow on multi-GB DBs)
search-sessions prune --dry-run    # preview legacy boilerplate/noise rows
search-sessions prune              # remove noise rows in-place with FTS5 integrity check
```

## SQLite Schema (`~/Library/Caches/search-sessions/sessions.sqlite`)

- `sessions(session_id, harness, profile, project_path, git_branch, title, started_at, updated_at, turn_count, is_subagent, parent_session_id, preview, source_path, resume_cmd)`
  - `session_id` is namespaced: `claude:<uuid>`, `claude:<parent>/<agent>`, `omp:<uuid>`, `codex:<uuid>`, `agy:<uuid>`.
  - `started_at` / `updated_at` are ISO-8601 UTC (`YYYY-MM-DDTHH:MM:SSZ`).
- `turns(id, session_id, seq, timestamp, role, tool_name, content, truncated)`
  - `role` is one of `user`, `assistant`, `tool_use`, `tool_result`, `thinking`, `system`.
  - `seq` is 0-based chronological turn order within `session_id`.
- `turns_fts(prose, tool, thinking)` — external-content FTS5 (`porter unicode61`) backed by `turns_fts_source` view (`rowid = turns.id`).

## Legacy & Direct Fallbacks

- Legacy ripgrep/index Claude search still works unchanged: `search-sessions "query" [--deep] [--project X] [--since ...]`
- For generated images or artifacts created by agy (not text turns), check `~/.gemini/antigravity-cli/brain/<id>/` and `.user_uploaded/`.
- Resume commands are included in `sessions.resume_cmd` (`claude -r`, `omp --resume`, `codex resume`, `agy --conversation`).

## Presenting Results

Format results as:

```
1. 2026-12-03 14:22 [claude] — project-name (session_id)
   Title / summary or matched snippet
```
