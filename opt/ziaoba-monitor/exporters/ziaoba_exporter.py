#!/usr/bin/env python3
# /opt/ziaoba-monitor/exporters/ziaoba_exporter.py
# Custom Prometheus Exporter for Ziaoba VOD Platform
# Version: 1.0.0

import os
import re
import time
import sqlite3
import redis
import subprocess
from pathlib import Path
from dotenv import load_dotenv
from prometheus_client import start_http_server, Gauge, REGISTRY

# Metrics definitions
TRANSCODE_QUEUE_DEPTH = Gauge(
    'ziaoba_transcode_queue_depth',
    'Current depth of transcoding queues',
    ['queue']
)
JOB_STUCK_COUNT = Gauge(
    'ziaoba_job_stuck_count',
    'Number of jobs stuck in processing for > 120 minutes'
)
JOB_FAILED_COUNT = Gauge(
    'ziaoba_job_failed_count',
    'Number of jobs in failed status'
)
WINDOWS_WORKER_ALIVE = Gauge(
    'ziaoba_windows_worker_alive',
    'Status of Windows worker heartbeat (1=alive, 0=dead)'
)
AD_FILL_RATE = Gauge(
    'ziaoba_ad_fill_rate',
    'Ad fill rate percentage'
)
IMPRESSION_COUNT_1H = Gauge(
    'ziaoba_impression_count_1h',
    'Number of ad impressions in the last hour'
)
ACTIVE_AD_COUNT = Gauge(
    'ziaoba_active_ad_count',
    'Number of active ads in the registry'
)
INTEGRATION_SUBSCRIBER_COUNT = Gauge(
    'ziaoba_integration_subscriber_count',
    'Number of subscribers on transcoder:events channel'
)
FFMPEG_PROCESS_COUNT = Gauge(
    'ziaoba_ffmpeg_process_count',
    'Number of running ffmpeg processes'
)

# Paths
REDIS_ENV = Path('/etc/ziaoba/redis.env')
ADSERVER_DB = Path('/opt/adserver/adserver.db')
FILL_RATE_FILE = Path('/tmp/ziaoba_fill_rate.txt')

def get_redis_client():
    if not REDIS_ENV.exists():
        return None
    load_dotenv(REDIS_ENV)
    try:
        return redis.Redis(
            host=os.getenv('REDIS_HOST', 'localhost'),
            port=int(os.getenv('REDIS_PORT', 6379)),
            password=os.getenv('REDIS_PASSWORD'),
            db=0,
            decode_responses=True
        )
    except Exception as e:
        print(f"Error connecting to Redis: {e}")
        return None

def collect_redis_metrics(r):
    if not r:
        for q in ['transcode_queue', 'local_transcode_queue', 'windows_transcode_queue']:
            TRANSCODE_QUEUE_DEPTH.labels(queue=q).set(-1)
        JOB_STUCK_COUNT.set(-1)
        JOB_FAILED_COUNT.set(-1)
        WINDOWS_WORKER_ALIVE.set(-1)
        INTEGRATION_SUBSCRIBER_COUNT.set(-1)
        return

    try:
        # Queue depths
        for q in ['transcode_queue', 'local_transcode_queue', 'windows_transcode_queue']:
            TRANSCODE_QUEUE_DEPTH.labels(queue=q).set(r.llen(q))

        # Stuck and Failed jobs
        stuck = 0
        failed = 0
        now = time.time()
        # Using scan_iter to avoid blocking Redis on large keyspaces
        for key in r.scan_iter("job_history:*"):
            job = r.hgetall(key)
            status = job.get('status')
            last_update = float(job.get('last_update', 0))

            if status == 'processing' and (now - last_update) > (120 * 60):
                stuck += 1
            if status == 'failed':
                failed += 1
        
        JOB_STUCK_COUNT.set(stuck)
        JOB_FAILED_COUNT.set(failed)

        # Windows heartbeat
        WINDOWS_WORKER_ALIVE.set(1 if r.exists('worker:windows:heartbeat') else 0)

        # Pub/Sub subscribers
        # PUBSUB NUMSUB returns a list of [channel, count]
        sub_info = r.pubsub_numsub('transcoder:events')
        sub_count = sub_info[0][1] if sub_info else 0
        INTEGRATION_SUBSCRIBER_COUNT.set(sub_count)

    except Exception as e:
        print(f"Redis collection error: {e}")

def collect_sqlite_metrics():
    if not ADSERVER_DB.exists():
        IMPRESSION_COUNT_1H.set(-1)
        ACTIVE_AD_COUNT.set(-1)
        return

    try:
        conn = sqlite3.connect(f"file:{ADSERVER_DB}?mode=ro", uri=True)
        cursor = conn.cursor()
        
        # Impressions last 1h
        cursor.execute("SELECT COUNT(*) FROM impressions WHERE played_at > datetime('now', '-1 hour')")
        IMPRESSION_COUNT_1H.set(cursor.fetchone()[0])

        # Active ads
        cursor.execute("SELECT COUNT(*) FROM ads WHERE active=1")
        ACTIVE_AD_COUNT.set(cursor.fetchone()[0])

        conn.close()
    except Exception as e:
        print(f"SQLite collection error: {e}")
        IMPRESSION_COUNT_1H.set(-1)
        ACTIVE_AD_COUNT.set(-1)

def collect_log_metrics():
    if not FILL_RATE_FILE.exists():
        AD_FILL_RATE.set(-1)
        return

    try:
        with open(FILL_RATE_FILE, 'r') as f:
            rate = float(f.read().strip())
            AD_FILL_RATE.set(rate)
    except Exception as e:
        print(f"Error reading fill rate file: {e}")
        AD_FILL_RATE.set(-1)

def collect_system_metrics():
    try:
        # Count ffmpeg processes
        count = int(subprocess.check_output(['pgrep', '-c', 'ffmpeg']).strip())
        FFMPEG_PROCESS_COUNT.set(count)
    except subprocess.CalledProcessError:
        # pgrep returns 1 if no matches found
        FFMPEG_PROCESS_COUNT.set(0)
    except Exception as e:
        print(f"System metric collection error: {e}")
        FFMPEG_PROCESS_COUNT.set(-1)

if __name__ == '__main__':
    # Start the server to expose the metrics
    try:
        start_http_server(9200)
        print("Ziaoba Exporter started on port 9200")
        with open('/opt/ziaoba-monitor/exporters/exporter.log', 'a') as f:
            f.write(f"{time.ctime()}: Exporter started on port 9200\n")
    except Exception as e:
        with open('/opt/ziaoba-monitor/exporters/exporter.log', 'a') as f:
            f.write(f"{time.ctime()}: Failed to start server: {e}\n")
        exit(1)
    
    while True:
        try:
            r_client = get_redis_client()
            collect_redis_metrics(r_client)
            collect_sqlite_metrics()
            collect_log_metrics()
            collect_system_metrics()
            
            if r_client:
                r_client.close()
        except Exception as e:
            with open('/opt/ziaoba-monitor/exporters/exporter.log', 'a') as f:
                f.write(f"{time.ctime()}: Collection error: {e}\n")
        
        time.sleep(10)
