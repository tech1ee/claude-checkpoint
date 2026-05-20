#!/usr/bin/env bash
# claude-checkpoint uninstaller
#
# Removes hooks from settings.json and deletes hook/command files.
# Does NOT delete ~/.claude/memory/ — your data stays safe.
# Use --purge to also remove memory files (DESTRUCTIVE — data loss).
set -euo pipefail

# ── colors ────────────────────────────────────────────────────────────────────
if [ -t 1 ] && command -v tput &>/dev/null; then
    RED=$(tput setaf 1); GREEN=$(tput setaf 2); YELLOW=$(tput setaf 3)
    BLUE=$(tput setaf 4); BOLD=$(tput bold); NC=$(tput sgr0)
else
    RED=''; GREEN=''; YELLOW=''; BLUE=''; BOLD=''; NC=''
fi
ok()   { echo "${GREEN}  ✓${NC} $*"; }
warn() { echo "${YELLOW}  !${NC} $*"; }
die()  { echo "${RED}  ✗${NC} $*" >&2; exit 1; }

# ── arguments ─────────────────────────────────────────────────────────────────
PURGE=0
for arg in "$@"; do
    case "${arg}" in
        --purge) PURGE=1 ;;
        --help|-h)
            echo "Usage: bash uninstall.sh [--purge]"
            echo "  --purge   also delete ~/.claude/memory/ (DESTRUCTIVE)"
            exit 0
            ;;
        *) die "Unknown argument: ${arg}" ;;
    esac
done

CLAUDE_DIR="${CLAUDE_DIR:-$HOME/.claude}"
HOOKS_DIR="$CLAUDE_DIR/hooks"
COMMANDS_DIR="$CLAUDE_DIR/commands"
MEMORY_DIR="$CLAUDE_DIR/memory"
SETTINGS="$CLAUDE_DIR/settings.json"

echo ""
echo "${BOLD}Uninstalling claude-checkpoint${NC}"
echo ""

# ── remove hooks from settings.json ──────────────────────────────────────────
if [ -f "$SETTINGS" ]; then
    BACKUP_PATH="$CLAUDE_DIR/.cc-uninstall-backup-$(date +%Y%m%d-%H%M%S).json"
    cp "$SETTINGS" "$BACKUP_PATH"

    python3 - << PYEOF
import json, os, tempfile
from pathlib import Path

settings_path = Path("$SETTINGS")
hooks_dir = "$HOOKS_DIR"

try:
    settings = json.loads(settings_path.read_text(encoding="utf-8"))
except json.JSONDecodeError as e:
    print(f"  ! settings.json invalid JSON: {e}")
    raise SystemExit(1)

our_commands = {
    os.path.join(hooks_dir, "memory-session-start.py"),
    os.path.join(hooks_dir, "memory-precompact.py"),
    os.path.join(hooks_dir, "memory-stop.py"),
}
our_commands_full = {f"python3 {c}" for c in our_commands}

changed = False
hooks = settings.get("hooks", {})
for event, entries in list(hooks.items()):
    new_entries = []
    for entry in entries:
        new_hooks = [
            h for h in entry.get("hooks", [])
            if not (h.get("type") == "command" and h.get("command", "") in our_commands_full)
        ]
        if len(new_hooks) != len(entry.get("hooks", [])):
            changed = True
        if new_hooks:
            new_entry = dict(entry)
            new_entry["hooks"] = new_hooks
            new_entries.append(new_entry)
        elif entry.get("hooks") and not new_hooks:
            changed = True  # entire entry was ours
    hooks[event] = new_entries

if changed:
    tmp_fd, tmp_name = tempfile.mkstemp(dir=str(settings_path.parent), suffix=".json.tmp")
    with os.fdopen(tmp_fd, "w", encoding="utf-8") as f:
        json.dump(settings, f, indent=2)
        f.write("\n")
    os.rename(tmp_name, str(settings_path))
    print("  ✓ hooks removed from settings.json")
else:
    print("  ! no claude-checkpoint hooks found in settings.json")
PYEOF

    python3 -c "import json; json.load(open('$SETTINGS'))" \
        || die "settings.json corrupted during uninstall — restored from $BACKUP_PATH"
    ok "settings.json valid"
    warn "backup kept at: $(basename "$BACKUP_PATH")"
else
    warn "settings.json not found — nothing to deregister"
fi

# ── remove hook files ─────────────────────────────────────────────────────────
for f in "$HOOKS_DIR/memory-session-start.py" "$HOOKS_DIR/memory-precompact.py" "$HOOKS_DIR/memory-stop.py"; do
    if [ -f "$f" ]; then
        rm "$f"
        ok "removed: $(basename "$f")"
    fi
done

# ── remove command files ──────────────────────────────────────────────────────
for f in "$COMMANDS_DIR/checkpoint.md" "$COMMANDS_DIR/remember.md"; do
    if [ -f "$f" ]; then
        rm "$f"
        ok "removed: $(basename "$f")"
    fi
done

# ── remove session gate dir ───────────────────────────────────────────────────
GATE_DIR="$CLAUDE_DIR/.cc-checkpoint-sessions"
if [ -d "$GATE_DIR" ]; then
    rm -rf "$GATE_DIR"
    ok "removed: .cc-checkpoint-sessions/"
fi

# ── memory dir ────────────────────────────────────────────────────────────────
if [ "$PURGE" = "1" ]; then
    if [ -d "$MEMORY_DIR" ]; then
        echo ""
        echo "${RED}${BOLD}WARNING: about to delete ~/.claude/memory/ — this cannot be undone${NC}"
        read -r -p "  Type 'yes' to confirm: " confirm
        if [ "$confirm" = "yes" ]; then
            rm -rf "$MEMORY_DIR"
            ok "memory directory deleted"
        else
            warn "skipped memory deletion"
        fi
    fi
else
    echo ""
    warn "Your memory is safe at ${BLUE}${MEMORY_DIR}${NC}"
    warn "Run with --purge to delete it."
fi

echo ""
echo "${GREEN}${BOLD}✓ claude-checkpoint uninstalled${NC}"
echo "  Restart Claude Code for changes to take effect."
echo ""
