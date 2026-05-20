#!/usr/bin/env bash
# claude-checkpoint installer
#
# One-liner:  curl -fsSL https://raw.githubusercontent.com/tech1ee/claude-checkpoint/main/install.sh | bash
# Local:      git clone ... && bash install.sh
# Force:      bash install.sh --force
# Dry-run:    bash install.sh --dry-run
set -euo pipefail

VERSION="0.1.0"
REPO="tech1ee/claude-checkpoint"
REPO_RAW="https://raw.githubusercontent.com/${REPO}/main"

# ── colors ────────────────────────────────────────────────────────────────────
if [ -t 1 ] && command -v tput &>/dev/null; then
    RED=$(tput setaf 1); GREEN=$(tput setaf 2); YELLOW=$(tput setaf 3)
    BLUE=$(tput setaf 4); BOLD=$(tput bold); NC=$(tput sgr0)
else
    RED=''; GREEN=''; YELLOW=''; BLUE=''; BOLD=''; NC=''
fi
info()    { echo "${BLUE}  →${NC} $*"; }
ok()      { echo "${GREEN}  ✓${NC} $*"; }
warn()    { echo "${YELLOW}  !${NC} $*"; }
die()     { echo "${RED}  ✗${NC} $*" >&2; exit 1; }
header()  { echo ""; echo "${BOLD}$*${NC}"; }

# ── argument parsing ──────────────────────────────────────────────────────────
FORCE=0
DRY_RUN=0
for arg in "$@"; do
    case "${arg}" in
        --force)   FORCE=1 ;;
        --dry-run) DRY_RUN=1 ;;
        --help|-h)
            echo "Usage: bash install.sh [--force] [--dry-run]"
            echo "  --force    overwrite existing hook/command files"
            echo "  --dry-run  show what would be installed without writing anything"
            exit 0
            ;;
        *) die "Unknown argument: ${arg}. Run with --help for usage." ;;
    esac
done

# ── detect local vs curl|bash mode ───────────────────────────────────────────
# When run via `curl | bash`, BASH_SOURCE[0] is empty or "-".
# When run as `bash install.sh`, BASH_SOURCE[0] is the script path.
SCRIPT_DIR=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ "${BASH_SOURCE[0]}" != "-" ]; then
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)" || SCRIPT_DIR=""
fi

LOCAL_MODE=0
if [ -n "$SCRIPT_DIR" ] && [ -d "$SCRIPT_DIR/hooks" ] && [ -d "$SCRIPT_DIR/scripts" ]; then
    LOCAL_MODE=1
fi

# ── paths ─────────────────────────────────────────────────────────────────────
CLAUDE_DIR="${CLAUDE_DIR:-$HOME/.claude}"
MEMORY_DIR="$CLAUDE_DIR/memory"
HOOKS_DIR="$CLAUDE_DIR/hooks"
COMMANDS_DIR="$CLAUDE_DIR/commands"
SETTINGS="$CLAUDE_DIR/settings.json"
PROJECT_MAP="$MEMORY_DIR/project-map.json"

# ── preflight ─────────────────────────────────────────────────────────────────
header "claude-checkpoint v${VERSION}"
echo "  Installing to: ${BLUE}${CLAUDE_DIR}${NC}"
[ "$LOCAL_MODE" = "1" ] && echo "  Mode: local (from ${SCRIPT_DIR})" || echo "  Mode: remote (${REPO})"
[ "$DRY_RUN" = "1" ]   && echo "  ${YELLOW}DRY RUN — no files will be written${NC}"
echo ""

# python3 check
if ! command -v python3 &>/dev/null; then
    die "python3 is required but not found. Install Python 3.8+ and retry."
fi
PYTHON_VERSION=$(python3 -c "import sys; print(f'{sys.version_info.major}.{sys.version_info.minor}')")
PYTHON_MAJOR=$(python3 -c "import sys; print(sys.version_info.major)")
PYTHON_MINOR=$(python3 -c "import sys; print(sys.version_info.minor)")
if [ "$PYTHON_MAJOR" -lt 3 ] || { [ "$PYTHON_MAJOR" -eq 3 ] && [ "$PYTHON_MINOR" -lt 8 ]; }; then
    die "Python 3.8+ required, found ${PYTHON_VERSION}"
fi
info "python3 ${PYTHON_VERSION}"

# Claude Code check
if [ ! -d "$CLAUDE_DIR" ]; then
    die "${CLAUDE_DIR} not found. Is Claude Code installed?"
fi

# download helper
INSTALL_TMP="$(mktemp -d)"
trap 'rm -rf "$INSTALL_TMP"' EXIT

_fetch() {
    local rel="$1" dest="$2"
    if [ "$LOCAL_MODE" = "1" ]; then
        cp "$SCRIPT_DIR/$rel" "$dest"
    elif command -v curl &>/dev/null; then
        curl -fsSL "${REPO_RAW}/${rel}" -o "$dest" || die "Download failed: ${rel}"
    elif command -v wget &>/dev/null; then
        wget -qO "$dest" "${REPO_RAW}/${rel}" || die "Download failed: ${rel}"
    else
        die "Neither curl nor wget found."
    fi
}

_install_file() {
    local rel="$1" dest="$2"
    if [ -f "$dest" ] && [ "$FORCE" = "0" ]; then
        warn "exists (skipping): $(basename "$dest")  — use --force to overwrite"
        return 0
    fi
    if [ "$DRY_RUN" = "1" ]; then
        info "would install: $dest"
        return 0
    fi
    _fetch "$rel" "$dest"
    ok "$(basename "$dest")"
}

# ── backup settings.json ──────────────────────────────────────────────────────
BACKUP_PATH=""
if [ -f "$SETTINGS" ] && [ "$DRY_RUN" = "0" ]; then
    BACKUP_PATH="$CLAUDE_DIR/.cc-backup-$(date +%Y%m%d-%H%M%S).json"
    cp "$SETTINGS" "$BACKUP_PATH"
    info "settings.json backed up → $(basename "$BACKUP_PATH")"
fi

# ── rollback on error ─────────────────────────────────────────────────────────
_rollback() {
    echo ""
    echo "${RED}Installation failed — rolling back...${NC}" >&2
    if [ -n "$BACKUP_PATH" ] && [ -f "$BACKUP_PATH" ]; then
        cp "$BACKUP_PATH" "$SETTINGS"
        warn "settings.json restored from backup"
    fi
}
trap '_rollback' ERR

# ── create directories ────────────────────────────────────────────────────────
header "Creating directories"
if [ "$DRY_RUN" = "0" ]; then
    mkdir -p \
        "$MEMORY_DIR/global" \
        "$MEMORY_DIR/projects" \
        "$HOOKS_DIR" \
        "$COMMANDS_DIR"
    ok "~/.claude/memory/global/"
    ok "~/.claude/memory/projects/"
else
    info "would create: $MEMORY_DIR/global/"
    info "would create: $MEMORY_DIR/projects/"
fi

# ── install hooks ─────────────────────────────────────────────────────────────
header "Installing hooks"
_install_file "hooks/memory-session-start.py" "$HOOKS_DIR/memory-session-start.py"
_install_file "hooks/memory-precompact.py"    "$HOOKS_DIR/memory-precompact.py"
_install_file "hooks/memory-stop.py"          "$HOOKS_DIR/memory-stop.py"

# ── install commands ──────────────────────────────────────────────────────────
header "Installing commands"
_install_file "commands/checkpoint.md" "$COMMANDS_DIR/checkpoint.md"
_install_file "commands/remember.md"   "$COMMANDS_DIR/remember.md"

# ── install MEMORY.md template (only if no global memory exists yet) ──────────
header "Initializing memory store"
GLOBAL_MEMORY="$MEMORY_DIR/global/MEMORY.md"
if [ ! -f "$GLOBAL_MEMORY" ]; then
    _install_file "templates/MEMORY.md" "$GLOBAL_MEMORY"
else
    warn "global/MEMORY.md already exists (keeping yours)"
fi

# ── project-map.json ──────────────────────────────────────────────────────────
if [ ! -f "$PROJECT_MAP" ] && [ "$DRY_RUN" = "0" ]; then
    python3 - << PYEOF
import json
from pathlib import Path
p = Path("$PROJECT_MAP")
data = {
    "_comment": "Maps CWD path prefixes to project slugs. Longest-prefix match wins.",
    "_example": {"$HOME/projects/myapp": "myapp"},
    "$HOME/.claude": "claude-config"
}
p.write_text(json.dumps(data, indent=2) + "\n")
PYEOF
    ok "project-map.json created"
elif [ ! -f "$PROJECT_MAP" ] && [ "$DRY_RUN" = "1" ]; then
    info "would create: project-map.json"
fi

# ── register hooks in settings.json ──────────────────────────────────────────
header "Registering hooks in settings.json"
if [ "$DRY_RUN" = "1" ]; then
    info "would register: UserPromptSubmit, PreCompact, Stop hooks"
else
    # Fetch merge script to temp dir
    _fetch "scripts/merge-settings.py" "$INSTALL_TMP/merge-settings.py"

    HOOKS_JSON=$(python3 -c "
import json, os
hooks = {
    'UserPromptSubmit': 'python3 ' + os.path.join('$HOOKS_DIR', 'memory-session-start.py'),
    'PreCompact':       'python3 ' + os.path.join('$HOOKS_DIR', 'memory-precompact.py'),
    'Stop':             'python3 ' + os.path.join('$HOOKS_DIR', 'memory-stop.py'),
}
print(json.dumps(hooks))
")

    python3 "$INSTALL_TMP/merge-settings.py" "$SETTINGS" "$HOOKS_JSON"

    # Verify settings.json is still valid JSON
    python3 -c "import json; json.load(open('$SETTINGS'))" \
        || die "settings.json is invalid JSON after merge — please report this bug"
    ok "settings.json is valid JSON"
fi

# ── clear rollback trap (success path) ───────────────────────────────────────
trap - ERR

# ── done ─────────────────────────────────────────────────────────────────────
echo ""
echo "${GREEN}${BOLD}✓ claude-checkpoint installed${NC}"
echo ""
echo "  Restart Claude Code, then:"
echo "  • ${BLUE}/checkpoint${NC}     — save session to memory"
echo "  • ${BLUE}/remember <fact>${NC} — save a specific fact"
echo "  • Edit ${BLUE}~/.claude/memory/project-map.json${NC} to track projects"
echo ""
if [ -n "$BACKUP_PATH" ]; then
    echo "  Backup: ${BACKUP_PATH}"
fi
