---
description: Save current session to persistent memory — synthesize intent, outcome, decisions, files, and follow-ups
---

# /checkpoint

Checkpoint the current session. Execute all steps below.

## 1. Synthesize

Identify from this session:
- **Intent**: what was the user trying to accomplish?
- **Outcome**: what was completed? (specific — files created/modified, features shipped, bugs fixed)
- **Decisions**: key choices made and their rationale
- **Files**: main files modified or created
- **Follow-ups**: what remains, what the next session should pick up

## 2. Detect project slug

Use the CWD basename. Example: `/Users/alice/projects/myapp` → slug `myapp`.
If the basename is ambiguous (e.g. `src`, `app`), use the parent: `myapp-src`.

## 3. Register project (first checkpoint only)

Check `~/.claude/memory/project-map.json`. If the current CWD is not mapped:
1. Add entry: `"<absolute-cwd>": "<slug>"`
2. Create `~/.claude/memory/projects/<slug>/` directory

## 4. Append activity entry

Append to `~/.claude/memory/projects/<slug>/activity.md`:

```
### HH:MM · manual-checkpoint

**Intent:** <one sentence>
**Outcome:** <what was done — be specific>
**Decisions:** <key choices, or "None">
**Files:** <list of files touched>
**Follow-ups:** <what comes next>
```

## 5. Update project state (if goal or blockers changed)

Write or overwrite `~/.claude/memory/projects/<slug>/state.md`:

```markdown
## Current goal
<what the project is trying to achieve right now>

## Blockers
<anything blocking progress, or "None">

## Next actions
- <immediate next step>
- <then this>
```

## 6. Update global memory (if you learned something new)

If this session revealed a new user preference, workflow rule, or important fact:
- Create or update `~/.claude/memory/global/<topic>.md` with frontmatter:
  ```
  ---
  name: <kebab-slug>
  description: <one-line summary>
  type: user|feedback|reference
  ---
  <content>
  ```
- Add or update the entry in `~/.claude/memory/global/MEMORY.md`

## 7. Confirm

Tell the user:
- What was saved (bullet list)
- Where it was saved (file paths)
- What will be restored next session
