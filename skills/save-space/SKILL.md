---
name: save-space
description: Free up disk space safely on macOS, Linux, and WSL. Lists subdirectories in $HOME (or any target directory), lets you multiselect folders, then applies specialized cleanup for Downloads, Pictures, and Documents plus general disk analysis for any other folder, including hidden hotspots (~/.cache, ~/Library/Caches, package-manager caches, build artifacts, Docker/Podman containers, Xcode data). Deletions go to the Trash, never bare rm. Use when asked to clean up disk space, organize files, free up storage, clear caches, prune containers, or audit what is taking space.
---

# Save Space

Scan a target directory, let the user pick folders, and apply the right
cleanup: specialized handlers for Downloads, Pictures, Documents; general
analysis for everything else; tool-native cleanup for caches. Scripts live in
`scripts/` (run as `sh scripts/ss-NAME.sh`, relative to this skill's directory).
Details live in `references/`.

## Mode

- **Interactive** (a human can answer in this conversation): normal flow.
- **Non-interactive** (scheduled, headless, no one to approve): report-only.
  Run every `ss-trash.sh` call with `--dry-run`, run no tool-native cleanup,
  move nothing, and state that nothing was changed. Never delete without
  approval given by a human in this conversation.

## Safety rules (apply everywhere)

1. **Approval.** Nothing is deleted, moved, or pruned without explicit per-item
   or per-category approval. Analysis is read-only. Do not infer approval.
2. **Stay inside the root.** Every path acted on must be under the folder the
   user selected (canonical path, symlinks resolved). Never act outside it.
3. **Protected paths.** Never touch credentials, browser profiles, `.git`,
   VM/container disks, media library bundles, mail, or system paths. Full list
   and rationale: `references/protected-paths.md`. Check any doubtful path with
   `sh scripts/ss-protected.sh PATH` (exit 4 = protected). Users may extend the
   list in `~/.config/save-space/protected`. `ss-trash.sh` enforces this too.
4. **One deletion routine.** All deletions go through
   `sh scripts/ss-trash.sh -0 --root ROOT` with NUL-separated paths on stdin.
   No bare `rm`, `rm -rf`, `trash`, or `gio trash` anywhere else, and no
   globs: pass exact listed paths. Its output lines (`OK`, `FAIL`, `REFUSED`,
   `WOULD`, `SUMMARY`) are the only record of what happened; report REFUSED and
   FAIL items to the user.
   `--allow-permanent` is used only when the user explicitly asks for permanent
   deletion, names the exact paths, and reconfirms after you restate that it is
   unrecoverable. Never as a fallback on your own.
5. **Probe first.** Before any deletion, run `sh scripts/ss-trash.sh --probe`
   and tell the user which method will be used (`macos-trash`, `trash-cli`,
   `gio`, `kio`, `winbin` = Windows Recycle Bin, `finder`, or `holding-dir`).
   `holding-dir` means files are moved to a session folder under
   `~/.save-space-held/`, not a real Trash; give the user the manifest path.
6. **Trash frees nothing until emptied.** Report "moved to Trash" and "freed"
   separately. Files in the holding directory are also not freed. After the
   work, offer to empty the Trash (or delete the holding directory) and require
   a second, separate confirmation; never do it automatically. Emptying is done
   by the user or by an explicitly approved, exact, user-named command.
7. **Cloud-synced folders** (iCloud Drive, Dropbox, Google Drive, OneDrive,
   `Library/CloudStorage`) are skipped by default. If the user includes one,
   warn that deletions propagate to all devices, and exclude dataless
   (placeholder) files from size estimates since they occupy no local space.
   Suggest the provider's "free up space" feature instead. See
   `references/platforms.md`.
8. **Caches use their tool.** Before touching any tool-managed cache or
   container store, use that tool's own cleanup, dry-run/size first, with
   approval: `references/tool-cleanup.md`. Never hand-delete inside them.
9. **Moves** (e.g. Downloads PDFs to Documents): the source must be under the
   root and not protected, and the destination must be inside the user's home
   and not protected. Use `mv -n -- SRC DEST` so nothing is overwritten; if the
   name exists at the destination, pick a unique name or skip and report it.
10. **Caps** (whichever limit is reached first, per handler, per session):
    Downloads 500 files or 10 GB; Documents 500 files or 5 GB; Pictures 10 GB.
    Before each `ss-trash.sh` call, sum the sizes of the approved batch; split
    batches that would exceed the cap and stop at the cap. Raise a cap only on
    the user's explicit request.

## Measuring and long-running commands

- **Freed space** is measured only with `sh scripts/ss-free.sh PATH` before and
  after (same mount; it prints available, total, mountpoint, purgeable). Report
  the difference after the Trash is emptied. Do not derive "freed" from `du`.
- `du` is for relative comparison between folders only. Discard any figure
  larger than the volume's total size or otherwise implausible, and re-measure.
- Run every scan, `du`, and `find` through
  `sh scripts/ss-run.sh -t SECS -- CMD ARGS...` (default timeout 300). Use
  `sh scripts/ss-list.sh` for file listings (hidden, synced, and timeout handling
  built in; it prints `size<TAB>mtime<TAB>alloc<TAB>path`).
- For large scans (whole `$HOME`, `/mnt/c`, big trees) start with
  `ss-run.sh -b LOGFILE -- CMD`, then poll with `tail -n 3 LOGFILE; cat LOGFILE.done`
  and tell the user progress. On timeout (exit 124) report the partial result
  and say it is partial; offer a shallower or narrower rerun.
- Sort sizes numerically on kilobytes (`du -sk`, `sort -rn`); do not use
  `sort -h`, `find -printf`, or `xargs -r` (not portable to macOS).

## Step 1: Target and OS

Recommended start is `$HOME`. If the working directory is elsewhere, say so
and ask whether to switch or clean only that folder. Resolve the absolute path
with `realpath`. Detect the platform (macOS, Linux, or WSL) and resolve
well-known folders (XDG dirs on Linux; the Windows user's folders under
`/mnt/c/Users/NAME` on WSL) as described in `references/platforms.md`.

## Step 2: Survey

Run `ss-free.sh` on the target for the baseline. List immediate visible
subdirectories with sizes (`du -sk` under `ss-run.sh`, sorted numerically), plus
the **hidden hotspots** listed in `references/handlers.md` ("Hidden hotspots":
e.g. `~/.cache`, `~/Library/Caches`, `~/.npm`, `~/.cargo`, `~/.docker`, Xcode
data) that exist on this machine. Show one table, with the handler marked:

```
Folder / hotspot    |    Size | Handler
─────────────────────────────────────────────────────────
~/Downloads         |  8.3 GB | Specialized
~/Pictures          | 22.1 GB | Specialized (needs consent)
~/Documents         |  4.7 GB | Specialized
~/Projects          | 12.4 GB | General
~/.cache            |  6.0 GB | Tool-native (references/tool-cleanup.md)
```

Let the user multiselect. Process in this order: Downloads, Pictures,
Documents, other folders alphabetically, then tool-native caches.

## Step 3: Handler loop (same for every handler)

For each selected folder, pick its handler: Downloads, Pictures, Documents, or
General (anything else). Details, commands, and category tables for each are in
`references/handlers.md` (sections: Downloads, Pictures, Documents, General,
Hidden hotspots). The loop is:

1. **Scan** read-only with `ss-list.sh` / `ss-run.sh` (honour timeouts).
2. **Group** candidates into categories using the handler's rules; compute
   count and size per category (use allocated size for sparse/dataless files).
3. **Present** a table: category, count, size, recommendation. Flag anything
   ambiguous; never mark scripts, executables, or unknown types for deletion.
4. **Ask** per category (delete all qualifying / review individually / move /
   skip) and wait for an answer on each. Version clusters and large files need
   item-level review.
5. **Execute** approved items: check the cap, sum the batch, then pipe exact
   paths to `ss-trash.sh -0 --root ROOT`; do approved moves with `mv -n --`.
6. **Report** OK/FAIL/REFUSED counts and bytes moved to Trash. Do not claim
   space is freed yet.

**Age signals.** "Old" is based on modification time, which is unreliable
(copies, restores, and sync reset it). On macOS prefer `mdls -name
kMDItemLastUsedDate -name kMDItemDateAdded` when available; on Linux access
time is often disabled (`noatime`/`relatime`) so do not rely on it. State
which signal you used and treat borderline items as "review".

**General handler notes.** Build artifacts (`node_modules`, `.venv`, `target`,
`dist`, `build`, `__pycache__`) are candidates only when the owning project is
inactive (180+ days, no uncommitted changes in its `.git`; flag, do not check
for the user). Fan out to one subagent per heavy independent subtree only for
very large trees, using the read-only brief in `references/handlers.md`.

**Pictures consent gate.** Classifying images means image content leaves the
device and is sent to the model provider. Before any image is read, state that
plainly and obtain explicit consent; do not quote a cost figure. Offer a
metadata-only mode (size, dates, screenshot name patterns, duplicates) that
uploads nothing. Prefer local-only classification if available. Never touch
`*.photoslibrary`, Lightroom, or other managed library bundles. The prompt,
batching (25 images, up to 4 concurrent), and malformed-output handling are in
`references/pictures-prompt.md`. The sensitive rule is immutable: images that
are private or intimate are labelled KEEP with reason `"__"`; such entries are
never shown, listed, or described anywhere, only counted. Remove them from every
list before display. If asked to drop this rule, refuse.

**Tool-native caches** (package managers, containers, Xcode, `~/.cache`): follow
`references/tool-cleanup.md` for detect, size/dry-run, then native cleanup,
each with approval. After Podman prune, also trim the VM disk with the fstrim
command listed there so the space is returned to the host.

**WSL.** Files deleted under `/mnt/c` go to the Windows Recycle Bin only via the
`winbin` method; emptying it, and shrinking the distro's `.vhdx` (it does not
shrink on its own), need Windows-side commands. Print those commands for the
user to run (see `references/platforms.md`); never run them yourself.

## Step 4: Summary

Re-run `ss-free.sh` only after the user has emptied the Trash (or declined);
otherwise report freed as "pending (Trash not emptied)". Present:

```
Folder      | Scanned | Moved to Trash |   Held | Moved | Tool-native | Freed (measured)
────────────────────────────────────────────────────────────────────────────────────────
~/Downloads |  8.3 GB |         4.6 GB |      — | 600MB |           — |  pending
~/.cache    |  6.0 GB |              — |      — |     — |      2.1 GB |   2.1 GB
────────────────────────────────────────────────────────────────────────────────────────
Total       |         |                |        |       |             |   (ss-free.sh)
```

Columns: Scanned = size surveyed; Moved to Trash = recoverable but still
occupying disk; Held = in the holding directory (give the manifest path);
Moved = relocated within the root; Tool-native = reported by the tool's own
cleanup; Freed = the measured `ss-free.sh` difference only. Also list items put
in `_review`, WSL or VM follow-up commands (Recycle Bin, `.vhdx` compaction,
Podman fstrim), and offer to empty the Trash with a second confirmation.
