---
name: visual-css-refinement
description: Screenshot-driven CSS/UI debugging loop. Use when making CSS, styling, or layout changes that need visual verification, fixing a visual bug, or when the user says "screenshot it and look yourself" or "better but...". Takes before/after screenshots, tracks changes, and iterates until verified.
version: "2.0.0"
---

# Visual CSS refinement

Never claim a CSS or layout change "looks right" without inspecting a rendered screenshot.

## When to use

- CSS, layout, spacing, border, alignment, or responsive breakpoint changes.
- Visual bug fixes or iterative feedback ("better, but...", "tighten the padding").
- Skip for backend logic or plain text edits where layout cannot change.

## Loop

1. **Baseline:** capture a "before" screenshot with a CLI screenshot tool (e.g. `agent-browser`, Playwright, or headless Chrome) and list the concrete visual issues to fix.
2. **Fix one issue at a time:** edit CSS/layout -> capture "after" screenshot -> inspect it directly -> compare to baseline.
   - If the fix regressed something else, revert, screenshot to confirm, and try another approach.
   - Do not batch 5 unrelated style edits before taking one screenshot.
3. **Check responsive breakpoints** whenever layout can reflow: desktop (`1200px+`), tablet (`768px`), mobile (`375px`).
4. **Final verification:** take a final full-page screenshot, confirm every item on the issue list is resolved with no unintended side effects, and only then commit.
