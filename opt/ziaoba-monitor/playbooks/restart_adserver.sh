#!/bin/bash
# /opt/ziaoba-monitor/playbooks/restart_adserver.sh
# Scenario: restart_adserver
# Trigger: adserver.service down OR 5xx > 2%
# Version: 1.0.0

set -euo pipefail

LOG_FILE="/opt/ziaoba-monitor/playbooks/logs/restart_adserver.log"
mkdir -p "$(dirname "$LOG_FILE")"

exec > >(tee -a "$LOG_FILE") 2>&1

echo "--- Starting restart_adserver.sh at $(date) ---"

# Load Redis credentials
if [ -f /etc/ziaoba/redis.env ]; then
    source /etc/ziaoba/redis.env
else
    echo "ERROR: /etc/ziaoba/redis.env not found"
    exit 1
fi

# 1. Take log snapshot
echo "Capturing log snapshot..."
tail -100 /opt/adserver/adserver.log > /tmp/adserver_snapshot.txt || echo "Log file not found"

# 2. Verify Redis DB 1
echo "Verifying Redis DB 1 reachability..."
redis-cli -a "$REDIS_PASSWORD" -n 1 PING

# 3. Verify SQLite DB
echo "Verifying SQLite DB readability..."
AD_COUNT=$(sqlite3 /opt/adserver/adserver.db 'SELECT count(*) FROM ads' || echo "ERROR")
echo "Active ads count in DB: $AD_COUNT"

# 4. Restart adserver
echo "Restarting adserver.service..."
systemctl restart adserver.service
sleep 10

# 5. Check health
echo "Checking health..."
HEALTH_JSON=$(curl -s http://localhost:8083/health || echo '{"status":"error"}')
STATUS=$(echo "$HEALTH_JSON" | python3 -c 'import sys,json; d=json.load(sys.stdin); print(d.get("status", "error"))')
echo "Adserver status: $STATUS"

# 6. If not ok: restart listener too
if [ "$STATUS" != "ok" ]; then
    echo "Health check failed. Restarting ad-redis-listener.service..."
    systemctl restart ad-redis-listener.service
fi

# 7. Final check
HTTP_CODE=$(curl -s -o /dev/null -w '%{http_code}' http://localhost:8083/health)
echo "Final health check HTTP code: $HTTP_CODE"

echo "--- Finished restart_adserver.sh at $(date) ---"
