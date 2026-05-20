---
description: Save a specific fact, preference, or rule to persistent memory
---

# /remember

The user wants to remember something specific. Execute all steps.

## 1. Identify the type

- `user` — who they are, role, expertise, tech stack, preferences
- `feedback` — workflow rules (what to do, what to avoid, and why)
- `project` — project-specific fact, decision, or context
- `reference` — pointer to an external resource (URL, tool, doc)

## 2. Choose the file

- `user`, `feedback`, `reference` → `~/.claude/memory/global/<slug>.md`
- `project` → `~/.claude/memory/projects/<slug>/<topic>.md`
  - Detect project slug from CWD basename, or ask if ambiguous

## 3. Write with frontmatter

```markdown
---
name: <kebab-slug>
description: <one-line summary — used to decide relevance in future sessions>
type: <user|feedback|project|reference>
---

<content>

For feedback type, add:
**Why:** <the reason — a past incident, strong preference, or constraint>
**How to apply:** <when and where this rule kicks in>
```

## 4. Update the index

Add or update the entry in `~/.claude/memory/global/MEMORY.md`:
```
- [Title](filename.md) — <one-line hook, under 100 chars>
```

## 5. Confirm

Tell the user:
- What was saved
- Where (file path)
- How it will affect future sessions (be specific)
