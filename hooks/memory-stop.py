#!/usr/bin/env python3
"""
claude-checkpoint: Stop hook
Appends a lightweight session-end entry to global activity log.
Best-effort: never blocks session end (always exits 0).
"""
from __future__ import annotations

import json
import os
import sys
from datetime import datetime
from pathlib import Path

MEMORY_DIR = Path.home() / ".claude" / "memory"


def main() -> int:
    try:
        raw = sys.stdin.read()
        payload = json.loads(raw) if raw.strip() else {}
    except Exception:
        payload = {}

    if not MEMORY_DIR.exists():
        return 0

    session_id = payload.get("session_id", "unknown")
    stop_reason = payload.get("stop_reason", "unknown")

    global_activity = MEMORY_DIR / "global" / "activity.md"
    global_activity.parent.mkdir(parents=True, exist_ok=True)

    ts = datetime.now().strftime("%Y-%m-%d %H:%M")
    sid = session_id[:8] if len(session_id) > 8 else session_id
    entry = f"### {ts} · session-end · {sid} · {stop_reason}\n\n"

    with open(global_activity, "a", encoding="utf-8") as f:
        f.write(entry)

    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:
        sys.exit(0)
