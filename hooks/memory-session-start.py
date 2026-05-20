#!/usr/bin/env python3
"""
claude-checkpoint: UserPromptSubmit hook
Fires once per session via atomic gate.
Injects global MEMORY.md + project state + last activity entry.
"""
from __future__ import annotations

import json
import os
import re
import sys
from pathlib import Path

MEMORY_DIR = Path.home() / ".claude" / "memory"
STATE_DIR = Path.home() / ".claude" / ".cc-checkpoint-sessions"
MAX_STATE_LINES = 60
MAX_ACTIVITY_LINES = 30


def _match_project(cwd: str) -> str | None:
    map_file = MEMORY_DIR / "project-map.json"
    if not map_file.exists():
        return None
    try:
        raw = json.loads(map_file.read_text(encoding="utf-8"))
        project_map = {k: v for k, v in raw.items() if not k.startswith("_")}
    except Exception:
        return None
    best_key, best_slug = "", None
    for path, slug in project_map.items():
        expanded = os.path.expanduser(path)
        if (cwd == expanded or cwd.startswith(expanded + os.sep)) and len(expanded) > len(best_key):
            best_key, best_slug = expanded, slug
    return best_slug


def _try_claim_gate(session_id: str) -> bool:
    """Atomic O_CREAT|O_EXCL gate — exactly one call wins per session."""
    if not session_id:
        return False
    try:
        STATE_DIR.mkdir(parents=True, exist_ok=True)
        marker = STATE_DIR / session_id[:64]
        fd = os.open(str(marker), os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o666)
        os.write(fd, b"1")
        os.close(fd)
        return True
    except FileExistsError:
        return False
    except OSError:
        return False


def _last_h3_segment(text: str) -> str | None:
    parts = re.split(r"(?=^### )", text, flags=re.MULTILINE)
    for candidate in reversed(parts):
        candidate = candidate.strip()
        if candidate.startswith("### "):
            lines = candidate.splitlines()[:MAX_ACTIVITY_LINES]
            return "\n".join(lines)
    return None


def main() -> int:
    try:
        raw = sys.stdin.read()
        payload = json.loads(raw) if raw.strip() else {}
    except Exception:
        payload = {}

    session_id = payload.get("session_id", "")
    cwd = payload.get("cwd", "") or os.getcwd()

    if not _try_claim_gate(session_id):
        return 0

    if not MEMORY_DIR.exists():
        return 0

    parts: list[str] = []

    # 1. Global MEMORY.md
    global_memory = MEMORY_DIR / "global" / "MEMORY.md"
    if global_memory.exists():
        content = global_memory.read_text(encoding="utf-8").strip()
        if content:
            parts.append(content)

    # 2. Project memory
    slug = _match_project(cwd)
    if slug:
        project_dir = MEMORY_DIR / "projects" / slug

        state_file = project_dir / "state.md"
        if state_file.exists():
            lines = state_file.read_text(encoding="utf-8").splitlines()[:MAX_STATE_LINES]
            content = "\n".join(lines).strip()
            if content:
                parts.append(f"## Project: {slug}\n\n{content}")

        activity_file = project_dir / "activity.md"
        if activity_file.exists():
            segment = _last_h3_segment(activity_file.read_text(encoding="utf-8"))
            if segment:
                parts.append(f"## Last checkpoint ({slug})\n\n{segment}")

    if not parts:
        return 0

    combined = "\n\n---\n\n".join(parts)
    sys.stdout.write(json.dumps({
        "hookSpecificOutput": {
            "hookEventName": "UserPromptSubmit",
            "additionalContext": combined,
        }
    }, ensure_ascii=False) + "\n")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:
        sys.exit(0)
