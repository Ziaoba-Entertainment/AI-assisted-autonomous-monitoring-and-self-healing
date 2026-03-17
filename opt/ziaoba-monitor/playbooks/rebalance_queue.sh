#!/bin/bash
# /opt/ziaoba-monitor/playbooks/rebalance_queue.sh
# Scenario: rebalance_queue
# Trigger: transcode_queue depth > 20
# Version: 1.0.0

set -euo pipefail

LOG_FILE="/opt/ziaoba-monitor/playbooks/logs/rebalance_queue.log"
mkdir -p "$(dirname "$LOG_FILE")"

exec > >(tee -a "$LOG_FILE") 2>&1

echo "--- Starting rebalance_queue.sh at $(date) ---"

# Load Redis credentials
if [ -f /etc/ziaoba/redis.env ]; then
    source /etc/ziaoba/redis.env
else
    echo "ERROR: /etc/ziaoba/redis.env not found"
    exit 1
fi

# 1. Check heartbeat
HEARTBEAT=$(redis-cli -a "$REDIS_PASSWORD" GET worker:windows:heartbeat || true)

BEFORE_DEPTH=$(redis-cli -a "$REDIS_PASSWORD" LLEN transcode_queue)
echo "Queue depth before: $BEFORE_DEPTH"

# 2. If alive: trigger rebalance
if [ -n "$HEARTBEAT" ]; then
    echo "Windows worker is alive. Triggering rebalance API..."
    curl -s -X POST http://localhost:8081/transcoder/api/queue/rebalance
    
    # 3. Sleep 30s; check queue depth again
    echo "Waiting 30s for rebalance to take effect..."
    sleep 30
    
    AFTER_DEPTH=$(redis-cli -a "$REDIS_PASSWORD" LLEN transcode_queue)
    echo "Queue depth after: $AFTER_DEPTH"
else
    echo "Windows worker is OFFLINE. Cannot rebalance."
fi

echo "--- Finished rebalance_queue.sh at $(date) ---"
