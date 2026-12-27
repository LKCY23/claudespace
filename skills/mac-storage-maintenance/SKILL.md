---
name: mac-storage-maintenance
description: >-
  Audit, archive, and safely clean disk space on local or remote (SSH) macOS
  machines using a read-only-first, checksum-verified workflow. Use when the
  user asks to check disk usage, free storage space, diagnose huge macOS System
  Data (系统数据), inspect large folders or Docker/VM/cache bloat, deduplicate
  Downloads/Documents, or maintain storage on this Mac or a remote Mac such as
  mac-mini (清理存储、磁盘空间排查、系统数据过大、清理缓存、归档虚拟机、清理本机或 Mac mini 空间).
  Do not use for routine repo-only git cleanup or non-storage system
  administration.
---

# macOS Storage Maintenance

Safely audit and reclaim storage on a local Mac or a remote Mac over SSH without
losing real data, breaking active tools, or making unapproved changes.

## Hard Guardrails

1. **Lock the target host first.** Before scanning anything, print `hostname`,
   `whoami`, and `df -k /System/Volumes/Data` on the exact machine the user
   named. If the user asks about a remote machine (for example `mac-mini`) and a
   remote-desktop/MCP tool fails, switch to SSH (`ssh <alias>`) or stop and ask
   — **never** silently scan the local machine instead.
2. **Read-only by default.** Every new category starts with a read-only audit.
   Do not delete, move, prune, uninstall, or transfer/archive files until the
   user explicitly approves the exact scope (numbered items, paths, or exact
   IDs).
3. **Never choose an archive destination on your own.** Do not copy backups to
   another Mac, a mounted SMB share (`/Volumes/*`), NAS, or cloud drive unless
   the user explicitly names and approves that destination. Verify target free
   space before writing.
4. **Work from a dedicated maintenance log.** Keep logs and staging notes in a
   neutral folder (default `~/Maintenance/`, e.g., `cleanup-log.md` or
   `<host>-storage-workflow.md`) rather than active code or paper workspaces.
5. **Measure honestly with `df -k`.** Record both the tool estimate (`du`,
   `docker`, `pnpm`) and the actual macOS `/System/Volumes/Data` delta before
   and after each round. When numbers diverge, explain APFS shared blocks,
   sparse-image trim delay, snapshots, or unemptied Trash honestly instead of
   guessing.
6. **Explain plainly.** When listing options, briefly explain non-obvious terms
   (e.g., dangling image vs. volume, QMD collection, reflog, APFS clone) and
   present concrete numbered choices.

## 5-Phase Workflow

### Phase 1: Host Verification & Baseline

Run the read-only baseline helper locally or over SSH (never auto-start Docker
or mount volumes):

- Local: `bash scripts/storage_baseline.sh`
- Remote: `ssh <host> 'bash -s' < scripts/storage_baseline.sh`

Record host, timestamp, `df -k /System/Volumes/Data`, APFS snapshots, and
top-level consumers in the maintenance log. If a reading jumps unexpectedly
between checks, re-measure and note the variance.

### Phase 2: Tiered Read-Only Audit

Inspect the largest consumers using [references/macos-audit-checklist.md](references/macos-audit-checklist.md),
then present findings grouped into three tiers:

| Tier | Meaning | Action Rule |
|---|---|---|
| **Tier 1: Zero data loss** | Pure download/build caches, dangling Docker images, old app updaters | Safe candidates; still list exact sizes and wait for approval |
| **Tier 2: Real data / active tools** | VMs, Docker volumes & container writable layers, research repos/worktrees, `.git` bloat, dual toolchains, WeChat/Lark, Downloads/Documents | Investigate ownership, dependencies, and project rules first; archive or ask user to decide |
| **Tier 3: Leave** | Active projects, running services, in-use runtimes/indexes (e.g., `qmd` models, active `codex-primary-runtime`), system folders | Report size for completeness; do not propose deleting |

**macOS UI Storage category traps:**
- **"Documents / 文稿"**: Aggregates large files across the entire `$HOME`
  directory, not just `~/Documents`. Search `$HOME` for the screenshot's
  filenames/sizes if `~/Documents` looks small.
- **"System Data / 系统数据"**: Catch-all bucket for everything not categorized
  as Apps/Documents/Photos/Trash — primarily `~/Library/Containers`,
  `~/Library/Group Containers`, `~/Library/Application Support`, caches/logs,
  hidden `$HOME/.*` dirs, APFS local snapshots, `/Library/Updates`, and
  `/private/var/vm`. Always trust `df -k /System/Volumes/Data` over a lagging
  GUI Storage bar, and follow Section 1 of
  [references/macos-audit-checklist.md](references/macos-audit-checklist.md).

### Phase 3: Execute Approved Rebuildable Cleanup

Execute **one approved category or numbered list at a time**:

- Re-verify host, exact paths/IDs, and running processes before running a
  destructive command.
- Use scoped commands (`docker image rm --no-prune <ids>`, `docker image prune`
  without `-a` unless explicitly approved, `mv -n` for filing).
- Wait 10–30 seconds after Docker prunes so sparse `Docker.raw` trimming shows
  up in `df -k`.
- Re-measure `df -k /System/Volumes/Data` and append a before/after entry to the
  maintenance log.

### Phase 4: Archive-Verify-Delete for Large or Irreplaceable Data

For VMs (UTM, Lume), Docker volumes or container writable layers holding user
outputs, or decommissioned cross-machine project folders, follow
[references/archive-and-log-templates.md](references/archive-and-log-templates.md):

1. **Check project & service dependencies first:** Read the target repo's
   `README.md`/`AGENTS.md`, check unpushed commits (`git status`, ahead/behind),
   unmerged worktrees, Docker container/volume mounts, search indexes (`qmd`),
   and companion `launchd`/SSH tunnels.
2. **Place synced files according to repo conventions:** When pulling unique
   research outputs back from a remote machine, inspect the destination repo
   first and put files in its documented archive/validation directories (not an
   ad-hoc folder) unless the user asks otherwise.
3. **Hash → Pack/Transfer → Read-back Verify:** Record source SHA-256, create
   the archive at the **user-approved** destination (use resumable `sftp`/
   `rsync` for large cross-host transfers; encrypt if uploading to cloud drive),
   verify every member's SHA-256 by reading back from the finished archive, and
   save `.sha256` + `README.txt`.
4. **Separate delete confirmation:** Keep source files intact until the user
   confirms the archive (and any manual cloud upload) is complete and explicitly
   approves deleting the source.

### Phase 5: Post-Cleanup Verification, Orphan Services & Log

After any deletion round:

1. Confirm target paths/IDs are gone and untouched neighbors remain intact.
2. If read-only subdirectories block deletion or Trash emptying, apply
   `chmod -R u+w` **only** to the explicitly approved target or Trash subfolder.
3. Check whether removed assets left behind orphaned services (stopped Docker
   containers, `launchd` SSH tunnels, `qmd` collections, stale editor paths) and
   propose cleaning them in a separate confirmed step.
4. Update the maintenance log using the template in
   [references/archive-and-log-templates.md](references/archive-and-log-templates.md)
   with before/after `df -k`, actual bytes freed, and remaining candidates.

## References & Helpers

- [scripts/storage_baseline.sh](scripts/storage_baseline.sh) — Read-only baseline
  snapshot script (local or piped over SSH).
- [references/macos-audit-checklist.md](references/macos-audit-checklist.md) —
  Deep-dive checks and known macOS pitfalls (System Data breakdown, Docker,
  caches, Git/Codex refs, TeX, VMs, research repos, Downloads deduplication,
  APFS accounting).
- [references/archive-and-log-templates.md](references/archive-and-log-templates.md)
  — Archive-Verify-Delete runbook and maintenance log entry templates.
