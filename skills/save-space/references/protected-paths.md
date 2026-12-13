# Protected paths

Human-readable mirror of the protection list enforced by `scripts/ss-lib.sh`
(`ss_is_protected`). `sh scripts/ss-protected.sh PATH` exits 0 when safe and
exits 4 with `PROTECTED<TAB>reason` when not. `ss-trash.sh` refuses protected
paths with `REFUSED`, so the check cannot be skipped by accident.

A path is protected when **any component** matches (for example a file deep
inside a `.git` directory), not only when its prefix matches.

If the script and this file disagree, the script wins; fix this file.

## Built-in list

| Category | Patterns | Why |
|---|---|---|
| Credentials | `~/.ssh`, `~/.aws`, `~/.gnupg`, `~/.config/gcloud`, `~/.kube`, `~/.docker/config.json`, `.netrc`, `.env*`, `*.pem`, `*.key`, `*.p12`, `*.pfx`, `*.kdbx`, `id_rsa*`, `id_ed25519*`, `id_ecdsa*`, `~/.password-store` | Cannot be regenerated; loss locks you out of servers, clouds, or vaults |
| OS / app state | `~/Library/Keychains`, `~/Library/Application Support/Google/Chrome`, `~/Library/Application Support/Firefox`, `~/Library/Safari`, `~/.mozilla`, `~/.config/google-chrome`, `~/.config/chromium`, `~/.config/BraveSoftware` | Saved logins, cookies, extensions, and profiles |
| Source control | any `.git` component | History and unpushed work. Uncommitted changes in a repo are flagged by the agent, not checked by the script |
| VM / container disks | `*.qcow2`, `*.vmdk`, `*.vhd`, `*.vhdx`, `*.vdi`, `Docker.raw`, `~/.local/share/containers/podman/machine`, `~/Library/Containers/com.docker.docker` | Hold whole machines and volumes. Shrink them through the tool (see `tool-cleanup.md`, `platforms.md`), never by deleting |
| Media library bundles | `*.photoslibrary`, `*.aplibrary`, `*.lrcat`, `*.lrdata`, `*.lrlibrary`, `*.imovielibrary`, `*.fcpbundle`, `*.musiclibrary`, `*.tvlibrary` | Managed databases; editing inside corrupts the library |
| Mail / messages | `~/Library/Mail`, `~/Library/Messages` | Often the only copy |
| System | `/`, `/System`, `/usr`, `/etc`, `/bin`, `/sbin`, `/var`, `$HOME` itself, `~/.Trash`, `~/.local/share/Trash` | Breaks the OS; the Trash directories themselves are never trashed |

## Extending the list

Add your own globs, one per line, to `~/.config/save-space/protected`.
Lines starting with `#` are comments. Example:

```
# keep my thesis and raw photo archive
/home/me/Thesis/*
*/Archive/RAW/*
```

The user file can only add protection; it cannot remove built-in entries.

## What to do when a path is refused

- Tell the user which rule matched and skip the path.
- Never work around it (no bare `rm`, no moving the parent, no renaming).
- If the user wants space back from a protected area, use the owning tool
  (Docker/Podman prune, Photos "Optimize Storage", Mail "remove attachments")
  and show its dry-run first.
