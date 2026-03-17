#!/bin/bash
# /opt/ziaoba-monitor/playbooks/kill_stuck_ffmpeg.sh
# Scenario: kill_stuck_ffmpeg
# Trigger: FFmpeg stuck > 240min (job timeout)
# Version: 1.0.0

set -euo pipefail

LOG_FILE="/opt/ziaoba-monitor/playbooks/logs/kill_stuck_ffmpeg.log"
mkdir -p "$(dirname "$LOG_FILE")"

exec > >(tee -a "$LOG_FILE") 2>&1

echo "--- Starting kill_stuck_ffmpeg.sh at $(date) ---"

# Load Redis credentials
if [ -f /etc/ziaoba/redis.env ]; then
    source /etc/ziaoba/redis.env
else
    echo "ERROR: /etc/ziaoba/redis.env not found"
    exit 1
fi

# 1. List all ffmpeg PIDs
PIDS=$(pgrep ffmpeg || true)

if [ -z "$PIDS" ]; then
    echo "No ffmpeg processes found."
    exit 0
fi

for PID in $PIDS; do
    echo "Analysing PID: $PID"
    
    # 2. Check /proc/{PID}/cmdline for input_path
    # FFmpeg usually has the input path after -i
    CMDLINE=$(cat /proc/"$PID"/cmdline | tr '\0' ' ')
    echo "Cmdline: $CMDLINE"
    
    # Try to extract something that looks like a path in /srv/media_raw
    INPUT_PATH=$(echo "$CMDLINE" | grep -o '/srv/media_raw/[^ ]*' || true)
    
    if [ -n "$INPUT_PATH" ]; then
        echo "Found input path: $INPUT_PATH"
        
        # 3. Find matching job in Redis
        # We search for the job_id using the path_index
        JOB_ID=$(redis-cli -a "$REDIS_PASSWORD" GET "path_index:$INPUT_PATH" || true)
        
        if [ -n "$JOB_ID" ]; then
            echo "Matched Job ID: $JOB_ID"
            
            # 4. Kill
            echo "Terminating PID $PID..."
            kill -TERM "$PID"
            sleep 10
            if kill -0 "$PID" 2>/dev/null; then
                echo "PID $PID still running, sending SIGKILL..."
                kill -KILL "$PID"
            fi
            
            # 5. Update Redis job
            echo "Updating Redis job $JOB_ID status to failed..."
            redis-cli -a "$REDIS_PASSWORD" HSET "job_history:$JOB_ID" status "failed" error "Killed by AI monitor: 240min timeout" last_update "$(date +%s)"
        else
            echo "No matching job found in Redis for path $INPUT_PATH. Killing process anyway due to timeout."
            kill -9 "$PID"
        fi
    else
        echo "Could not determine input path for PID $PID. Killing process anyway."
        kill -9 "$PID"
    fi
done

# 6. Run auto_requeue
echo "Running auto_requeue.py..."
python3 /opt/transcoder/auto_requeue.py

# 7. Restart transcoder-worker
echo "Restarting transcoder-worker.service..."
systemctl restart transcoder-worker.service

echo "--- Finished kill_stuck_ffmpeg.sh at $(date) ---"
