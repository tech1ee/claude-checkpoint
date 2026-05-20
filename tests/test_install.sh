#!/usr/bin/env bash
# claude-checkpoint test suite
# Tests install, hooks, uninstall in isolated HOME dirs.
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS=0
FAIL=0
SKIP=0

# ── helpers ───────────────────────────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[0;33m'; BLUE='\033[0;34m'; BOLD='\033[1m'; NC='\033[0m'

pass() { PASS=$((PASS + 1)); echo -e "  ${GREEN}✓${NC} $*"; }
fail() { FAIL=$((FAIL + 1)); echo -e "  ${RED}✗${NC} $*"; }
skip() { SKIP=$((SKIP + 1)); echo -e "  ${YELLOW}○${NC} $*"; }

section() { echo ""; echo -e "${BLUE}=== $* ===${NC}"; }
assert_file()    { [ -f "$1" ] && pass "$2" || fail "$2 (missing: $1)"; }
assert_no_file() { [ ! -f "$1" ] && pass "$2" || fail "$2 (should not exist: $1)"; }
assert_dir()     { [ -d "$1" ] && pass "$2" || fail "$2 (missing: $1)"; }
assert_contains() {
    local file="$1" pattern="$2" msg="$3"
    if grep -q "$pattern" "$file" 2>/dev/null; then pass "$msg"; else fail "$msg (pattern '$pattern' not in $1)"; fi
}
assert_not_contains() {
    local file="$1" pattern="$2" msg="$3"
    if ! grep -q "$pattern" "$file" 2>/dev/null; then pass "$msg"; else fail "$msg (pattern '$pattern' found in $1)"; fi
}
assert_valid_json() {
    python3 -c "import json; json.load(open('$1'))" 2>/dev/null \
        && pass "$2" || fail "$2 (invalid JSON: $1)"
}
assert_eq() {
    [ "$1" = "$2" ] && pass "$3" || fail "$3 (expected '$2', got '$1')"
}

mk_tmp_home() {
    local h
    h="$(mktemp -d)"
    mkdir -p "$h/.claude"
    echo "$h"
}

run_install() {
    local home="$1"; shift
    HOME="$home" CLAUDE_DIR="$home/.claude" bash "$REPO_DIR/install.sh" "$@" 2>&1
}

run_uninstall() {
    local home="$1"; shift
    HOME="$home" CLAUDE_DIR="$home/.claude" bash "$REPO_DIR/uninstall.sh" "$@" 2>&1
}

# ── scenario 1: fresh install ─────────────────────────────────────────────────
section "1. Fresh install"
H1="$(mk_tmp_home)"
trap 'rm -rf "$H1"' EXIT

run_install "$H1" >/dev/null
assert_file "$H1/.claude/hooks/memory-session-start.py" "hook: memory-session-start.py"
assert_file "$H1/.claude/hooks/memory-precompact.py"    "hook: memory-precompact.py"
assert_file "$H1/.claude/hooks/memory-stop.py"          "hook: memory-stop.py"
assert_file "$H1/.claude/commands/checkpoint.md"        "command: checkpoint.md"
assert_file "$H1/.claude/commands/remember.md"          "command: remember.md"
assert_file "$H1/.claude/memory/global/MEMORY.md"       "template: MEMORY.md"
assert_file "$H1/.claude/memory/project-map.json"       "project-map.json"
assert_dir  "$H1/.claude/memory/global"                 "dir: memory/global/"
assert_dir  "$H1/.claude/memory/projects"               "dir: memory/projects/"
assert_valid_json "$H1/.claude/settings.json"           "settings.json is valid JSON"
assert_contains "$H1/.claude/settings.json" "memory-session-start" "UserPromptSubmit hook registered"
assert_contains "$H1/.claude/settings.json" "memory-precompact"    "PreCompact hook registered"
assert_contains "$H1/.claude/settings.json" "memory-stop"          "Stop hook registered"
assert_contains "$H1/.claude/settings.json" '"timeout": 5'         "hook has timeout: 5"
assert_valid_json "$H1/.claude/memory/project-map.json" "project-map.json is valid JSON"

# ── scenario 2: idempotent (run twice) ───────────────────────────────────────
section "2. Idempotent (install twice)"
H2="$(mk_tmp_home)"
trap 'rm -rf "$H2"' EXIT

run_install "$H2" >/dev/null
run_install "$H2" >/dev/null

# Count how many times each hook command appears in settings.json
COUNT_SESSION=$(python3 -c "
import json
s = json.load(open('$H2/.claude/settings.json'))
n = sum(
    1
    for entries in s.get('hooks', {}).values()
    for entry in entries
    for h in entry.get('hooks', [])
    if 'memory-session-start' in h.get('command', '')
)
print(n)
")
assert_eq "$COUNT_SESSION" "1" "UserPromptSubmit hook registered exactly once"

assert_valid_json "$H2/.claude/settings.json" "settings.json valid after 2nd install"

# ── scenario 3: existing settings.json is preserved ──────────────────────────
section "3. Merge into existing settings.json"
H3="$(mk_tmp_home)"
trap 'rm -rf "$H3"' EXIT

# Pre-populate settings.json with an existing hook
cat > "$H3/.claude/settings.json" << 'EOF'
{
  "hooks": {
    "UserPromptSubmit": [
      {
        "hooks": [
          {"type": "command", "command": "echo existing-hook"}
        ]
      }
    ]
  },
  "theme": "dark"
}
EOF

run_install "$H3" >/dev/null
assert_valid_json "$H3/.claude/settings.json" "settings.json valid after merge"
assert_contains "$H3/.claude/settings.json" "existing-hook"        "existing hook preserved"
assert_contains "$H3/.claude/settings.json" "memory-session-start" "new hook added"
assert_contains "$H3/.claude/settings.json" '"theme"'              "other settings preserved"

# ── scenario 4: --dry-run writes nothing ─────────────────────────────────────
section "4. --dry-run writes nothing"
H4="$(mk_tmp_home)"
trap 'rm -rf "$H4"' EXIT

run_install "$H4" --dry-run >/dev/null
assert_no_file "$H4/.claude/hooks/memory-session-start.py" "no hook written in dry-run"
assert_no_file "$H4/.claude/commands/checkpoint.md"        "no command written in dry-run"
assert_no_file "$H4/.claude/memory/global/MEMORY.md"       "no template written in dry-run"

# ── scenario 5: --force overwrites existing hooks ─────────────────────────────
section "5. --force overwrites existing files"
H5="$(mk_tmp_home)"
trap 'rm -rf "$H5"' EXIT

run_install "$H5" >/dev/null
echo "# ORIGINAL" > "$H5/.claude/hooks/memory-session-start.py"
echo "# ORIGINAL" > "$H5/.claude/commands/checkpoint.md"

run_install "$H5" --force >/dev/null
assert_not_contains "$H5/.claude/hooks/memory-session-start.py" "ORIGINAL" "hook overwritten by --force"
assert_not_contains "$H5/.claude/commands/checkpoint.md"        "ORIGINAL" "command overwritten by --force"

# ── scenario 6: hooks produce valid output ────────────────────────────────────
section "6. Hook scripts produce valid output"
H6="$(mk_tmp_home)"
trap 'rm -rf "$H6"' EXIT

run_install "$H6" >/dev/null

# Session start hook: no memory yet → should exit silently (no JSON output)
OUTPUT=$(echo '{"session_id":"test-session-abc","cwd":"/tmp"}' \
    | HOME="$H6" python3 "$H6/.claude/hooks/memory-session-start.py")
if [ -z "$OUTPUT" ]; then
    pass "session-start: silent when memory store is empty"
else
    # If there is output, it must be valid JSON with correct structure
    echo "$OUTPUT" | python3 -c "
import json, sys
d = json.load(sys.stdin)
assert 'hookSpecificOutput' in d, 'missing hookSpecificOutput'
assert d['hookSpecificOutput']['hookEventName'] == 'UserPromptSubmit'
" 2>/dev/null && pass "session-start: output is valid hook JSON" || fail "session-start: invalid output"
fi

# Add memory content and re-test
mkdir -p "$H6/.claude/memory/global"
echo "- [Test](test.md) — test entry" > "$H6/.claude/memory/global/MEMORY.md"

OUTPUT=$(echo '{"session_id":"test-session-xyz","cwd":"/tmp"}' \
    | HOME="$H6" python3 "$H6/.claude/hooks/memory-session-start.py")
[ -n "$OUTPUT" ] && \
    echo "$OUTPUT" | python3 -c "import json,sys; d=json.load(sys.stdin); assert 'hookSpecificOutput' in d" 2>/dev/null \
    && pass "session-start: injects memory as valid JSON" \
    || fail "session-start: no output when memory exists"

# Gate works: second call with same session_id → silent
OUTPUT2=$(echo '{"session_id":"test-session-xyz","cwd":"/tmp"}' \
    | HOME="$H6" python3 "$H6/.claude/hooks/memory-session-start.py")
assert_eq "$OUTPUT2" "" "session-start: gate prevents double-injection"

# Precompact hook: should append to activity.md
echo '{"session_id":"abc123","cwd":"/tmp","summary":"did things"}' \
    | HOME="$H6" python3 "$H6/.claude/hooks/memory-precompact.py"
assert_file "$H6/.claude/memory/global/activity.md" "precompact: activity.md created"
assert_contains "$H6/.claude/memory/global/activity.md" "compact" "precompact: segment written"

# Stop hook: should append to global activity
echo '{"session_id":"abc123","stop_reason":"end_turn"}' \
    | HOME="$H6" python3 "$H6/.claude/hooks/memory-stop.py"
assert_contains "$H6/.claude/memory/global/activity.md" "session-end" "stop: session-end entry written"

# ── scenario 7: project memory ────────────────────────────────────────────────
section "7. Per-project memory injection"
H7="$(mk_tmp_home)"
trap 'rm -rf "$H7"' EXIT

run_install "$H7" >/dev/null

# Register a project
python3 -c "
import json
from pathlib import Path
p = Path('$H7/.claude/memory/project-map.json')
d = json.loads(p.read_text())
d['/Users/test/myproject'] = 'myproject'
p.write_text(json.dumps(d, indent=2))
"
mkdir -p "$H7/.claude/memory/projects/myproject"
echo "## Current goal
Build a test feature" > "$H7/.claude/memory/projects/myproject/state.md"
echo "### 10:00 · last work" > "$H7/.claude/memory/projects/myproject/activity.md"

OUTPUT=$(echo '{"session_id":"proj-session-001","cwd":"/Users/test/myproject"}' \
    | HOME="$H7" python3 "$H7/.claude/hooks/memory-session-start.py")
[ -n "$OUTPUT" ] \
    && echo "$OUTPUT" | python3 -c "
import json, sys
d = json.load(sys.stdin)
ctx = d['hookSpecificOutput']['additionalContext']
assert 'myproject' in ctx, 'project slug not in context'
assert 'Current goal' in ctx, 'state.md not injected'
assert 'last work' in ctx, 'activity not injected'
" 2>/dev/null \
    && pass "project state + activity injected into session context" \
    || fail "project memory not injected"

# Subdir should also match
OUTPUT_SUB=$(echo '{"session_id":"proj-session-002","cwd":"/Users/test/myproject/src"}' \
    | HOME="$H7" python3 "$H7/.claude/hooks/memory-session-start.py")
[ -n "$OUTPUT_SUB" ] && pass "subdir CWD: project still detected" \
    || fail "subdir CWD: project not detected"

# ── scenario 8: uninstall ─────────────────────────────────────────────────────
section "8. Uninstall"
H8="$(mk_tmp_home)"
trap 'rm -rf "$H8"' EXIT

run_install "$H8" >/dev/null

# Add some user memory (must survive uninstall)
mkdir -p "$H8/.claude/memory/global"
echo "my data" > "$H8/.claude/memory/global/user.md"

run_uninstall "$H8" >/dev/null

assert_no_file "$H8/.claude/hooks/memory-session-start.py" "hook removed after uninstall"
assert_no_file "$H8/.claude/hooks/memory-precompact.py"    "hook removed after uninstall"
assert_no_file "$H8/.claude/hooks/memory-stop.py"          "hook removed after uninstall"
assert_no_file "$H8/.claude/commands/checkpoint.md"        "command removed after uninstall"
assert_no_file "$H8/.claude/commands/remember.md"          "command removed after uninstall"

# Memory data must survive
assert_file    "$H8/.claude/memory/global/user.md"         "user memory NOT deleted by uninstall"
assert_valid_json "$H8/.claude/settings.json"               "settings.json valid after uninstall"
assert_not_contains "$H8/.claude/settings.json" "memory-session-start" "hooks removed from settings.json"

# ── scenario 9: broken settings.json fails safely ────────────────────────────
section "9. Broken settings.json handled safely"
H9="$(mk_tmp_home)"
trap 'rm -rf "$H9"' EXIT

echo "{ invalid json }" > "$H9/.claude/settings.json"

OUTPUT9=$(run_install "$H9" 2>&1)
EXIT9=$?
# Should fail with non-zero exit
if [ $EXIT9 -ne 0 ]; then
    pass "install exits non-zero on corrupt settings.json"
else
    fail "install should have failed on corrupt settings.json"
fi
# Original broken file should be unchanged (not silently clobbered)
assert_contains "$H9/.claude/settings.json" "invalid json" "corrupt settings.json not silently overwritten"

# ── scenario 10: merge-settings.py unit tests ─────────────────────────────────
section "10. merge-settings.py unit tests"
MERGE="$REPO_DIR/scripts/merge-settings.py"

# Fresh (no settings.json)
TMP_SETTINGS="$(mktemp).json"
HOOKS='{"UserPromptSubmit": "python3 /test/hook.py"}'
python3 "$MERGE" "$TMP_SETTINGS" "$HOOKS" >/dev/null 2>&1
assert_valid_json "$TMP_SETTINGS" "merge: creates settings.json when missing"
assert_contains "$TMP_SETTINGS" "hook.py" "merge: hook written to new file"
rm -f "$TMP_SETTINGS"

# Idempotent (register same hook twice)
TMP2="$(mktemp).json"
python3 "$MERGE" "$TMP2" "$HOOKS" >/dev/null 2>&1
python3 "$MERGE" "$TMP2" "$HOOKS" >/dev/null 2>&1
COUNT=$(python3 -c "
import json
s = json.load(open('$TMP2'))
print(sum(1 for e in s.get('hooks',{}).get('UserPromptSubmit',[]) for h in e.get('hooks',[]) if 'hook.py' in h.get('command','')))
")
assert_eq "$COUNT" "1" "merge: idempotent (hook registered once)"
rm -f "$TMP2"

# Preserves existing content
TMP3="$(mktemp).json"
echo '{"hooks":{"UserPromptSubmit":[{"hooks":[{"type":"command","command":"existing"}]}]},"theme":"dark"}' > "$TMP3"
python3 "$MERGE" "$TMP3" "$HOOKS" >/dev/null 2>&1
assert_contains "$TMP3" "existing" "merge: preserves existing hook"
assert_contains "$TMP3" '"theme"'  "merge: preserves non-hook settings"
assert_valid_json "$TMP3" "merge: output still valid JSON"
rm -f "$TMP3"

# ── summary ───────────────────────────────────────────────────────────────────
echo ""
echo "═══════════════════════════════════════════"
TOTAL=$((PASS + FAIL + SKIP))
if [ $FAIL -eq 0 ]; then
    echo -e "  ${GREEN}${BOLD}PASSED: ${PASS}/${TOTAL}${NC}"
    [ $SKIP -gt 0 ] && echo -e "  ${YELLOW}SKIPPED: ${SKIP}${NC}"
    echo "═══════════════════════════════════════════"
    exit 0
else
    echo -e "  ${GREEN}passed: ${PASS}${NC}  ${RED}failed: ${FAIL}${NC}  ${YELLOW}skipped: ${SKIP}${NC}"
    echo "═══════════════════════════════════════════"
    exit 1
fi
