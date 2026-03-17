#!/bin/bash
# /opt/ziaoba-monitor/playbooks/restart_redis_listener.sh
# Scenario: restart_redis_listener
# Trigger: 0 subscribers on transcoder:events channel
# Version: 1.0.0

set -euo pipefail

LOG_FILE="/opt/ziaoba-monitor/playbooks/logs/restart_redis_listener.log"
mkdir -p "$(dirname "$LOG_FILE")"

exec > >(tee -a "$LOG_FILE") 2>&1

echo "--- Starting restart_redis_listener.sh at $(date) ---"

# Load Redis credentials
if [ -f /etc/ziaoba/redis.env ]; then
    source /etc/ziaoba/redis.env
else
    echo "ERROR: /etc/ziaoba/redis.env not found"
    exit 1
fi

# 1. Check status
echo "Current service status:"
systemctl status ad-redis-listener.service || true

# 2. Verify Redis
echo "Verifying Redis reachability..."
redis-cli -a "$REDIS_PASSWORD" PING

# 3. Restart listener
echo "Restarting ad-redis-listener.service..."
systemctl restart ad-redis-listener.service
sleep 5

# 4. Check subscriber count
echo "Checking subscriber count..."
# PUBSUB NUMSUB returns:
# transcoder:events
# 1
SUB_COUNT=$(redis-cli -a "$REDIS_PASSWORD" PUBSUB NUMSUB transcoder:events | awk 'NR==2')
echo "Subscriber count: $SUB_COUNT"

# 5. If still 0: trigger adserver restart
if [ "$SUB_COUNT" -eq 0 ]; then
    echo "CRITICAL: Subscriber count still 0. Triggering full adserver restart..."
    /opt/ziaoba-monitor/playbooks/restart_adserver.sh
fi

echo "--- Finished restart_redis_listener.sh at $(date) ---"
