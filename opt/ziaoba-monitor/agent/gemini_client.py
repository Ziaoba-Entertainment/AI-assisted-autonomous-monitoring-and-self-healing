# /opt/ziaoba-monitor/agent/gemini_client.py
# Gemini API Client for Ziaoba AI Agent
# Version: 1.0.0

import os
import json
import asyncio
import time
import google.generativeai as genai
from typing import Dict, Any, Optional
import structlog

logger = structlog.get_logger()

class GeminiClient:
    def __init__(self, api_key: str):
        self.api_key = api_key
        genai.configure(api_key=self.api_key)
        self.model = genai.GenerativeModel('gemini-2.0-flash')
        self.system_instruction = (
            "You are an autonomous operations agent for Ziaoba, a production VOD streaming "
            "platform. Analyse the provided alert context. You MUST respond with ONLY a "
            "valid JSON object. No markdown, no explanation, just the JSON object. "
            "Required fields: "
            "{"
            "  diagnosis: string (1-2 sentences describing the root cause),"
            "  confidence: 'high' | 'medium' | 'low',"
            "  recommended_action: string (clear human-readable description),"
            "  safe_to_automate: boolean (true ONLY if action is reversible and low-risk),"
            "  automation_command: string | null (exact command if safe_to_automate=true),"
            "  github_fix_required: boolean,"
            "  github_fix_description: string | null,"
            "  notify_human: boolean (true if human review needed regardless of automation)"
            "}"
        )

    async def analyse_alert(self, context_string: str) -> Dict[str, Any]:
        retries = 3
        backoff = [2, 4, 8]
        
        for i in range(retries):
            start_time = time.time()
            try:
                # google-generativeai is synchronous, so we run in thread
                response = await asyncio.to_thread(
                    self.model.generate_content,
                    f"{self.system_instruction}\n\nCONTEXT:\n{context_string}",
                    generation_config=genai.types.GenerationConfig(
                        temperature=0.1,
                        max_output_tokens=1024
                    )
                )
                
                latency_ms = int((time.time() - start_time) * 1000)
                
                # Extract text and clean up potential markdown formatting
                text = response.text.strip()
                if text.startswith("```json"):
                    text = text[7:-3].strip()
                elif text.startswith("```"):
                    text = text[3:-3].strip()
                
                data = json.loads(text)
                
                # Validate required fields
                required = [
                    "diagnosis", "confidence", "recommended_action", 
                    "safe_to_automate", "automation_command", 
                    "github_fix_required", "github_fix_description", "notify_human"
                ]
                if all(k in data for k in required):
                    logger.info("gemini_api_call", 
                                alert_name="analysis", 
                                latency_ms=latency_ms,
                                status="success")
                    return data
                else:
                    raise ValueError("Missing required fields in Gemini response")

            except Exception as e:
                logger.error("gemini_api_error", attempt=i+1, error=str(e))
                if i < retries - 1:
                    await asyncio.sleep(backoff[i])
                else:
                    break

        # Fallback response
        return {
            "diagnosis": "Gemini API unreachable — rule-based fallback active",
            "confidence": "low",
            "recommended_action": "Manually investigate the alert",
            "safe_to_automate": False,
            "automation_command": None,
            "github_fix_required": False,
            "github_fix_description": None,
            "notify_human": True
        }
