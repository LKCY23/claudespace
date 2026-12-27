#!/usr/bin/env bash
# Read-only macOS storage baseline snapshot.
# Safe to run locally or over SSH: ssh <host> 'bash -s' < storage_baseline.sh
set -u

# Non-interactive SSH shells on macOS often omit Homebrew and Docker CLI paths.
for extra_bin in /opt/homebrew/bin /usr/local/bin /Applications/Docker.app/Contents/Resources/bin; do
  if [ -d "$extra_bin" ]; then
    case ":$PATH:" in
      *":$extra_bin:"*) ;;
      *) PATH="$PATH:$extra_bin" ;;
    esac
  fi
done
export PATH

ERR_LOG=$(mktemp "${TMPDIR:-/tmp}/storage-baseline-err.XXXXXX")
cleanup() { rm -f "$ERR_LOG"; }
trap cleanup EXIT

# Run du -x -k -d 1 on a directory, preserving spaces in paths and reporting
# permission-restricted entries instead of silently discarding stderr.
report_du_top() {
  local target="$1"
  local limit="$2"
  local err_tmp
  err_tmp=$(mktemp "${TMPDIR:-/tmp}/storage-baseline-du.XXXXXX")

  du -x -k -d 1 "$target" 2>"$err_tmp" \
    | sort -nr \
    | head -n "$limit" \
    | awk -F'\t' '{printf "%10.2f GiB  %s\n", $1/1048576, $2}'

  if [ -s "$err_tmp" ]; then
    local err_count
    err_count=$(wc -l < "$err_tmp" | tr -d ' ')
    echo "  [!] $err_count unreadable/restricted path(s) under $target (totals may be understated):"
    head -n 5 "$err_tmp" | sed 's/^/      /'
    if [ "$err_count" -gt 5 ]; then
      echo "      ... ($((err_count - 5)) more omitted)"
    fi
    cat "$err_tmp" >> "$ERR_LOG"
  fi
  rm -f "$err_tmp"
}

report_du_single() {
  local target="$1"
  local err_tmp out
  err_tmp=$(mktemp "${TMPDIR:-/tmp}/storage-baseline-one.XXXXXX")
  out=$(du -x -sk "$target" 2>"$err_tmp" || true)

  if [ -n "$out" ]; then
    local suffix=""
    if [ -s "$err_tmp" ]; then
      local err_count
      err_count=$(wc -l < "$err_tmp" | tr -d ' ')
      suffix="  [partial: $err_count unreadable]"
      cat "$err_tmp" >> "$ERR_LOG"
    fi
    printf '%s\n' "$out" | awk -F'\t' -v sfx="$suffix" '{printf "%10.2f GiB  %s%s\n", $1/1048576, $2, sfx}'
  elif [ -s "$err_tmp" ]; then
    echo "    UNREADABLE  $target  ($(head -n 1 "$err_tmp"))"
    cat "$err_tmp" >> "$ERR_LOG"
  fi
  rm -f "$err_tmp"
}

echo "=== Host & Timestamp ==="
echo "Hostname : $(hostname)"
echo "User     : $(whoami)"
echo "Home     : $HOME"
echo "Time     : $(date '+%Y-%m-%d %H:%M:%S %Z')"

echo ""
echo "=== Data Volume (df -k & df -h) ==="
df -k /System/Volumes/Data 2>/dev/null || df -k /
df -h /System/Volumes/Data 2>/dev/null || df -h /

echo ""
echo "=== APFS Local Snapshots ==="
if command -v tmutil >/dev/null 2>&1; then
  tmutil listlocalsnapshots / 2>&1 || true
fi
if command -v diskutil >/dev/null 2>&1; then
  diskutil apfs listSnapshots /System/Volumes/Data 2>&1 | head -n 40 || true
fi

echo ""
echo "=== Top-Level \$HOME Usage (du -x -d 1, top 20) ==="
report_du_top "$HOME" 20

echo ""
echo "=== Top ~/Library Subdirs (top 12) ==="
if [ -d "$HOME/Library" ]; then
  report_du_top "$HOME/Library" 12
fi

echo ""
echo "=== System Data Breakdown: Containers, Group Containers & App Support (top 8 each) ==="
for parent in \
  "$HOME/Library/Containers" \
  "$HOME/Library/Group Containers" \
  "$HOME/Library/Application Support"
do
  if [ -d "$parent" ]; then
    echo "-- $parent --"
    report_du_top "$parent" 9
  fi
done

echo ""
echo "=== Common Caches, VMs, Backups, Logs & System-Level Hotspots (read-only) ==="
for p in \
  "$HOME/Library/Containers/com.docker.docker" \
  "$HOME/Library/Containers/com.tencent.xinWeChat" \
  "$HOME/Library/Containers/com.utmapp.UTM" \
  "$HOME/Library/Application Support/MobileSync/Backup" \
  "$HOME/Library/Logs" \
  "$HOME/.lume" \
  "$HOME/.codex" \
  "$HOME/.agentsview" \
  "$HOME/.ollama" \
  "$HOME/.cache" \
  "$HOME/.npm" \
  "$HOME/Library/pnpm/store" \
  "$HOME/Library/Caches/pnpm" \
  "$HOME/Library/Caches/pip" \
  "$HOME/Library/Caches/Homebrew" \
  "$HOME/Downloads" \
  "$HOME/Documents" \
  "$HOME/.Trash" \
  "/Library/Updates" \
  "/Library/Caches" \
  "/private/var/vm" \
  "/usr/local" \
  "/opt/homebrew"
do
  if [ -e "$p" ]; then
    report_du_single "$p"
  fi
done

echo ""
echo "=== Docker Status (only if daemon already running) ==="
if command -v docker >/dev/null 2>&1; then
  if docker info >/dev/null 2>&1; then
    docker system df
  else
    echo "Docker CLI present ($(command -v docker)), daemon not running (not started)."
  fi
else
  echo "Docker CLI not found on PATH ($PATH)."
fi

if [ -s "$ERR_LOG" ]; then
  echo ""
  echo "=== Unreadable Paths Summary ==="
  echo "Total permission/read errors encountered: $(wc -l < "$ERR_LOG" | tr -d ' ')"
fi
