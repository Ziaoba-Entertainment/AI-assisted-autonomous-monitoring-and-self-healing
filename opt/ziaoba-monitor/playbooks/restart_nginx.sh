#!/bin/bash
# /opt/ziaoba-monitor/playbooks/restart_nginx.sh
# Scenario: restart_nginx
# Trigger: nginx.service health check fails
# Version: 1.0.0

set -euo pipefail

LOG_FILE="/opt/ziaoba-monitor/playbooks/logs/restart_nginx.log"
mkdir -p "$(dirname "$LOG_FILE")"

exec > >(tee -a "$LOG_FILE") 2>&1

echo "--- Starting restart_nginx.sh at $(date) ---"

# 1. Config test
echo "Testing Nginx configuration..."
if ! nginx -t 2>&1 | tee /tmp/nginx_config_test.txt; then
    echo "Config invalid — NOT restarting"
    cat /tmp/nginx_config_test.txt
    exit 1
fi

# 3. Restart
echo "Restarting nginx.service..."
systemctl restart nginx.service
sleep 5

# 4. Check listeners
echo "Checking listeners..."
CODE_H=$(curl -s -o /dev/null -w '%{http_code}' http://localhost/health || echo "000")
echo "Port 80 Health: $CODE_H"

CODE_T=$(curl -s -o /dev/null -w '%{http_code}' http://localhost:8081/transcoder/ || echo "000")
echo "Port 8081 Transcoder: $CODE_T"

CODE_A=$(curl -s -o /dev/null -w '%{http_code}' http://localhost:8082/ || echo "000")
echo "Port 8082 Adserver: $CODE_A"

echo "--- Finished restart_nginx.sh at $(date) ---"
