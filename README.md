# claude-checkpoint

Persistent memory for [Claude Code](https://claude.ai/code) — save sessions, restore context, track projects.

## What it does

- **Auto-injects** your memory at session start (what project you're working on, last checkpoint, your preferences)
- **Auto-saves** a snapshot when context compacts (`/compact`)
- **`/checkpoint`** — rich manual save: synthesizes intent, outcome, decisions, files touched, follow-ups
- **`/remember`** — save a specific fact, rule, or preference

Memory lives in `~/.claude/memory/` — plain markdown, yours to read and edit.

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/tech1ee/claude-checkpoint/main/install.sh | bash
```

Requires: Claude Code, Python 3.8+, curl or wget.

### Local install (after cloning)

```bash
git clone https://github.com/tech1ee/claude-checkpoint
bash claude-checkpoint/install.sh
```

**Flags:**
- `--force` — overwrite existing hook/command files
- `--dry-run` — preview what would be installed without writing anything

## What gets installed

| File | Location | Purpose |
|------|----------|---------|
| `memory-session-start.py` | `~/.claude/hooks/` | Injects memory at session start |
| `memory-precompact.py` | `~/.claude/hooks/` | Saves snapshot on `/compact` |
| `memory-stop.py` | `~/.claude/hooks/` | Logs session end |
| `checkpoint.md` | `~/.claude/commands/` | `/checkpoint` slash command |
| `remember.md` | `~/.claude/commands/` | `/remember` slash command |
| `MEMORY.md` | `~/.claude/memory/global/` | Memory index (your starting point) |
| `project-map.json` | `~/.claude/memory/` | Maps project paths to slugs |

Three hooks registered in `~/.claude/settings.json`: `UserPromptSubmit`, `PreCompact`, `Stop`.
All existing hooks and settings are preserved.

## Memory structure

```
~/.claude/memory/
  global/
    MEMORY.md          ← index — loaded every session
    user.md            ← who you are, preferences
    feedback-*.md      ← workflow rules
  projects/
    myapp/
      state.md         ← current goal, blockers, next actions
      activity.md      ← session history (appended by hooks + /checkpoint)
  project-map.json     ← {"path/to/myapp": "myapp"}
```

## Tracking a project

Add an entry to `~/.claude/memory/project-map.json`:

```json
{
  "/Users/you/projects/myapp": "myapp"
}
```

Then run `/checkpoint` in the project — it creates `projects/myapp/state.md` and `activity.md`.
From the next session, Claude automatically gets the project context injected.

Or just run `/checkpoint` — it handles registration on first use.

## Usage

### Save a session
```
/checkpoint
```
Claude synthesizes the session and writes to `projects/<slug>/activity.md` and `state.md`.

### Save a specific fact
```
/remember I prefer tabs over spaces
/remember this project uses Kotlin + Compose, targets Android 26+
/remember always run tests before committing
```

### See what's in memory
```bash
ls ~/.claude/memory/global/
ls ~/.claude/memory/projects/
cat ~/.claude/memory/global/MEMORY.md
```

## Uninstall

```bash
bash claude-checkpoint/uninstall.sh
```

Removes hooks and commands. Your memory (`~/.claude/memory/`) is **not deleted**.

```bash
bash claude-checkpoint/uninstall.sh --purge   # also delete memory (destructive)
```

## How context injection works

On the first message of each session, `memory-session-start.py` (a `UserPromptSubmit` hook):
1. Reads `~/.claude/memory/global/MEMORY.md`
2. Detects the current project from `project-map.json` via longest-prefix match on CWD
3. Reads `projects/<slug>/state.md` (current goal, blockers, next actions)
4. Reads the last checkpoint from `projects/<slug>/activity.md`
5. Injects everything as `additionalContext` — Claude sees it as part of the system context

The gate is atomic (`O_CREAT|O_EXCL`) — fires exactly once per session even if multiple hooks run concurrently.

## Requirements

- **Claude Code** (CLI, desktop app, or VS Code extension)
- **Python 3.8+** (for hooks and settings merge)
- **bash** (for install/uninstall scripts)
- **curl** or **wget** (for remote install only)

## License

MIT
