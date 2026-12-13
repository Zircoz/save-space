# Tool-native cleanup

Always prefer the owning tool's own cleanup over deleting files from its
cache directory. For every row: run the **size / dry-run** command first, show
the output to the user, and get explicit approval before the **native cleanup**.
Run every command through `sh scripts/ss-run.sh -- CMD ...` so it has a timeout.

Freed space is measured only with `sh scripts/ss-free.sh PATH` before and
after, never taken from the tool's own message. Commands that need `sudo`
are shown to the user to run or approve; do not escalate silently.
In non-interactive mode run only the detect and size/dry-run columns.

| Cache | Detect | Size / dry-run | Native cleanup | Notes |
|---|---|---|---|---|
| uv | `uv cache dir` | `uv cache dir` then `sh scripts/ss-run.sh -- du -sk "$(uv cache dir)"` | `uv cache clean` (or `uv cache prune` for unused only) | Prune is the gentler option |
| npm | `npm config get cache` | `npm cache verify` | `npm cache clean --force` | Cache is rebuilt on demand |
| pnpm | `pnpm store path` | `pnpm store status` and `du` on the store path | `pnpm store prune` | Hard-linked into projects; prune only removes unreferenced packages |
| yarn | `yarn cache dir` | `du` on that dir | v1: `yarn cache clean`; berry: `yarn cache clean --all` | Check `yarn --version` first |
| pip | `pip cache dir` | `pip cache info` | `pip cache purge` | |
| Homebrew | `brew --cache` | `brew cleanup -n` | `brew cleanup -s`; deeper: `brew cleanup --prune=all` | `-n` is dry-run. `-s` also scrubs the download cache |
| cargo | `ls "${CARGO_HOME:-$HOME/.cargo}"` | `du` on `registry` and `git` subdirs | No built-in global clean. Use the `cargo-cache` tool if installed (`cargo cache -i` to preview); else per-project `cargo clean` after approval, or move the cache dirs with `ss-trash.sh` | Never touch `~/.cargo/bin` or `config.toml` |
| Go | `go env GOCACHE GOMODCACHE` | `du` on both paths | `go clean -cache`; `go clean -modcache` | Modcache is re-downloaded; needs network afterwards |
| Gradle | `~/.gradle/caches` | `du` on `~/.gradle/caches` | Stop daemons `gradle --stop`, then move `~/.gradle/caches` via `ss-trash.sh` after approval | No dry-run; leave `~/.gradle/gradle.properties` alone |
| Maven | `~/.m2/repository` | `du` on it | Move `~/.m2/repository` via `ss-trash.sh` after approval | Keep `~/.m2/settings.xml` (may hold credentials) |
| Docker | `docker info` works | `docker system df` | `docker system prune`; build cache: `docker builder prune`; add `-a` only with explicit approval | Never run with `--volumes` unless the user names the volumes. On Docker Desktop the disk image (`Docker.raw`) may not shrink until Docker Desktop is restarted or "Reclaim space" is used in its settings |
| Podman | `podman info` works | `podman system df` | `podman system prune`; images: `podman image prune -a`; then `podman machine ssh sudo fstrim -av` | The `fstrim` step lets the machine's disk image shrink on the host. macOS and WSL use a machine; native Linux does not need it |
| Xcode | `xcrun simctl list` | `du` on `~/Library/Developer/Xcode/DerivedData` and `~/Library/Developer/CoreSimulator` | `xcrun simctl delete unavailable`; DerivedData via `ss-trash.sh` after approval (it is rebuilt) | Do not delete `~/Library/Developer/Xcode/Archives` without asking: they hold App Store symbols |
| conda | `conda info` | `conda clean --all --dry-run` | `conda clean --all` | Do not delete `envs/` directories by hand; use `conda env remove -n NAME` |
| apt (Debian/Ubuntu) | `apt-get --version` | `du -sk /var/cache/apt/archives` | `sudo apt-get clean` | Needs sudo |
| journald | `journalctl --disk-usage` | same | `sudo journalctl --vacuum-size=200M` | Needs sudo; pick a size with the user |
| flatpak | `flatpak --version` | `flatpak uninstall --unused` (answer no to preview) | `flatpak uninstall --unused` | Lists what would go before asking |
| snap | `snap list --all` | list entries marked `disabled` | `sudo snap remove NAME --revision=REV` for each disabled revision | Each disabled entry is an old revision |
| `~/.cache` per app | `ls ~/.cache` | `sh scripts/ss-list.sh -d 1 --include-hidden ~/.cache` then `du` per app | Use the app's own clear-cache option if it has one; else `ss-trash.sh` the specific subdirectory after approval | Skip browser profiles (protected). Caches are regenerated but may cost time or bandwidth |

## Procedure

1. Check the tool exists (`command -v TOOL`); skip the row if not.
2. Run the size / dry-run command; show output.
3. Ask for approval for that one row.
4. Record `sh scripts/ss-free.sh PATH` before; run the native cleanup; record after.
5. Report the difference as freed space. If a prune only moved data to a
   machine-internal disk (Podman, Docker Desktop), say the host disk may not
   shrink until the trim or restart step has run.
