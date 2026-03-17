#!/bin/bash
# /opt/ziaoba-monitor/playbooks/free_disk_space.sh
# Scenario: free_disk_space
# Trigger: /srv/vod disk > 95%
# Version: 1.0.0

set -euo pipefail

LOG_FILE="/opt/ziaoba-monitor/playbooks/logs/free_disk_space.log"
mkdir -p "$(dirname "$LOG_FILE")"

exec > >(tee -a "$LOG_FILE") 2>&1

echo "--- Starting free_disk_space.sh at $(date) ---"

CONFIRM=${CONFIRM:-no}
DRY_RUN=${DRY_RUN:-0}

# 1. Check usage
USAGE=$(df /srv/vod | awk 'NR==2 {print $5}' | tr -d '%')
echo "Current disk usage on /srv/vod: $USAGE%"

if [ "$USAGE" -lt 95 ]; then
    echo "Disk below threshold, no action needed."
    exit 0
fi

# 2. Find 10 oldest title dirs
echo "Searching for content older than 30 days in /srv/vod/hls..."
# find /srv/vod/hls -maxdepth 2 -mindepth 2 -type d
OLD_DIRS=$(find /srv/vod/hls -maxdepth 2 -mindepth 2 -type d -mtime +30 -printf '%T+ %p\n' | sort | head -n 10 | awk '{print $2}')

if [ -z "$OLD_DIRS" ]; then
    echo "No directories older than 30 days found to delete."
    exit 0
fi

DIRS_DELETED=0
SPACE_FREED=0

for dir in $OLD_DIRS; do
    # 5. NEVER touch /srv/vod/ads/
    if [[ "$dir" == *"/ads/"* ]]; then
        echo "Safety Guard: Skipping ad directory $dir"
        continue
    fi
    
    DIR_SIZE=$(du -s "$dir" | awk '{print $1}')
    
    # 4. Dry run / Confirm
    if [ "$DRY_RUN" -eq 1 ]; then
        echo "[DRY RUN] Would delete: $dir ($DIR_SIZE KB)"
    elif [ "$CONFIRM" == "yes" ]; then
        echo "Deleting: $dir ($DIR_SIZE KB)"
        rm -rf "$dir"
        DIRS_DELETED=$((DIRS_DELETED + 1))
        SPACE_FREED=$((SPACE_FREED + DIR_SIZE))
    else
        echo "[PROTECTED] Found old dir: $dir ($DIR_SIZE KB). Set CONFIRM=yes to delete."
    fi
done

# 7. Log summary
USAGE_AFTER=$(df /srv/vod | awk 'NR==2 {print $5}' | tr -d '%')
SPACE_FREED_GB=$(echo "scale=2; $SPACE_FREED / 1024 / 1024" | bc || echo "0")

echo "Summary: dirs_deleted=$DIRS_DELETED, space_freed_gb=$SPACE_FREED_GB, disk_usage_after=$USAGE_AFTER%"

echo "--- Finished free_disk_space.sh at $(date) ---"
