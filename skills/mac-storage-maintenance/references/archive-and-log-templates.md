# Archive-Verify-Delete Runbook & Log Templates

Load this reference during **Phase 4 (Archive-Verify-Delete)** or **Phase 5
(Maintenance Logging)**.

## 1. Archive-Verify-Delete Protocol

Use this protocol for VMs (UTM, Lume), Docker volumes with user files, or unique
project data moved off a machine before deletion.

### Step A: Pre-Flight & Destination Lock
1. Confirm target asset is stopped/idle (no open file descriptors via `lsof`).
2. Confirm the **exact archive destination** with the user (local folder,
   explicitly approved external/cloud staging path, etc.). Never write to
   `/Volumes/*` or another Mac without explicit approval.
3. Verify free space on the staging/destination volume exceeds the expected
   archive size with comfortable margin.

### Step B: Source Checksums
Generate and save a manifest of every source file **before** packaging:

```bash
# Example for a directory of key files (e.g., Lume or UTM VM)
(cd /path/to/parent && shasum -a 256 asset/file1 asset/file2 ...) > source.contents.sha256
```

### Step C: Package & Transfer
Choose the format based on destination:

- **Cloud drive upload (encrypted, e.g., Quark / Baidu / Drive)**:
  - Create a compressed AES-256 `.dmg` (`hdiutil create -encryption AES-256 ...`)
    or encrypted archive.
  - Have the user generate/store the password in Apple Passwords — **never**
    upload the password next to the archive or write it to logs.
- **Local staging / `.tar.zst` archive (especially from a remote Mac)**:
  - Prefer **resumable** transfer (`sftp` / `rsync --partial`) over fragile
    single-stream SSH pipes for multi-GB files, then compress and verify on the
    receiving Mac.
  - Record tool versions (e.g., `lume --version`, `utm` version) in `README.txt`
    so the archive is self-describing when restored later.

### Step D: Read-Back Integrity Verification
Never trust exit code 0 alone. Read back from the **final** archive:

- For `.dmg`:
  ```bash
  hdiutil attach -readonly -nobrowse -mountpoint /tmp/verify-mount /path/to/archive.dmg
  # Compare SHA-256 of mounted files against source.contents.sha256
  hdiutil detach /tmp/verify-mount
  ```
- For `.tar.zst` (two separate checks: **content integrity** against source,
  then **archive integrity** for transport/storage):
  ```bash
  # 1. Content integrity: stream every member back out of the finished archive
  #    and verify its SHA-256 matches source.contents.sha256 BEFORE deleting source.
  #    (Paths in source.contents.sha256 must match tar member names, e.g. openclaw/disk.img.)
  sed -E 's/^[0-9a-f]{64}  //' source.contents.sha256 | while IFS= read -r member; do
    hash=$(zstd -dc /path/to/archive.tar.zst | tar -xOf - "$member" | shasum -a 256 | awk '{print $1}')
    printf "%s  %s\n" "$hash" "$member"
  done > /path/to/archive.tar.zst.readback.sha256
  diff -u source.contents.sha256 /path/to/archive.tar.zst.readback.sha256
  # Must exit 0 with empty diff before proceeding!

  # 2. Archive transport/storage integrity: record the archive's own SHA-256,
  #    then re-verify with `shasum -a 256 -c` after upload/transfer or before source deletion.
  (cd /path/to && shasum -a 256 archive.tar.zst > archive.tar.zst.sha256)
  (cd /path/to && shasum -a 256 -c archive.tar.zst.sha256)
  ```
- Keep three companion files alongside the archive:
  1. `<archive>.sha256` (checksum of the archive file itself)
  2. `<archive>.contents.sha256` (checksum of every source file inside)
  3. `README.txt` (date, source host/path, tool version, restore steps, note
     that password is stored separately if encrypted)

### Step E: Separate Delete Confirmation
1. Report archive path, size, and `OK` verification results to the user.
2. If the user needs to upload the archive manually to a cloud drive, **stop and
   wait** until they confirm upload completion.
3. Re-check the target host, path, and archive checksum right before deleting
   the source (and any local staging files, if explicitly approved).

---

## 2. Maintenance Log Entry Template

Store logs in `~/Maintenance/` (e.g., `cleanup-log.md` for the local Mac,
`<host>-storage-workflow.md` for a remote Mac).

```markdown
## YYYY-MM-DD — <Short Action Title> (<Host>)

**Mode:** Read-only audit | Approved cleanup | Archive + delete
**Target host:** `<hostname>` (`<user>`)
**Approved scope:** <Exact paths, IDs, or numbered options approved by user>

### Pre-checks & Actions
- Verified: <process/container/reference/checksum checks>
- Executed: `<exact command or summary>`
- Receipts / Archives: <path to sha256 manifest, exported files, or deleted-refs list>

### Space Measurement (`/System/Volumes/Data`)
| Timestamp | Stage | Avail (KiB, `df -k`) | Capacity | Target Metric (e.g. `Docker.raw` / `du`) |
|---|---|---:|---:|---:|
| HH:MM:SS | Before | ... | ...% | ... |
| HH:MM:SS | Immediately after | ... | ...% | ... |
| HH:MM:SS | Re-check (+15–30s) | ... | ...% | ... |

- **Tool estimate:** ... GB
- **Actual macOS Data volume delta:** +... GB (... KiB)
- **Notes on delta / untouched items:** <e.g., APFS shared blocks, snapshots, left-untouched items>
```
