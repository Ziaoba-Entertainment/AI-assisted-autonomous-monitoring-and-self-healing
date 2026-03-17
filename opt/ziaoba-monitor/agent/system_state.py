# /opt/ziaoba-monitor/agent/system_state.py
# System State Dataclass and Collector for Ziaoba AI Agent
# Version: 1.0.0

import asyncio
import httpx
import redis.asyncio as redis
import aiosqlite
import re
from dataclasses import dataclass, field
from typing import Dict, Any, Optional, List
from pathlib import Path

@dataclass
class SystemState:
    queue_depths: Dict[str, int] = field(default_factory=lambda: {
        "transcode_queue": -1,
        "local_transcode_queue": -1,
        "windows_transcode_queue": -1
    })
    adserver_health: Dict[str, Any] = field(default_factory=dict)
    adserver_components: Dict[str, Any] = field(default_factory=dict)
    metrics: Dict[str, float] = field(default_factory=dict)
    windows_worker_alive: bool = False
    integration_subscribers: int = 0
    recent_impressions: int = 0
    firing_alerts: List[Dict[str, Any]] = field(default_factory=list)
    disk_usage: str = "Unknown"

class StateCollector:
    def __init__(self, redis_password: Optional[str] = None):
        self.redis_password = redis_password
        self.redis_host = "localhost"
        self.redis_port = 6379
        self.adserver_db = Path("/opt/adserver/adserver.db")

    async def collect(self) -> SystemState:
        state = SystemState()
        
        # Run collections in parallel
        results = await asyncio.gather(
            self.get_queue_status(),
            self.get_adserver_health(),
            self.get_adserver_components(),
            self.get_ziaoba_metrics(),
            self.get_redis_status(),
            self.get_sqlite_metrics(),
            self.get_disk_usage(),
            return_exceptions=True
        )

        state.queue_depths = results[0] if not isinstance(results[0], Exception) else state.queue_depths
        state.adserver_health = results[1] if not isinstance(results[1], Exception) else {}
        state.adserver_components = results[2] if not isinstance(results[2], Exception) else {}
        state.metrics = results[3] if not isinstance(results[3], Exception) else {}
        
        redis_data = results[4] if not isinstance(results[4], Exception) else (False, 0)
        state.windows_worker_alive, state.integration_subscribers = redis_data
        
        state.recent_impressions = results[5] if not isinstance(results[5], Exception) else 0
        state.disk_usage = results[6] if not isinstance(results[6], Exception) else "Error"

        return state

    async def get_queue_status(self) -> Dict[str, int]:
        try:
            async with httpx.AsyncClient(timeout=5.0) as client:
                resp = await client.get("http://localhost:6666/api/queue/status")
                return resp.json()
        except Exception:
            return {"transcode_queue": -1, "local_transcode_queue": -1, "windows_transcode_queue": -1}

    async def get_adserver_health(self) -> Dict[str, Any]:
        try:
            async with httpx.AsyncClient(timeout=5.0) as client:
                resp = await client.get("http://localhost:8083/health")
                return resp.json()
        except Exception:
            return {"status": "unreachable"}

    async def get_adserver_components(self) -> Dict[str, Any]:
        try:
            async with httpx.AsyncClient(timeout=5.0) as client:
                resp = await client.get("http://localhost:8089/api/status")
                return resp.json()
        except Exception:
            return {"status": "unreachable"}

    async def get_ziaoba_metrics(self) -> Dict[str, float]:
        metrics = {}
        try:
            async with httpx.AsyncClient(timeout=5.0) as client:
                resp = await client.get("http://localhost:9200/metrics")
                for line in resp.text.splitlines():
                    if line.startswith("ziaoba_"):
                        match = re.match(r'(ziaoba_[a-z0-9_]+)(\{.*\})?\s+([0-9.-]+)', line)
                        if match:
                            metrics[match.group(1)] = float(match.group(3))
        except Exception:
            pass
        return metrics

    async def get_redis_status(self):
        try:
            r = redis.Redis(host=self.redis_host, port=self.redis_port, password=self.redis_password, db=0)
            alive = await r.exists("worker:windows:heartbeat")
            # PUBSUB NUMSUB returns a list of [channel, count]
            sub_info = await r.pubsub_numsub('transcoder:events')
            sub_count = sub_info[0][1] if sub_info else 0
            await r.aclose()
            return bool(alive), sub_count
        except Exception:
            return False, 0

    async def get_sqlite_metrics(self) -> int:
        if not self.adserver_db.exists():
            return 0
        try:
            async with aiosqlite.connect(self.adserver_db) as db:
                async with db.execute("SELECT count(*) FROM impressions WHERE played_at > datetime('now','-15 minutes')") as cursor:
                    row = await cursor.fetchone()
                    return row[0] if row else 0
        except Exception:
            return 0

    async def get_disk_usage(self) -> str:
        try:
            proc = await asyncio.create_subprocess_exec(
                'df', '-h', '/srv/vod',
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.PIPE
            )
            stdout, _ = await proc.communicate()
            return stdout.decode().strip()
        except Exception:
            return "Error"
