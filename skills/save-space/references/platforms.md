# Platform notes

Detect the platform with `ss_os` from `scripts/ss-lib.sh`
(`macos|linux|wsl`). Tell the user which one was detected.

## macOS

- `~/Library` is hidden in Finder but holds most large caches. Survey it with
  `sh scripts/ss-list.sh -d 2 --include-hidden ~/Library/Caches` and see the
  Hidden hotspots table in `handlers.md`.
- Trash: `/usr/bin/trash` exists on macOS 14 and later. Older systems fall
  back to Finder via `osascript`. Per-volume Trash lives in `.Trashes`; the
  home Trash is `~/.Trash`.
- Age signals: `mdls -name kMDItemLastUsedDate -name kMDItemDateAdded FILE`
  often beats mtime for downloads and apps.
- APFS purgeable space: `ss-free.sh` prints it as the fourth field when
  `diskutil` provides it. The OS may reclaim it on its own, so do not count it
  as freed by this skill.
- Time Machine local snapshots can hold deleted data. Only on request:
  `tmutil listlocalsnapshots /` (list), and show the user
  `tmutil deletelocalsnapshots DATE` for them to approve.
- Terminal may need Full Disk Access to read some `~/Library` folders; report
  permission errors rather than working around them.

## Linux

- Well-known folders: use `xdg-user-dir DOWNLOAD|PICTURES|DOCUMENTS` when
  available, else `$XDG_*_DIR`, else `$HOME/Downloads` etc.
- Trash: `~/.local/share/Trash` (freedesktop). `trash-put` (trash-cli) or
  `gio trash` are used by `ss-trash.sh`. Without either, the holding dir is
  used and nothing is freed until the user deletes it.
- Age signals: mount options `noatime`/`relatime` mean atime is unreliable;
  use mtime and say so.
- Package-manager caches: see `tool-cleanup.md` (apt, journald, snap,
  flatpak need sudo).

## WSL

- Find the Windows user, in order of preference:
  - `cmd.exe /c "echo %USERNAME%" | tr -d '\r'`
  - `wslvar USERNAME`
  - `powershell.exe -NoProfile -Command '$env:USERNAME' | tr -d '\r'`
  Windows home is then `/mnt/c/Users/<name>`. Confirm it exists before use.
- Scans under `/mnt/c` are slow. Use `sh scripts/ss-run.sh -b LOG -- sh scripts/ss-list.sh -d 3 ...`,
  shallow depth, and poll the log. Report partial results on timeout.
- Recycle Bin: files under `/mnt/<drive>/` are sent to the Windows Recycle
  Bin by the `winbin` method of `ss-trash.sh`. It frees nothing until the
  Recycle Bin is emptied (user does this from Windows).
- The WSL distro's `.vhdx` does not shrink when files are deleted inside
  Linux. Never touch it (protected). **Print** these instructions for the
  user to run from Windows (PowerShell), after closing all WSL sessions:
  ```
  wsl --shutdown
  wsl --manage <distro> --set-sparse true      # newer WSL: auto-shrink going forward
  # or compact once (Hyper-V module):
  Optimize-VHD -Path <path-to-ext4.vhdx> -Mode Full
  # or with diskpart:
  diskpart
    select vdisk file="<path-to-ext4.vhdx>"
    attach vdisk readonly
    compact vdisk
    detach vdisk
  ```
  Find the path under `%LOCALAPPDATA%\Packages\...\LocalState\ext4.vhdx` or
  `%LOCALAPPDATA%\wsl\...`. Run `sudo fstrim -av` inside WSL first if
  supported.

## Cloud-synced folders

Detected by `ss_is_synced`: `Library/Mobile Documents` (iCloud Drive),
`Library/CloudStorage`, `iCloud*`, `Dropbox*`, `Google Drive*`, `OneDrive*`,
`/mnt/*/Users/*/OneDrive*`, and any directory containing `.dropbox`.

- Skipped by default (`ss-list.sh` reports `ss: synced-skip PATH`). Include
  only if the user explicitly asks (`--no-sync-skip`).
- Warn that deleting a synced file deletes it on every device and for
  shared folders, for other people.
- Placeholder (dataless / online-only) files occupy no local space
  (`alloc_bytes` is 0). Exclude them from reclaimable estimates.
- To free local space without deleting anything, use the provider's own
  "Free up space" / "Remove download" / "Online only" option and tell the
  user to do it; do not script it.
- mtime on synced files may reflect sync time, so age findings are weaker.
