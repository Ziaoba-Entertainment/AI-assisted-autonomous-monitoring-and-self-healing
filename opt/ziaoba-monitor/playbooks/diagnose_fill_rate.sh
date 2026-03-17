#!/bin/bash
# /opt/ziaoba-monitor/playbooks/diagnose_fill_rate.sh
# Scenario: diagnose_fill_rate
# Trigger: fill rate < 80%
# Version: 1.0.0

set -euo pipefail

LOG_FILE="/opt/ziaoba-monitor/playbooks/logs/diagnose_fill_rate.log"
mkdir -p "$(dirname "$LOG_FILE")"

exec > >(tee -a "$LOG_FILE") 2>&1

echo "--- Starting diagnose_fill_rate.sh at $(date) ---"

# 1. Check active ads
ACTIVE=$(sqlite3 /opt/adserver/adserver.db 'SELECT count(*) FROM ads WHERE active=1' || echo "0")
echo "Active ads in DB: $ACTIVE"

# 2. Count ad folders
AD_FOLDERS=$(ls /srv/vod/ads/ 2>/dev/null | wc -l || echo "0")
echo "Ad folders on disk: $AD_FOLDERS"

# 3. Recent stitches
RECENT_STITCHES=$(grep -c 'Stitched' /opt/adserver/adserver.log 2>/dev/null | tail -n 1 || echo "0")
echo "Total stitches in log: $RECENT_STITCHES"

# 4. Impressions
IMPRESSIONS=$(sqlite3 /opt/adserver/adserver.db "SELECT count(*) FROM impressions WHERE played_at > datetime('now','-15 minutes')" || echo "0")
echo "Impressions in last 15m: $IMPRESSIONS"

# 5. Action
ACTION_TAKEN="none"
if [ "$ACTIVE" -gt 0 ] && [ "$IMPRESSIONS" -eq 0 ]; then
    echo "Active ads exist but no impressions recorded. Restarting adserver..."
    systemctl restart adserver.service
    ACTION_TAKEN="restarted_adserver"
fi

# 6. Output JSON
echo "{\"active_ads\": $ACTIVE, \"ad_folders\": $AD_FOLDERS, \"recent_impressions\": $IMPRESSIONS, \"action_taken\": \"$ACTION_TAKEN\"}"

echo "--- Finished diagnose_fill_rate.sh at $(date) ---"
