"""The local language model, served by Ollama from a Hugging Face GGUF file.

Message contents are never logged and never placed in exceptions.
"""

import base64
import json
import logging
from typing import Any, TypeVar

import httpx
from pydantic import BaseModel

from app.core.config import settings

logger = logging.getLogger("medimatch.ai.llm")

T = TypeVar("T", bound=BaseModel)

# Room for a long prescription of about 20 medicines
VISION_MAX_TOKENS = 1600


class LLMUnavailableError(Exception):
    """The model could not answer."""


class LLMClient:
    def __init__(self, transport: httpx.BaseTransport | None = None):
        self._http = httpx.Client(
            base_url=settings.OLLAMA_URL,
            timeout=httpx.Timeout(settings.LLM_TIMEOUT_SECONDS, connect=5.0),
            limits=httpx.Limits(keepalive_expiry=120),
            transport=transport,
        )

    def generate(
        self,
        messages: list[dict[str, str]],
        system_prompt: str,
        temperature: float = 0.8,
        schema: dict[str, Any] | None = None,
    ) -> str:
        return self._chat(
            settings.LLM_MODEL,
            [{"role": "system", "content": system_prompt}, *messages],
            temperature,
            schema,
            settings.LLM_MAX_TOKENS,
            keep_alive="1h",
        )

    def _chat(
        self,
        model: str,
        messages: list[dict[str, Any]],
        temperature: float,
        schema: dict[str, Any] | None,
        max_tokens: int,
        keep_alive: str,
    ) -> str:
        body: dict[str, Any] = {
            "model": model,
            "messages": messages,
            "stream": False,
            "think": False,
            "keep_alive": keep_alive,
            "options": {
                "temperature": temperature,
                "num_ctx": settings.LLM_CONTEXT_TOKENS,
                "num_predict": max_tokens,
            },
        }
        if schema:
            body["format"] = schema
        try:
            response = self._http.post("/api/chat", json=body)
            response.raise_for_status()
            content = response.json()["message"]["content"].strip()
        except (httpx.HTTPError, ValueError, KeyError) as e:
            raise LLMUnavailableError(type(e).__name__) from None
        if not content:
            raise LLMUnavailableError("Empty reply")
        return str(content)

    def read_image(self, image: bytes, prompt: str, response_model: type[T]) -> T:
        """Copies what a picture says into a fixed shape. Runs on this machine, like the chat."""
        raw = self._chat(
            settings.VISION_MODEL,
            [{"role": "user", "content": prompt, "images": [base64.b64encode(image).decode()]}],
            0,
            response_model.model_json_schema(),
            VISION_MAX_TOKENS,
            # The graphics card holds one model at a time, so the chat gets its place back soon
            keep_alive="2m",
        )
        try:
            return response_model.model_validate(json.loads(raw))
        except ValueError:
            raise LLMUnavailableError("The picture could not be read") from None

    def generate_structured(
        self,
        messages: list[dict[str, str]],
        system_prompt: str,
        response_model: type[T],
        schema: dict[str, Any] | None = None,
    ) -> T:
        """Ollama holds the model to the schema while it writes, so the JSON keeps its shape."""
        for _ in range(2):
            raw = self.generate(
                messages,
                system_prompt,
                temperature=0.1,
                schema=schema or response_model.model_json_schema(),
            )
            try:
                return response_model.model_validate(json.loads(raw))
            except ValueError:
                logger.warning(f"Model output did not parse as {response_model.__name__}")
        raise LLMUnavailableError("The model's answer could not be read")


_client: LLMClient | None = None


def get_llm_client() -> LLMClient:
    global _client
    if _client is None:
        _client = LLMClient()
    return _client


def set_llm_client(client: LLMClient | None) -> None:
    """Replaces the model in tests."""
    global _client
    _client = client
