#!/bin/bash
# /opt/ziaoba-monitor/playbooks/handle_windows_worker_lost.sh
# Scenario: handle_windows_worker_lost
# Trigger: worker:windows:heartbeat absent > 90s
# Version: 1.0.0

set -euo pipefail

LOG_FILE="/opt/ziaoba-monitor/playbooks/logs/handle_windows_worker_lost.log"
mkdir -p "$(dirname "$LOG_FILE")"

exec > >(tee -a "$LOG_FILE") 2>&1

echo "--- Starting handle_windows_worker_lost.sh at $(date) ---"

# Load Redis credentials
if [ -f /etc/ziaoba/redis.env ]; then
    source /etc/ziaoba/redis.env
else
    echo "ERROR: /etc/ziaoba/redis.env not found"
    exit 1
fi

# 1. Ping test
echo "Pinging Windows worker (192.168.0.105)..."
if ping -c 3 192.168.0.105; then
    REACHABLE="yes"
else
    REACHABLE="no"
fi
echo "Reachable: $REACHABLE"

# 2. Metrics check
echo "Checking windows_exporter metrics..."
METRICS_STATUS=$(curl -s --connect-timeout 5 http://192.168.0.105:9182/metrics -o /dev/null -w '%{http_code}' || echo "000")
echo "Exporter HTTP code: $METRICS_STATUS"

# 3. Check queue
WIN_QUEUE=$(redis-cli -a "$REDIS_PASSWORD" LLEN windows_transcode_queue)
echo "Windows queue depth: $WIN_QUEUE"

# 4. If queue > 0 and worker unreachable: move jobs
MOVED_COUNT=0
if [ "$WIN_QUEUE" -gt 0 ] && [ "$REACHABLE" == "no" ]; then
    echo "Worker unreachable with pending jobs. Moving jobs to local queue..."
    while [ "$(redis-cli -a "$REDIS_PASSWORD" LLEN windows_transcode_queue)" -gt 0 ]; do
        redis-cli -a "$REDIS_PASSWORD" RPOPLPUSH windows_transcode_queue local_transcode_queue > /dev/null
        MOVED_COUNT=$((MOVED_COUNT + 1))
    done
    echo "Successfully moved $MOVED_COUNT jobs."
fi

# 5. Log summary
HEARTBEAT=$(redis-cli -a "$REDIS_PASSWORD" GET worker:windows:heartbeat || echo "ABSENT")
echo "Summary: jobs_moved=$MOVED_COUNT, worker_reachable=$REACHABLE, heartbeat=$HEARTBEAT"

echo "--- Finished handle_windows_worker_lost.sh at $(date) ---"
