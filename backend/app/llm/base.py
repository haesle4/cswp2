"""LLM abstraction. Anything that can return JSON matching a schema.

Swap point: add a file in this folder (e.g. openai_compat.py for hosted Qwen) that
implements `LLMClient`, then register it in container.py.
"""
from typing import Any, Protocol


class LLMError(Exception):
    """The model could not be reached or returned unusable output."""


class LLMClient(Protocol):
    name: str  # e.g. "ollama:qwen2.5", reported in PracticeItem.meta

    def complete_json(self, system: str, user: str, schema: dict[str, Any]) -> dict[str, Any]:
        """Return a dict that matches `schema`, or raise LLMError."""
        ...
