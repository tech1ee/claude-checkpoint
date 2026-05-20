#!/usr/bin/env python3
"""
Safely merge claude-checkpoint hooks into ~/.claude/settings.json.

Usage:
  python3 merge-settings.py <settings-path> <hooks-json>

  hooks-json: JSON object mapping event names to command strings.
  Example: '{"UserPromptSubmit": "python3 /path/hook.py", "PreCompact": "..."}'

Exit codes: 0 = success, 1 = error (settings unchanged on error).
"""
from __future__ import annotations

import json
import os
import sys
import tempfile
from pathlib import Path


def _is_registered(hooks_list: list[dict], command: str) -> bool:
    for entry in hooks_list:
        for h in entry.get("hooks", []):
            if h.get("type") == "command" and h.get("command") == command:
                return True
    return False


def main() -> int:
    if len(sys.argv) < 3:
        print("Usage: merge-settings.py <settings-path> <hooks-json>", file=sys.stderr)
        return 1

    settings_path = Path(sys.argv[1])
    try:
        hooks_to_add: dict[str, str] = json.loads(sys.argv[2])
    except json.JSONDecodeError as e:
        print(f"Invalid hooks JSON argument: {e}", file=sys.stderr)
        return 1

    # Read existing settings (create empty if missing)
    if settings_path.exists():
        try:
            settings: dict = json.loads(settings_path.read_text(encoding="utf-8"))
        except json.JSONDecodeError as e:
            print(f"ERROR: {settings_path} contains invalid JSON: {e}", file=sys.stderr)
            print("Fix or delete the file manually, then re-run.", file=sys.stderr)
            return 1
    else:
        settings = {}

    if "hooks" not in settings:
        settings["hooks"] = {}

    changed = False
    for event, command in hooks_to_add.items():
        hooks_list: list[dict] = settings["hooks"].get(event, [])

        if _is_registered(hooks_list, command):
            print(f"  ✓ {event}: already registered", file=sys.stderr)
            continue

        # Append a new entry for our hook (leaves all existing entries intact)
        hooks_list.append({
            "hooks": [{"type": "command", "command": command, "timeout": 5}]
        })
        settings["hooks"][event] = hooks_list
        changed = True
        print(f"  + {event}: registered", file=sys.stderr)

    if not changed:
        print("No changes needed — all hooks already registered.", file=sys.stderr)
        return 0

    # Atomic write: temp file in same dir → rename (same filesystem, atomic on POSIX)
    tmp_fd, tmp_name = tempfile.mkstemp(
        dir=settings_path.parent, prefix=".settings-", suffix=".json.tmp"
    )
    try:
        with os.fdopen(tmp_fd, "w", encoding="utf-8") as f:
            json.dump(settings, f, indent=2)
            f.write("\n")
        os.rename(tmp_name, settings_path)
    except OSError as e:
        print(f"ERROR: failed to write {settings_path}: {e}", file=sys.stderr)
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        return 1

    print("settings.json updated.", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
