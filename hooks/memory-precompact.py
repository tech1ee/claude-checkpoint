#!/usr/bin/env python3
"""
claude-checkpoint: PreCompact hook
Saves compaction summary to project activity log.
Best-effort: never blocks compaction (always exits 0).
"""
from __future__ import annotations

import json
import os
import sys
from datetime import datetime
from pathlib import Path

MEMORY_DIR = Path.home() / ".claude" / "memory"
MAX_SUMMARY_LINES = 60


def _match_project(cwd: str) -> str:
    map_file = MEMORY_DIR / "project-map.json"
    if not map_file.exists():
        return "_global"
    try:
        raw = json.loads(map_file.read_text(encoding="utf-8"))
        project_map = {k: v for k, v in raw.items() if not k.startswith("_")}
    except Exception:
        return "_global"
    best_key, best_slug = "", "_global"
    for path, slug in project_map.items():
        expanded = os.path.expanduser(path)
        if (cwd == expanded or cwd.startswith(expanded + os.sep)) and len(expanded) > len(best_key):
            best_key, best_slug = expanded, slug
    return best_slug


def main() -> int:
    try:
        raw = sys.stdin.read()
        payload = json.loads(raw) if raw.strip() else {}
    except Exception:
        return 0

    session_id = payload.get("session_id", "unknown")
    cwd = payload.get("cwd", "") or os.getcwd()
    summary = payload.get("summary", "").strip()

    if not summary or not MEMORY_DIR.exists():
        return 0

    slug = _match_project(cwd)
    if slug == "_global":
        activity_file = MEMORY_DIR / "global" / "activity.md"
    else:
        activity_file = MEMORY_DIR / "projects" / slug / "activity.md"

    activity_file.parent.mkdir(parents=True, exist_ok=True)

    lines = summary.splitlines()
    if len(lines) > MAX_SUMMARY_LINES:
        summary = "\n".join(lines[:MAX_SUMMARY_LINES]) + f"\n… [{len(lines) - MAX_SUMMARY_LINES} lines truncated]"

    ts = datetime.now().strftime("%Y-%m-%d %H:%M")
    sid = session_id[:8] if len(session_id) > 8 else session_id
    segment = f"\n### {ts} · compact · {sid}\n\n{summary}\n"

    with open(activity_file, "a", encoding="utf-8") as f:
        f.write(segment)

    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:
        sys.exit(0)
