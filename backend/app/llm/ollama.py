"""Ollama client using structured outputs (`format` = JSON schema)."""
import json
from typing import Any

import httpx

from .base import LLMError


class OllamaClient:
    def __init__(self, model: str, base_url: str = "http://localhost:11434",
                 temperature: float = 0.8, timeout_s: float = 60, num_ctx: int = 8192,
                 think: bool | None = None):
        self.model = model
        self.base_url = base_url.rstrip("/")
        self.temperature = temperature
        self.timeout_s = timeout_s
        self.num_ctx = num_ctx   # Ollama's default (2048) would truncate the allowed-character list
        self.think = think       # False turns off hidden reasoning on thinking models (qwen3); None = model default
        self.name = f"ollama:{model}"

    def complete_json(self, system: str, user: str, schema: dict[str, Any]) -> dict[str, Any]:
        payload = {
            "model": self.model,
            "messages": [{"role": "system", "content": system},
                         {"role": "user", "content": user}],
            "format": schema,
            "stream": False,
            "options": {"temperature": self.temperature, "num_ctx": self.num_ctx},
        }
        if self.think is not None:
            payload["think"] = self.think
        try:
            r = httpx.post(f"{self.base_url}/api/chat", json=payload, timeout=self.timeout_s)
            r.raise_for_status()
        except httpx.HTTPError as e:
            raise LLMError(f"Ollama request failed ({self.base_url}, model {self.model}): {e}") from e
        content = r.json().get("message", {}).get("content", "")
        try:
            data = json.loads(content)
        except json.JSONDecodeError as e:
            raise LLMError(f"Ollama returned non-JSON content: {content[:200]!r}") from e
        if not isinstance(data, dict):
            raise LLMError(f"Ollama returned JSON that is not an object: {content[:200]!r}")
        return data
