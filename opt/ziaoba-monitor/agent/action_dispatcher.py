# /opt/ziaoba-monitor/agent/action_dispatcher.py
# Action Dispatcher for Ziaoba AI Agent
# Version: 1.0.0

import os
import asyncio
import subprocess
import time
import json
from typing import Dict, Any, Optional
import structlog

logger = structlog.get_logger()

WHITELIST = (
    'systemctl restart adserver.service',
    'systemctl restart adserver-admin.service',
    'systemctl restart ad-redis-listener.service',
    'systemctl restart transcoder-worker.service',
    'systemctl restart transcoder-router.service',
    'systemctl restart transcoder-scanner.service',
    'systemctl restart nginx.service',
    'python3 /opt/transcoder/auto_requeue.py',
    '/opt/ziaoba-monitor/playbooks/kill_stuck_ffmpeg.sh',
    '/opt/ziaoba-monitor/playbooks/rebalance_queue.sh',
    '/opt/ziaoba-monitor/playbooks/restart_adserver.sh',
    '/opt/ziaoba-monitor/playbooks/restart_redis_listener.sh',
    '/opt/ziaoba-monitor/playbooks/handle_windows_worker_lost.sh',
    '/opt/ziaoba-monitor/playbooks/diagnose_fill_rate.sh',
    '/opt/ziaoba-monitor/playbooks/restart_nginx.sh',
)

class ActionDispatcher:
    def __init__(self):
        self.dry_run = os.getenv('DRY_RUN', 'false').lower() == 'true'
        self.log_path = "/opt/ziaoba-monitor/agent/logs/agent.log"
        os.makedirs(os.path.dirname(self.log_path), exist_ok=True)

    async def dispatch(self, gemini_response: Dict[str, Any], alert_name: str) -> Dict[str, Any]:
        # Log full response
        with open(self.log_path, "a") as f:
            f.write(f"{time.strftime('%Y-%m-%d %H:%M:%S')} | {alert_name} | {json.dumps(gemini_response)}\n")

        command = gemini_response.get('automation_command')
        safe = gemini_response.get('safe_to_automate', False)
        confidence = gemini_response.get('confidence', 'low')

        result = {
            "action": "none",
            "command": command,
            "status": "skipped",
            "exit_code": None
        }

        if not command:
            return result

        if command not in WHITELIST:
            logger.warning("UNSAFE_COMMAND_REJECTED", command=command, alert=alert_name)
            result["status"] = "rejected_unsafe"
            return result

        if not (safe and confidence == 'high'):
            logger.info("AUTOMATION_SKIPPED", reason="not_safe_or_low_confidence", alert=alert_name)
            return result

        if self.dry_run:
            logger.info("DRY_RUN_EXECUTION", command=command, alert=alert_name)
            result["status"] = "dry_run"
            return result

        # Execute command
        logger.info("EXECUTING_COMMAND", command=command, alert=alert_name)
        try:
            proc = await asyncio.create_subprocess_shell(
                command,
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.PIPE
            )
            try:
                stdout, stderr = await asyncio.wait_for(proc.communicate(), timeout=120.0)
                exit_code = proc.returncode
                logger.info("EXECUTED", 
                            timestamp=time.time(), 
                            alert=alert_name, 
                            command=command, 
                            exit_code=exit_code)
                result["status"] = "executed"
                result["exit_code"] = exit_code
                result["action"] = "automated_fix"
            except asyncio.TimeoutError:
                proc.kill()
                logger.error("COMMAND_TIMEOUT", command=command, alert=alert_name)
                result["status"] = "timeout"
        except Exception as e:
            logger.error("EXECUTION_ERROR", command=command, alert=alert_name, error=str(e))
            result["status"] = "error"

        if gemini_response.get('github_fix_required'):
            # Placeholder for github_pr_creator.py call
            logger.info("GITHUB_FIX_REQUESTED", description=gemini_response.get('github_fix_description'))
            result["github_pr"] = "requested"

        return result
