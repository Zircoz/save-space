# Handlers

Per-folder strategies. Commands are relative to the skill directory. All
deletions go through `sh scripts/ss-trash.sh` (see SKILL.md for caps, consent,
and the Trash-is-not-freed rule). Moves stay inside the user's root.

Listing output is `size_bytes<TAB>mtime_epoch<TAB>alloc_bytes<TAB>path`.
Use `-0` whenever the list feeds another command.

## Age signals

mtime is the default "age", but it can mislead: copies and extractions reset
or preserve it arbitrarily, and synced files may show sync time. Alternatives:

- macOS: `mdls -name kMDItemLastUsedDate -name kMDItemDateAdded FILE`
  (slow per file; use for the final candidate list only).
- Linux: atime is unreliable under `noatime`/`relatime`; birth time is
  unreliable on many filesystems.

State which signal was used when you present ages.

## Downloads

```
sh scripts/ss-list.sh -d 1 DL                      # biggest files first
sh scripts/ss-list.sh -d 1 -a 90 -n 50 DL          # older than 90 days
sh scripts/ss-list.sh -d 1 DL -- '*.dmg' '*.exe' '*.deb' '*.rpm' '*.pkg' '*.AppImage' '*.msi'
```

| Category | Extensions / patterns | Default posture |
|---|---|---|
| Installers | `.dmg` `.exe` `.deb` `.rpm` `.pkg` `.AppImage` `.msi` | Delete if >30 days old |
| Archives | `.zip` `.tar.gz` `.tar.bz2` `.rar` `.7z` `.gz` `.tgz` | Delete if >90 days old |
| PDFs | `.pdf` | Move to Documents |
| Images | `.jpg` `.jpeg` `.png` `.heic` `.gif` `.webp` | Move to Pictures |
| Videos | `.mp4` `.mov` `.mkv` `.avi` `.webm` | Flag size; ask |
| Audio | `.mp3` `.flac` `.wav` `.m4a` `.ogg` | Flag; ask |
| Documents | `.docx` `.xlsx` `.pptx` `.odt` `.csv` `.txt` `.md` | Move to Documents |
| Scripts / executables | `.sh` `.py` `.js` `.bin` | Flag only; never auto-delete |
| Other | anything else | Flag; ask |

**Duplicates:** names equal after stripping trailing ` (1)`, ` (2)`, `_copy`,
`_2`, `- Copy`, with identical size, are likely duplicates. Offer the older
copy as the deletion candidate; confirm with a checksum (`cksum`) before
approval when the user asks for certainty.

Summary table per category: Count | Size | Recommendation. Ask for each
category: delete all qualifying, review individually, move, or skip.
Only entries in the user's approved batch go to `ss-trash.sh`.

## Pictures

Extensions: `jpg jpeg png heic gif webp tiff tif raw bmp`.

```
sh scripts/ss-list.sh -n 20 PIC -- '*.jpg' '*.jpeg' '*.png' '*.heic' '*.raw' '*.tiff'
sh scripts/ss-list.sh -n 30 PIC -- 'Screenshot*' 'Screen Shot*' 'Capture*'
```

- Skip managed bundles entirely (`*.photoslibrary`, `*.aplibrary`, `*.lrlibrary`
  etc.); they are protected. Tell the user to use the app's own tools.
- Report image count, size, screenshot count and size.
- Before any classification, run the consent gate in `pictures-prompt.md`.
- **Metadata-only mode** (no upload): use size, mtime, dimensions if a local
  tool provides them, filename patterns (`Screenshot*`, `IMG_####` bursts with
  near-identical sizes and timestamps), and exact-duplicate checksums.
  Everything ambiguous goes to REVIEW; nothing is deleted on metadata alone
  except exact duplicates the user approves.
- Approved SAFE_TO_DELETE go to `ss-trash.sh`. REVIEW items are moved to
  `PIC/_review/` (never deleted). Only the labels and counts of KEEP items are
  shown; entries with reason `__` are never listed (counts only).

## Documents

```
sh scripts/ss-list.sh -n 30 DOC                  # large files
sh scripts/ss-list.sh -n 20 DOC -- '*.pdf'       # large PDFs
sh scripts/ss-list.sh -a 730 -n 30 DOC           # stale (2+ years)
sh scripts/ss-list.sh --sort mtime DOC > "$SESSION/docs.tsv"   # for clusters
```

Empty directories: `find DOC -type d -empty` (low priority; group approval ok).

**Version clusters:** group filenames by base name after stripping trailing
markers: `_v1.._vN`, `_final/_FINAL/_Final`, `_draft/_DRAFT`,
`_copy/_Copy/_COPY`, `(1)/(2)/(3)...`, `_old/_bak/_backup`,
`-revised/-updated/-new`. A base name producing 3 or more distinct files is a
cluster. Show every member with size and date. Never assume the newest is the
only one worth keeping.

Report four sections: Version clusters; Large files (>50 MB, top 20); Stale
files (2+ years; mtime caveat for synced files); Empty folders. Approval is
per item or per cluster; do not batch-delete clusters or large files without
item review. Keep the temp file list inside the session directory and remove
only that file afterwards.

## General (any other folder)

```
sh scripts/ss-run.sh -- du -k -d 1 TARGET        # per-folder breakdown (relative only)
sh scripts/ss-list.sh -n 30 TARGET               # largest files
sh scripts/ss-list.sh -a 180 -n 30 TARGET        # not modified in 180 days
```

Find build artifacts and caches (names: `node_modules`, `.venv`, `dist`,
`build`, `target`, `__pycache__`, `.cache`, `.DS_Store`) with:

```
find TARGET \( -name node_modules -o -name .venv -o -name dist -o -name build -o -name target -o -name __pycache__ -o -name .cache \) -prune -print
```

Then size each hit with `ss-run.sh -- du -sk PATH`. Rules:

- `node_modules` and `.venv` are candidates only when the owning project has
  had no change in 180 days (newest mtime of project files outside them);
  they are regenerable but cost time and bandwidth.
- Anything that has a native cleanup (see `tool-cleanup.md`) uses it.
- Skip protected paths and synced folders (see `platforms.md`).

Table: Category | Path | Size | Last modified | Reclaimable | Confidence
(high/med/low), ordered by reclaimable x confidence, with a running total.
Call out ambiguous items.

### Fan-out rule

Single agent by default. Fan out only when the tree is very large and the
heavy subdirectories from the `du -d 1` breakdown are roughly independent;
one heavy subtree per subagent. Brief:

> Analyze only `<subtree>`. Run the General-handler scan commands scoped to
> it. Report back: total size, top space consumers, deletion candidates (size,
> age, category), and any risky-to-delete items. Return aggregated findings
> only, no per-file dumps. Do not delete or move anything.

## Hidden hotspots

Hidden or system locations that often hold the most space. Survey sizes with
`sh scripts/ss-run.sh -b LOG -- du -sk PATH` for big ones. Prefer tool-native
cleanup (`tool-cleanup.md`); `ss-trash.sh` for the rest, after approval.
Protected paths (`protected-paths.md`) are never deleted.

| Path | What it is | Preferred cleanup |
|---|---|---|
| `~/Library/Caches` | Per-app caches (macOS) | Per-app subfolder via `ss-trash.sh`; skip folders of apps currently running |
| `~/Library/Developer/Xcode/DerivedData` | Xcode build output | `ss-trash.sh` (rebuilt on demand) |
| `~/Library/Developer/CoreSimulator` | iOS simulators and runtimes | `xcrun simctl delete unavailable` (tool-cleanup) |
| `~/Library/Containers` | Sandboxed app data | Inspect per app; Docker's folder is protected; use the app's own settings |
| `~/.cache` | Per-app caches (Linux, some macOS tools) | Per-app subfolder; app's own clear option first |
| `~/.npm` | npm cache | `npm cache clean --force` |
| `~/.pnpm-store` | pnpm content store | `pnpm store prune` |
| `~/.yarn` | yarn cache | `yarn cache clean` (v1) / `--all` (berry) |
| `~/.pyenv` | Python versions | `pyenv uninstall VERSION` for unused ones; ask |
| `~/.local/share/containers` | Podman images, volumes | `podman system prune`, then fstrim; `.../podman/machine` is protected |
| `~/.docker` | Docker CLI config and contexts | Do not delete; `config.json` is protected. Use `docker system prune` for space |
| `~/.cargo` | Cargo registry and git checkouts | See cargo row in tool-cleanup; keep `bin/` |
| `~/.rustup` | Rust toolchains | `rustup toolchain list`, then `rustup toolchain uninstall NAME` for unused ones |
| `~/go/pkg` | Go module cache | `go clean -modcache` |
| `~/.gradle` | Gradle caches and wrappers | See gradle row in tool-cleanup |
| `~/.m2` | Maven local repository | See maven row; keep `settings.xml` |
| `~/.conda`, `~/miniconda3` | Conda packages and envs | `conda clean --all`; remove envs with `conda env remove` |
| `~/.local/share/Trash`, `~/.Trash` | Already-trashed files | Offer to empty, with a separate second confirmation; this is where freed space really appears |
| `~/.local/share/Steam`, `~/.var/app` | Game and Flatpak app data | Use the app's own uninstall / `flatpak uninstall --unused` |
