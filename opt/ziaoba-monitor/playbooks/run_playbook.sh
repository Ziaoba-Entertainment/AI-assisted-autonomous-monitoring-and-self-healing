#!/bin/bash
# /opt/ziaoba-monitor/playbooks/run_playbook.sh
# Master Dispatcher for Ziaoba Self-Healing Playbooks
# Version: 1.0.0

set -euo pipefail

LOG_FILE="/opt/ziaoba-monitor/playbooks/logs/dispatcher.log"
mkdir -p "$(dirname "$LOG_FILE")"

exec > >(tee -a "$LOG_FILE") 2>&1

SCENARIO=${1:-""}
DRY_RUN_FLAG=${2:-""}

if [ -z "$SCENARIO" ]; then
    echo "Usage: $0 <scenario> [--dry-run]"
    exit 1
fi

# Source Redis credentials
if [ -f /etc/ziaoba/redis.env ]; then
    source /etc/ziaoba/redis.env
else
    echo "WARNING: /etc/ziaoba/redis.env not found"
fi

# Handle Dry Run
export DRY_RUN=0
if [ "$DRY_RUN_FLAG" == "--dry-run" ]; then
    echo "[MODE] DRY RUN ENABLED"
    export DRY_RUN=1
fi

echo "[$(date)] Dispatching scenario: $SCENARIO"

case "$SCENARIO" in
    kill_stuck_ffmpeg)
        /opt/ziaoba-monitor/playbooks/kill_stuck_ffmpeg.sh
        ;;
    rebalance_queue)
        /opt/ziaoba-monitor/playbooks/rebalance_queue.sh
        ;;
    restart_adserver)
        /opt/ziaoba-monitor/playbooks/restart_adserver.sh
        ;;
    restart_redis_listener)
        /opt/ziaoba-monitor/playbooks/restart_redis_listener.sh
        ;;
    handle_windows_worker_lost)
        /opt/ziaoba-monitor/playbooks/handle_windows_worker_lost.sh
        ;;
    diagnose_fill_rate)
        /opt/ziaoba-monitor/playbooks/diagnose_fill_rate.sh
        ;;
    free_disk_space)
        /opt/ziaoba-monitor/playbooks/free_disk_space.sh
        ;;
    restart_nginx)
        /opt/ziaoba-monitor/playbooks/restart_nginx.sh
        ;;
    *)
        echo "ERROR: Unknown scenario '$SCENARIO'"
        exit 1
        ;;
esac

echo "[$(date)] Scenario $SCENARIO completed."
