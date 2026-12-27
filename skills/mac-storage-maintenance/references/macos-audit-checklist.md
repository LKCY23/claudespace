# macOS Storage Audit Checklist & Known Pitfalls

Load this reference during **Phase 2 (Tiered Read-Only Audit)** or when
investigating a specific storage category.

## 1. Dissecting macOS "System Data / 系统数据"

In macOS System Settings → Storage, **System Data** is a catch-all bucket for
everything not classified under Applications, Documents, Photos, Developer, or
Trash. When System Data balloons to tens or hundreds of GB, break it down
systematically across these six buckets instead of guessing:

| Bucket | Typical Paths | Common Culprits | Safe Handling Rule |
|---|---|---|---|
| **Sandboxed App Containers** | `~/Library/Containers/`, `~/Library/Group Containers/` | Docker (`Docker.raw`), WeChat (`com.tencent.xinWeChat`), UTM VMs, Lark/Office/Adobe shared containers | Usually the #1 contributor. Handle Docker via Docker CLI, VMs via Archive-Verify-Delete, and WeChat/Lark inside each app's Settings → Storage. |
| **Application Support** | `~/Library/Application Support/` | Edge Service Worker `CacheStorage`, Chrome on-device AI model, Lark updates/data, **iPhone/iPad backups (`MobileSync/Backup`)**, Steam games, VS Code/Cursor extensions, Xcode simulators | Inspect top subdirs first. Never delete `MobileSync/Backup` before confirming iCloud or another backup exists; clear browser site data / AI models in browser settings. |
| **Caches & Logs** | `~/Library/Caches/`, `/Library/Caches/`, `~/Library/Logs/`, `/Library/Logs/` | Package caches (`pip`, `uv`, `Homebrew`), browser/Lark caches, `*-updater` leftover zips, huge crash/daemon logs | Pure download caches & old updater zips are Tier 1; inspect logs before truncating/removing. |
| **APFS Snapshots & OS Updates** | `tmutil listlocalsnapshots /`, `diskutil apfs listSnapshots /System/Volumes/Data`, `/Library/Updates/` | Time Machine local snapshots, macOS update prep snapshots (`com.apple.os.update-MSUPrepareUpdate`), staged OS installers | Often invisible to `du`. Complete/reboot pending macOS updates rather than deleting `/Library/Updates` blindly; only thin/delete Time Machine snapshots with explicit user approval. |
| **Hidden `$HOME/.*` Dirs** | `~/.lume`, `~/.codex`, `~/.agentsview`, `~/.cache`, `~/.npm`, `~/.ollama` | Stopped VMs, agent session transcripts, model weights (`huggingface`, `qmd`, `ollama`) | macOS frequently counts dot-directories under System Data. Check active-tool traps (`qmd`, `codex-primary-runtime`) before proposing cleanup. |
| **System VM, Temp & Toolchains** | `/private/var/vm/`, `/private/var/folders/`, `/usr/local/`, `/opt/homebrew/` | Swap files / `sleepimage`, per-user temp caches, old TeX Live / Homebrew versions | **Never manually `rm -rf` `/private/var/vm/*` or live `/private/var/folders/*`** — a reboot safely reclaims swap/temp. Audit `/usr/local` and `/opt/homebrew` via package managers or toolchain checks. |

**Spotlight / GUI bar lag:** After major cleanups, macOS System Settings'
Storage bar can keep over-reporting System Data until Spotlight finishes
re-indexing or the Mac restarts. Always use `df -k /System/Volumes/Data` as the
source of truth.

## 2. Docker (`~/Library/Containers/com.docker.docker`)

- **Do not auto-start Docker Desktop** without telling the user; if the daemon
  is stopped or fails on `com.docker.vmnetd` (admin helper needed), stop and
  report it — never delete `Docker.raw` by hand, because that wipes volumes too.
- Run `docker system df` and inspect all four buckets separately:
  - **Dangling images (`<none>:<none>`)**: Usually the safest, highest-yield win
    (`docker image prune -f`, **not** `-a` unless approved).
  - **Tagged/specific images**: List project, age, container references, and
    unique size; delete approved IDs with `docker image rm --no-prune <id...>`.
  - **Stopped containers (check writable layer!)**: Even when small, a
    container's writable layer can hold irreplaceable files written outside
    mounted volumes (e.g., local DBs, configs, generated outputs) that are
    permanently lost when the container is removed. Before proposing removal,
    inspect exit age, project ownership, writable-layer size (`docker ps -as` /
    `docker system df -v`), and filesystem changes (`docker diff <container>`).
    If valuable data lives in the writable layer, export (`docker cp` or
    `docker export`) to a user-approved destination and verify SHA-256 checksums
    first.
  - **Build cache**: Separate **private reclaimable** cache (`docker builder
    prune` or specific BuildKit IDs) from cache shared with retained images.
  - **Local volumes (HIGH RISK)**: Volumes (alongside container writable
    layers) hold persistent user files or databases that cannot be regenerated
    once removed (e.g., agent sandbox volumes like `sandbox-vol-*`). Before
    deleting any volume group:
    1. Verify 0 containers are attached and check whether the owning app's DB
       still references them.
    2. Inspect **all** contents including hidden dotfiles and dot-directories
       (e.g., `.git`, `.env`, application state/config). Export all user data
       (including hidden entries) to a user-approved folder and verify SHA-256
       checksums before `docker volume rm`. Exclude specific dot-directories
       (such as `.cache`, `.npm`, `.pip`) only after confirming they are
       rebuildable caches or getting explicit user approval to discard them,
       and record all exclusions in the maintenance log.
- **Sparse disk trim**: `Docker.raw` is sparse. After pruning, measure `df -k`
  and `du -sh ~/Library/Containers/com.docker.docker` (or `stat`/512-byte
  blocks) again after 10–30 seconds to capture actual macOS space reclamation.
- **Idle RAM reminder**: Mention quitting Docker Desktop when unused and
  checking its VM memory limit if it sits idle.

## 3. Package & Developer Caches (`~/.cache`, `~/Library/Caches`, `~/.npm`, `pnpm`)

Never treat all of `~/.cache` or `~/Library/Caches` as blind delete targets:

| Path / Tool | Check Before Proposing | Safe Cleanup Command |
|---|---|---|
| `pip` / `uv` | Pure download caches; verify no active install | `pip cache purge`, `uv cache clean` |
| `Homebrew` | Download cache **plus** old installed formula/cask versions (not purely download cache; preview first with `brew cleanup -n`) | `brew cleanup -n` then `brew cleanup`, or clear `~/Library/Caches/Homebrew` for downloads only |
| `~/.npm` | Check `_cacache` and `_npx` (confirm no `npx` process running) | `npm cache clean --force` (+ `_npx` if approved) |
| `pnpm` (`~/Library/pnpm/store`, `~/Library/Caches/pnpm`) | Verify project `node_modules/.modules.yaml` and symlinks; confirm compatible `pnpm` binary is on PATH (SSH shells may miss nvm/homebrew paths) | `pnpm store prune` |
| `~/.cache/codex-runtimes` | **Trap**: `codex-primary-runtime` is live; only leftover `codex-runtime-install-*` temp dirs are safe to delete | Delete only verified `codex-runtime-install-*` dirs |
| `~/.cache/qmd` | **Trap**: Holds active embedding/search models & indexes — **keep** unless decommissioning QMD | Leave alone; retire dead collections via QMD |
| `~/Library/Caches/*-updater` | Old downloaded update zips (e.g. deepseek, zcode, kimi, draw.io, baidunetdisk) | Delete approved updater caches; check app isn't mid-update |
| App-managed storage (WeChat, Lark, Edge/Chrome site data) | High risk of signing out or losing chat media if deleted from filesystem | Recommend clearing inside the app's own Settings → Storage / Privacy UI |

## 4. Git Repositories & Hidden Codex Snapshot Refs

When a `.git` folder is unexpectedly huge (multi-GB):

1. Run `git count-objects -vH` and `git show-ref`.
2. Check for hidden ChatGPT/Codex Desktop undo refs:
   - `refs/codex/turn-diffs/captures/*` (1-day TTL)
   - `refs/codex/turn-diffs/checkpoints/*` (7-day TTL)
   - These pin untracked non-ignored files and are only pruned when a new Codex
     turn starts *in that same repo*.
3. Check for committed large artifacts (`runs/`, checkpoints, tarballs) and
   check reflog / unpushed commits before compacting.
4. **Safe compaction (no history rewrite)**:
   - Save every ref name and SHA being removed to a text receipt in
     `~/Maintenance/`.
   - Delete only approved `refs/codex/turn-diffs/*` refs.
   - Run `git repack -a -d && git prune --expire=now` (keeping reflog intact
     unless approved) and verify with `git fsck --connectivity-only`.
5. **History rewrite (`git filter-repo`)**: Warn that it rewrites commit SHAs
   and breaks other clones; never recommend while a paper/repo is active.

## 5. Dual Toolchains (e.g., TeX Live, Python, Rust `target/`)

- **TeX Live / compilers**: Do not rely only on `which pdflatex` / `$PATH`.
  Check `/Library/TeX/texbin`, `/etc/paths.d/`, and editor configs (VS Code /
  Cursor `settings.json` LaTeX Workshop hard-coded paths). Test-compile copies
  of real active `.tex` projects in a scratch folder with the target version
  before removing the old distribution. Flag `sudo` steps for the user to run.
- **Unexpected build outputs** (e.g. Rust `src-tauri/target`, `node_modules`,
  `build/`): Explain *why* the folder exists (e.g., an earlier agent `cargo
  test` run) and verify git status / `.gitignore` before proposing deletion.

## 6. Virtual Machines (UTM / Lume) & Companion Services

- Check VM manager status (`lume ls`, UTM app) and verify no process holds the
  disk image open (`lsof`).
- Check companion host services that point at the VM (e.g., `launchctl list`,
  `~/Library/LaunchAgents/*`, SSH forwarding tunnels targeting the VM's DHCP
  lease IP).
- Always archive + verify before removing the VM (see
  [archive-and-log-templates.md](archive-and-log-templates.md)).
- After deleting the VM, inspect whether companion tunnels/launchd agents are
  still retrying in logs and ask before unloading/removing them.

## 7. Research & Multi-Machine Project Directories

Before deleting or shrinking a research repo (especially on a secondary machine
like `mac-mini`):

1. Read `README.md` and `AGENTS.md` for storage/retention rules (e.g., never
   delete `.state/`, follow worktree-retirement checklists).
2. Check git branches, unpushed commits (`git rev-list --left-right --count`),
   dirty working trees, and `.worktrees/`.
   - For merged worktrees: archive unique run artifacts + SHA-256 receipt, create
     local archive tags (`archive/YYYYMMDD/<branch>`), then remove worktree and
     branch.
   - For unmerged worktrees or ambiguous commits: do **not** guess — recommend
     a dedicated review session inside that project workspace.
3. Check external references: stopped Docker containers mounting the repo, `qmd`
   search collections indexing its docs, cron/launchd jobs.
4. Check for duplicate runs between legacy folders (e.g. `.runtime/`) and formal
   state (`.state/`) using byte-level `diff -rq` before moving duplicates to
   Trash.

## 8. `~/Downloads`, `~/Documents`, and macOS "文稿" Classification

- **macOS Storage → Documents mismatch**: If `~/Documents` is small compared to
  the user's screenshot, scan `$HOME` top-level dirs and large files (`find` /
  `du`) to locate the exact filenames shown in the screenshot.
- **Deduplication rule**: Never treat `(1)` copies or matching filenames as
  duplicates without **SHA-256 / byte-identical** verification against the
  original or filed copy.
- **Filing**: Inspect download metadata (macOS `com.apple.metadata:kMDItemWhereFroms`
  for Blackboard/browser URLs) or file contents to map course/project files.
  Always move with `mv -n` (no overwrite) and leave ambiguous or differing-byte
  files untouched for user decision.
- **Compressed archive + extracted folder pairs**: Check whether the archive is
  fully extracted and identical, and ask whether the archive is still needed for
  offline distribution before proposing deletion.

## 9. APFS Accounting, Snapshots & Read-Only Files

When `df -k /System/Volumes/Data` frees noticeably less space than `du` predicted:

1. **APFS shared blocks (Copy-on-Write clones / hard links)**: `du` counts
   cloned files multiple times even though they share physical blocks. Deleting
   one copy frees 0 bytes; deleting both frees the block only once.
2. **APFS local snapshots**: Check `diskutil apfs listSnapshots /System/Volumes/Data`
   and `tmutil listlocalsnapshots /` (including macOS update prep snapshots like
   `com.apple.os.update-MSUPrepareUpdate`). Snapshots pin deleted blocks until
   expired or thinned.
3. **Unemptied Trash & read-only dirs**: Moving to `~/.Trash` frees 0 bytes
   until emptied. If frozen/read-only snapshot dirs prevent `rm` or Finder Trash
   emptying, run `chmod -R u+w` scoped **strictly** to the approved directory or
   specific Trash subfolder.
4. **Never fabricate attribution**: If shared-block extents weren't measured
   before deletion, state clearly that APFS shared blocks are the leading
   explanation rather than claiming exact byte attribution.
