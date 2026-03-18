# /opt/ziaoba-monitor/agent/ziaoba_agent.py
# Main AI Operations Agent for Ziaoba VOD Platform
# Version: 1.0.0

import os
import asyncio
import time
import json
from typing import List, Dict, Any, Optional
from fastapi import FastAPI, Request, BackgroundTasks
import uvicorn
import structlog
from pathlib import Path
from dotenv import load_dotenv

from system_state import StateCollector, SystemState
from gemini_client import GeminiClient
from action_dispatcher import ActionDispatcher

# Logging setup
structlog.configure(
    processors=[
        structlog.processors.TimeStamper(fmt="iso"),
        structlog.processors.JSONRenderer()
    ]
)
logger = structlog.get_logger()

app = FastAPI(title="Ziaoba AI Operations Agent")

# Global state
class AgentState:
    def __init__(self):
        self.start_time = time.time()
        self.last_alert = None
        self.history = []
        self.current_state = SystemState()
        self.warning_batch = []
        self.batch_lock = asyncio.Lock()
        
        # Load credentials
        load_dotenv("/etc/ziaoba/gemini.env")
        load_dotenv("/etc/ziaoba/redis.env")
        
        self.gemini_key = os.getenv("GEMINI_API_KEY")
        self.redis_pass = os.getenv("REDIS_PASSWORD")
        
        self.collector = StateCollector(redis_password=self.redis_pass)
        self.gemini = GeminiClient(api_key=self.gemini_key)
        self.dispatcher = ActionDispatcher()

agent = AgentState()

async def get_log_context(alert_name: str) -> str:
    log_map = {
        "transcoder": "/var/log/transcoder/worker.log",
        "adserver": "/opt/adserver/adserver.log",
        "nginx": "/var/log/nginx/streaming_error.log"
    }
    
    path = None
    for key, val in log_map.items():
        if key in alert_name.lower():
            path = val
            break
            
    if not path or not os.path.exists(path):
        return "No relevant log file found or accessible."
        
    try:
        # Read last 60 lines
        proc = await asyncio.create_subprocess_exec(
            'tail', '-n', '60', path,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE
        )
        stdout, _ = await proc.communicate()
        return stdout.decode()
    except Exception as e:
        return f"Error reading log: {str(e)}"

async def build_context(alert_data: Dict[str, Any]) -> str:
    alert_name = alert_data.get('alertname', 'Unknown')
    severity = alert_data.get('severity', 'unknown')
    value = alert_data.get('value', 'N/A')
    
    log_content = await get_log_context(alert_name)
    
    context = [
        f"ALERT: {alert_name}",
        f"SEVERITY: {severity}",
        f"CURRENT_VALUE: {value}",
        f"TIME: {time.strftime('%Y-%m-%d %H:%M:%S')}",
        "\n--- RELEVANT LOGS (Last 60 lines) ---",
        log_content,
        "\n--- SYSTEM STATE ---",
        f"Queue Depths: {json.dumps(agent.current_state.queue_depths)}",
        f"Windows Worker Alive: {agent.current_state.windows_worker_alive}",
        f"Fill Rate: {agent.current_state.metrics.get('ziaoba_ad_fill_rate', 'N/A')}%",
        f"Recent Impressions (15m): {agent.current_state.recent_impressions}",
        f"Integration Subscribers: {agent.current_state.integration_subscribers}",
        f"Disk Usage (/srv/vod): {agent.current_state.disk_usage}",
        "\n--- OTHER ACTIVE ALERTS ---",
        json.dumps(agent.current_state.firing_alerts)
    ]
    
    return "\n".join(context)

async def process_alert(alert_data: Dict[str, Any]):
    alert_name = alert_data.get('alertname', 'Unknown')
    logger.info("PROCESSING_ALERT", alert=alert_name)
    
    context_string = await build_context(alert_data)
    gemini_response = await agent.gemini.analyse_alert(context_string)
    
    action_result = await agent.dispatcher.dispatch(gemini_response, alert_name)
    
    history_entry = {
        "timestamp": time.time(),
        "alert": alert_name,
        "diagnosis": gemini_response.get('diagnosis'),
        "action": action_result.get('status'),
        "command": action_result.get('command'),
        "outcome": "success" if action_result.get('status') == 'executed' else "info"
    }
    
    agent.history.append(history_entry)
    if len(agent.history) > 20:
        agent.history.pop(0)
        
    agent.last_alert = alert_name

async def poll_system():
    while True:
        try:
            agent.current_state = await agent.collector.collect()
            
            # Check for critical thresholds proactively
            # Example: fill rate < 80
            fill_rate = agent.current_state.metrics.get('ziaoba_ad_fill_rate', 100)
            if fill_rate < 80:
                await process_alert({
                    "alertname": "ProactiveFillRateCritical",
                    "severity": "critical",
                    "value": fill_rate
                })
                
            # Windows heartbeat
            if not agent.current_state.windows_worker_alive:
                await process_alert({
                    "alertname": "ProactiveWindowsWorkerLost",
                    "severity": "critical",
                    "value": 0
                })
                
        except Exception as e:
            logger.error("POLLING_ERROR", error=str(e))
            
        await asyncio.sleep(60)

async def process_warning_batch():
    while True:
        await asyncio.sleep(300) # 5 minutes
        async with agent.batch_lock:
            if not agent.warning_batch:
                continue
            
            # Process the batch (simplified: process the most recent or aggregate)
            # For now, we process each one
            for alert in agent.warning_batch:
                await process_alert(alert)
            agent.warning_batch = []

@app.on_event("startup")
async def startup_event():
    logger.info("AGENT_STARTUP", version="1.0.0")
    # Verify connectivity (simplified)
    asyncio.create_task(poll_system())
    asyncio.create_task(process_warning_batch())

@app.post("/alert")
async def receive_alert(request: Request, background_tasks: BackgroundTasks):
    data = await request.json()
    # Alertmanager sends a list of alerts
    alerts = data.get('alerts', [])
    
    for alert in alerts:
        labels = alert.get('labels', {})
        severity = labels.get('severity', 'warning')
        alert_name = labels.get('alertname', 'Unknown')
        
        alert_payload = {
            "alertname": alert_name,
            "severity": severity,
            "value": alert.get('annotations', {}).get('value', 'N/A')
        }
        
        if severity == 'critical':
            background_tasks.add_task(process_alert, alert_payload)
        else:
            async with agent.batch_lock:
                agent.warning_batch.append(alert_payload)
                
    return {"status": "received"}

@app.get("/health")
async def health():
    return {
        "status": "ok",
        "version": "1.0.0",
        "uptime_s": int(time.time() - agent.start_time),
        "last_alert": agent.last_alert
    }

@app.get("/history")
async def get_history():
    return agent.history

if __name__ == "__main__":
    try:
        os.makedirs('/opt/ziaoba-monitor/agent/logs', exist_ok=True)
        with open('/opt/ziaoba-monitor/agent/logs/agent.log', 'a') as f:
            f.write(f"{time.ctime()}: AI Agent starting on port 9300\n")
        uvicorn.run(app, host="0.0.0.0", port=9300)
    except Exception as e:
        os.makedirs('/opt/ziaoba-monitor/agent/logs', exist_ok=True)
        with open('/opt/ziaoba-monitor/agent/logs/agent.log', 'a') as f:
            f.write(f"{time.ctime()}: AI Agent failed to start: {e}\n")
        exit(1)
