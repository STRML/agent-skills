#!/usr/bin/env python3
"""Static lint checks for agent-skills: frontmatter, links, script syntax, and +x bits."""

from __future__ import annotations

import py_compile
import re
import stat
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SKILLS_DIR = ROOT / "skills"
README = ROOT / "README.md"

FENCE_RE = re.compile(r"^```.*?^```", re.MULTILINE | re.DOTALL)
INLINE_CODE_RE = re.compile(r"`[^`\n]+`")
MD_LINK_RE = re.compile(r"!?\[[^\]]*\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)")
IMG_SRC_RE = re.compile(r'<img\b[^>]*\bsrc="([^"]+)"')


def strip_code(text: str) -> str:
    return INLINE_CODE_RE.sub("", FENCE_RE.sub("", text))


def parse_frontmatter(path: Path) -> tuple[dict[str, str], list[str]]:
    errors: list[str] = []
    text = path.read_text(encoding="utf-8")
    lines = text.splitlines()
    if not lines or lines[0].strip() != "---":
        return {}, [f"{path.relative_to(ROOT)}: missing YAML frontmatter opening ---"]
    end = None
    for idx in range(1, len(lines)):
        if lines[idx].strip() == "---":
            end = idx
            break
    if end is None:
        return {}, [f"{path.relative_to(ROOT)}: unclosed YAML frontmatter"]

    fields: dict[str, str] = {}
    current_key: str | None = None
    for raw in lines[1:end]:
        if not raw.strip() or raw.lstrip().startswith("#"):
            continue
        if raw[0].isspace() and current_key is not None:
            fields[current_key] = (fields[current_key] + " " + raw.strip()).strip()
            continue
        if ":" not in raw:
            errors.append(f"{path.relative_to(ROOT)}: malformed frontmatter line: {raw!r}")
            continue
        key, val = raw.split(":", 1)
        current_key = key.strip()
        val = val.strip()
        if val in (">", ">-", "|", "|-"):
            fields[current_key] = ""
        else:
            if len(val) >= 2 and val[0] == val[-1] and val[0] in ("'", '"'):
                val = val[1:-1]
            fields[current_key] = val
    return fields, errors


def check_frontmatter() -> list[str]:
    errors: list[str] = []
    readme_text = README.read_text(encoding="utf-8")
    skill_dirs = sorted(p for p in SKILLS_DIR.iterdir() if p.is_dir())
    for skill_dir in skill_dirs:
        skill_md = skill_dir / "SKILL.md"
        if not skill_md.is_file():
            errors.append(f"{skill_dir.relative_to(ROOT)}: missing SKILL.md")
            continue
        fields, fm_errors = parse_frontmatter(skill_md)
        errors.extend(fm_errors)
        name = fields.get("name", "")
        desc = fields.get("description", "")
        if name != skill_dir.name:
            errors.append(
                f"{skill_md.relative_to(ROOT)}: frontmatter name {name!r} != directory {skill_dir.name!r}"
            )
        if not desc:
            errors.append(f"{skill_md.relative_to(ROOT)}: empty or missing description")
        expected_link = f"skills/{skill_dir.name}/SKILL.md"
        if expected_link not in readme_text:
            errors.append(f"README.md: missing link to {expected_link}")
    return errors


def check_links() -> list[str]:
    errors: list[str] = []
    md_files = [README] + sorted(SKILLS_DIR.rglob("*.md"))
    for md in md_files:
        cleaned = strip_code(md.read_text(encoding="utf-8"))
        targets = MD_LINK_RE.findall(cleaned) + IMG_SRC_RE.findall(cleaned)
        for target in targets:
            if target.startswith(("http://", "https://", "mailto:", "#")):
                continue
            path_part = target.split("#", 1)[0]
            if not path_part:
                continue
            resolved = (md.parent / path_part).resolve()
            if not resolved.exists():
                errors.append(f"{md.relative_to(ROOT)}: broken relative link {target!r}")
    return errors


def check_scripts() -> list[str]:
    errors: list[str] = []
    for path in sorted(SKILLS_DIR.rglob("*")):
        if not path.is_file() or path.suffix not in (".sh", ".py"):
            continue
        rel = path.relative_to(ROOT)
        mode = path.stat().st_mode
        if not (mode & stat.S_IXUSR):
            errors.append(f"{rel}: missing executable bit (+x)")
        if path.suffix == ".sh":
            res = subprocess.run(["bash", "-n", str(path)], capture_output=True, text=True)
            if res.returncode != 0:
                errors.append(f"{rel}: bash -n failed: {res.stderr.strip()}")
        elif path.suffix == ".py":
            try:
                py_compile.compile(str(path), doraise=True)
            except py_compile.PyCompileError as exc:
                errors.append(f"{rel}: py_compile failed: {exc.msg}")
    return errors


def main() -> int:
    errors = check_frontmatter() + check_links() + check_scripts()
    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        print(f"\n{len(errors)} check(s) failed.", file=sys.stderr)
        return 1
    skill_count = sum(1 for p in SKILLS_DIR.iterdir() if p.is_dir())
    script_count = sum(
        1 for p in SKILLS_DIR.rglob("*") if p.is_file() and p.suffix in (".sh", ".py")
    )
    print(f"OK: {skill_count} skills, {script_count} scripts, links and frontmatter verified.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
