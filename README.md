# save-space

Reusable agent skills for AI coding assistants — compatible with the [Agent Skills](https://agentskills.io) open standard and installable via the [`npx skills`](https://github.com/vercel-labs/skills) CLI.

Works with Claude Code, Cursor, Codex, OpenCode, and [70+ other agents](https://github.com/vercel-labs/skills#supported-agents).

---

## Skills

### `save-space`

One skill that covers everything: scans `$HOME` (or any directory), lets you
**multiselect** which subfolders to process, then applies the right cleanup
strategy for each one.

| Folder | Strategy |
|--------|----------|
| `~/Downloads` | Categorizes by type (installers, archives, PDFs, images…), flags stale and duplicate files, produces a per-category approve-or-skip plan |
| `~/Pictures` | After explicit consent (image content is sent to the model provider), classifies images as Keep / Safe to Delete / Needs Review using rules you confirm upfront. A metadata-only mode with no upload is available |
| `~/Documents` | Detects version-cluster proliferation (`report_v1`, `report_FINAL`…), surfaces large PDFs and stale files — without imposing any folder structure |
| Any other folder | General disk analysis: top space consumers, old files, build artifacts and caches — fan-out subagents for very large trees |
| Hidden caches | Surveys known hotspots (`~/Library/Caches`, `~/.cache`, Xcode, Docker/Podman, package managers) and uses each tool's own cleanup command first |

**Use when:** asked to free up disk space, clean up downloads/photos/documents,
organize files, or audit what is taking up storage.

**How it works:**
1. Confirms your target directory and platform (macOS, Linux, or WSL)
2. Lists subdirectories and hidden hotspots with sizes and lets you pick which to process
3. Applies the right handler for each selected folder in sequence
4. Waits for explicit per-category or per-item approval before touching anything
5. Reports what was scanned, moved to Trash, moved, and actually freed

**Safety behaviour:**
- **Trash is not freed space.** Deleted files go to the Trash (or a holding
  directory) and free nothing until emptied. The skill reports "moved to
  Trash" separately and only empties it after a second confirmation.
- **Freed space is measured, not estimated:** `df`-based before/after figures
  from `scripts/ss-free.sh`; `du` is used for relative breakdowns only.
- **Tool-native cleanup first:** caches are cleaned with the owning tool
  (`uv cache clean`, `brew cleanup`, `docker system prune`, …) after a
  dry-run or size check is shown and approved.
- **Protected paths:** credentials, `.git`, browser profiles, VM/container
  disks, photo/media libraries, mail and system directories are refused by
  the deletion script. Add your own globs in `~/.config/save-space/protected`.
- **Cloud sync:** iCloud, Dropbox, Google Drive and OneDrive folders are
  skipped by default, since deleting there deletes on every device.
- **Caps** per session limit how much one run can remove.
- **Non-interactive runs are report-only:** nothing is deleted without a
  human approving it in the conversation.

**Privacy:** Nothing leaves your device except when you consent to Pictures
classification, which sends image content to the model provider; you can choose
the metadata-only mode instead. An immutable rule ensures that private or
intimate images are labelled Keep, and the skill itself never lists them
(only a count is shown), regardless of any other rule changes.

## Platforms

macOS, Linux, and Windows via WSL. WSL notes cover the Windows user folder,
the Recycle Bin, slow `/mnt/c` scans, and compacting the `.vhdx` disk image
(instructions are printed for you to run from Windows).

## Requirements

A POSIX `sh` and standard tools (`find`, `df`, `du`, `sort`, `stat`). No other
dependencies. Optional: a Trash utility (`/usr/bin/trash`, `trash-put`,
`gio`), otherwise a holding directory is used.

---

## Installation

Install using [`npx skills`](https://github.com/vercel-labs/skills) — no global install required:

```bash
# Install for the current project
npx skills add Zircoz/save-space

# Install globally (available across all your projects)
npx skills add Zircoz/save-space -g

# Target a specific agent
npx skills add Zircoz/save-space -a claude-code
```

The CLI symlinks the skill into your agent's config directory (e.g. `.claude/skills/` for Claude Code). Use `--copy` if you prefer an independent copy over a symlink.

---

## Usage

Once installed, invoke the skill directly:

```
/save-space
```

Claude Code discovers skills in `.claude/skills/` (project-scoped) and
`~/.claude/skills/` (global). Other agents follow their own paths — the
`npx skills` CLI handles placement automatically.

---

## Skill format

Skills follow the [Agent Skills open standard](https://agentskills.io): a directory containing a `SKILL.md` file with YAML frontmatter.

```
save-space/
├── SKILL.md
├── references/
│   ├── protected-paths.md
│   ├── tool-cleanup.md
│   ├── platforms.md
│   ├── handlers.md
│   └── pictures-prompt.md
└── scripts/
    ├── ss-lib.sh
    ├── ss-list.sh
    ├── ss-free.sh
    ├── ss-run.sh
    ├── ss-trash.sh
    ├── ss-protected.sh
    ├── README
    └── test.sh
```

```yaml
---
name: save-space
description: Free up disk space interactively. Lists subdirectories in $HOME (or any target directory)…
---

# Save Space

[instructions...]
```

**Required frontmatter fields:**

| Field | Rules |
|---|---|
| `name` | Lowercase, hyphens only, max 64 chars |
| `description` | What it does and when to use it, max 1024 chars |

The description is loaded into Claude's context at startup (~100 tokens). The full `SKILL.md` body is only loaded when the skill is triggered — so adding skills has minimal context cost until they're actually used.

---

## Contributing a skill

1. Create a directory under `skills/` named after your skill
2. Add a `SKILL.md` with frontmatter and clear step-by-step instructions
3. Optionally add `references/` (loaded on demand) and `scripts/` (POSIX `sh`, tested with `scripts/test.sh`) for supporting files
4. Open a PR — the `npx skills add Zircoz/save-space` command will pick it up automatically

See the [Agent Skills best practices](https://platform.claude.com/docs/en/agents-and-tools/agent-skills/best-practices) guide for authoring tips.

---

## References

- [Agent Skills open standard](https://agentskills.io)
- [`npx skills` CLI](https://github.com/vercel-labs/skills) — package manager for agent skills
- [Claude Code skills docs](https://code.claude.com/docs/en/skills)
- [Anthropic skills repository](https://github.com/anthropics/skills) — official example skills
- [Agent Skills Directory](https://www.skills.sh) — community skill discovery
