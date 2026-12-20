from __future__ import annotations

import asyncio
import json
import logging
import math
import time
import uuid
from collections.abc import AsyncIterator, Mapping
from dataclasses import dataclass
from typing import Any
from urllib.parse import quote, urlsplit

import httpx
from websockets.asyncio.client import ClientConnection, connect
from websockets.exceptions import ConnectionClosed

from .exceptions import AegisConnectionError, AegisHTTPError, AegisProtocolError

log = logging.getLogger(__name__)
PROTOCOL_VERSION = 1


@dataclass(slots=True)
class AegisConfig:
    """Gateway configuration. Supply the HTTP base URL, not the /ws endpoint."""

    base_url: str = "http://127.0.0.1:8090"
    timeout: float = 10.0
    connect_timeout: float = 10.0
    max_retries: int = 2
    retry_backoff: float = 0.35
    verify_tls: bool = True
    client_version: int = PROTOCOL_VERSION
    user_agent: str = "aegis-python-client/0.1.0"

    def __post_init__(self) -> None:
        parsed = urlsplit(self.base_url)
        if parsed.scheme not in {"http", "https"} or not parsed.netloc:
            raise ValueError("base_url must be an absolute HTTP(S) URL")
        if self.timeout <= 0 or self.connect_timeout <= 0:
            raise ValueError("timeouts must be positive")
        if self.max_retries < 0 or self.retry_backoff < 0:
            raise ValueError("retry settings cannot be negative")

    @property
    def ws_url(self) -> str:
        parsed = urlsplit(self.base_url.rstrip("/"))
        scheme = "wss" if parsed.scheme == "https" else "ws"
        return f"{scheme}://{parsed.netloc}/ws"


class AegisClient:
    """Async SDK for the Aegis HTTP and WebSocket protocol."""

    def __init__(self, config: AegisConfig | None = None) -> None:
        self.config = config or AegisConfig()
        self._http: httpx.AsyncClient | None = None
        self._ws: ClientConnection | None = None
        self._reader_task: asyncio.Task[None] | None = None
        self._events: asyncio.Queue[dict[str, Any] | BaseException] = asyncio.Queue(256)
        self._token: str | None = None
        self._username: str | None = None
        self._seq = 0
        self._closed = False

    @property
    def token(self) -> str | None:
        return self._token

    @property
    def username(self) -> str | None:
        return self._username

    @property
    def connected(self) -> bool:
        return self._ws is not None and self._ws.state.name != "CLOSED"

    async def __aenter__(self) -> AegisClient:
        await self._ensure_http()
        return self

    async def __aexit__(self, *_: object) -> None:
        await self.close()

    async def _ensure_http(self) -> httpx.AsyncClient:
        if self._closed:
            raise AegisConnectionError("client has been closed")
        if self._http is None:
            self._http = httpx.AsyncClient(
                base_url=self.config.base_url.rstrip("/"),
                timeout=httpx.Timeout(self.config.timeout, connect=self.config.connect_timeout),
                verify=self.config.verify_tls,
                headers={"User-Agent": self.config.user_agent, "Accept": "application/json"},
            )
        return self._http

    async def _request(
        self, method: str, path: str, *, json_body: Mapping[str, Any] | None = None
    ) -> Any:
        http = await self._ensure_http()
        attempts = self.config.max_retries + 1 if method.upper() in {"GET", "HEAD"} else 1
        for attempt in range(attempts):
            try:
                response = await http.request(method, path, json=json_body)
                try:
                    payload = response.json()
                except ValueError:
                    payload = response.text
                if response.is_error:
                    message = (
                        str(payload.get("error") or payload.get("message") or payload)
                        if isinstance(payload, dict)
                        else str(payload)
                    )
                    raise AegisHTTPError(response.status_code, message, payload)
                return payload
            except AegisHTTPError:
                raise
            except (httpx.TimeoutException, httpx.NetworkError):
                if attempt + 1 >= attempts:
                    raise
                await asyncio.sleep(self.config.retry_backoff * (2**attempt))
        raise RuntimeError("request retry loop exited unexpectedly")

    async def health(self) -> dict[str, Any]:
        result = await self._request("GET", "/health")
        if not isinstance(result, dict):
            raise AegisProtocolError("health endpoint returned a non-object response")
        return result

    async def metrics(self) -> str:
        http = await self._ensure_http()
        response = await http.get("/metrics", headers={"Accept": "text/plain"})
        if response.is_error:
            raise AegisHTTPError(response.status_code, response.text)
        return response.text

    async def servers(self) -> Any:
        return await self._request("GET", "/api/v1/servers")

    async def register(self, username: str, password: str) -> dict[str, Any]:
        return await self._authenticate_http("/api/v1/auth/register", username, password)

    async def login(self, username: str, password: str) -> dict[str, Any]:
        return await self._authenticate_http("/api/v1/auth/login", username, password)

    async def _authenticate_http(
        self, path: str, username: str, password: str
    ) -> dict[str, Any]:
        username = username.strip()
        if not username or not password:
            raise ValueError("username and password are required")
        result = await self._request(
            "POST", path, json_body={"username": username, "password": password}
        )
        if not isinstance(result, dict) or not isinstance(result.get("token"), str):
            raise AegisProtocolError("authentication response did not contain a token")
        self._token, self._username = result["token"], username
        return result

    async def player_card(self, username: str | None = None) -> dict[str, Any]:
        target = username or self._username
        if not target:
            raise ValueError("username is required")
        result = await self._request("GET", f"/api/v1/players/{quote(target, safe='')}/card")
        if not isinstance(result, dict):
            raise AegisProtocolError("player-card endpoint returned a non-object response")
        return result

    async def connect(self, token: str | None = None) -> dict[str, Any]:
        """Open /ws; the first frame must authenticate using protocol version 1."""
        auth_token = token or self._token
        if not auth_token:
            raise AegisConnectionError("login or provide a session token before connecting")
        await self.disconnect()
        try:
            self._ws = await connect(
                self.config.ws_url,
                open_timeout=self.config.connect_timeout,
                close_timeout=5,
                ping_interval=20,
                ping_timeout=20,
                max_size=1_048_576,
                compression=None,
                additional_headers={"User-Agent": self.config.user_agent},
            )
            await self._send_raw({
                "type": "authenticate",
                "token": auth_token,
                "client_version": self.config.client_version,
            })
            raw = await asyncio.wait_for(self._ws.recv(), timeout=self.config.timeout)
            response = self._decode_message(raw)
            if response["type"] == "error":
                await self.disconnect()
                raise AegisProtocolError(str(response.get("message", "authentication rejected")))
            if response["type"] != "authenticated":
                await self.disconnect()
                raise AegisProtocolError(
                    f"expected authenticated frame, received {response['type']!r}"
                )
            self._token = auth_token
            self._reader_task = asyncio.create_task(self._reader(), name="aegis-ws-reader")
            return response
        except (OSError, TimeoutError, ConnectionClosed) as exc:
            await self.disconnect()
            raise AegisConnectionError(f"could not establish WebSocket: {exc}") from exc

    async def _reader(self) -> None:
        assert self._ws is not None
        try:
            async for raw in self._ws:
                try:
                    event = self._decode_message(raw)
                    await self._queue_event(event)
                    if event["type"] == "kicked":
                        break
                except AegisProtocolError as exc:
                    await self._queue_event(exc)
        except ConnectionClosed as exc:
            await self._queue_event(AegisConnectionError(f"WebSocket closed: {exc}"))
        except asyncio.CancelledError:
            raise
        except Exception as exc:
            log.exception("Aegis reader failed")
            await self._queue_event(AegisConnectionError(str(exc)))

    async def _queue_event(self, event: dict[str, Any] | BaseException) -> None:
        if self._events.full():
            try:
                self._events.get_nowait()
                self._events.task_done()
            except asyncio.QueueEmpty:
                pass
        await self._events.put(event)

    @staticmethod
    def _decode_message(raw: str | bytes) -> dict[str, Any]:
        try:
            value = json.loads(raw)
        except (json.JSONDecodeError, UnicodeDecodeError, TypeError) as exc:
            raise AegisProtocolError(f"invalid JSON frame: {exc}") from exc
        if not isinstance(value, dict) or not isinstance(value.get("type"), str):
            raise AegisProtocolError("server frame must be an object with a string type")
        return value

    async def _send_raw(self, message: Mapping[str, Any]) -> None:
        if self._ws is None or self._ws.state.name == "CLOSED":
            raise AegisConnectionError("WebSocket is not connected")
        try:
            await self._ws.send(json.dumps(message, separators=(",", ":"), ensure_ascii=False))
        except ConnectionClosed as exc:
            raise AegisConnectionError(f"WebSocket closed: {exc}") from exc

    async def send(self, message: Mapping[str, Any]) -> None:
        if not isinstance(message.get("type"), str):
            raise ValueError("protocol message must include a string type")
        await self._send_raw(message)

    def _next_seq(self) -> int:
        self._seq += 1
        return self._seq

    async def move(
        self, position: tuple[float, float, float],
        aim: tuple[float, float, float] = (0, 0, 1),
    ) -> None:
        await self.send({
            "type": "move_intent", "pos": _vec3(position), "aim_dir": _vec3(aim),
            "seq": self._next_seq(),
        })

    async def fire(
        self, weapon_id: str, aim: tuple[float, float, float], target_entity_id: int,
        *, claim_headshot: bool = False,
    ) -> None:
        if not weapon_id or target_entity_id < 0:
            raise ValueError("weapon_id and a non-negative target_entity_id are required")
        await self.send({
            "type": "fire_intent", "weapon_id": weapon_id, "aim_dir": _vec3(aim),
            "target_entity_id": target_entity_id, "claim_headshot": bool(claim_headshot),
            "seq": self._next_seq(), "nonce": uuid.uuid4().hex,
        })

    async def chat(self, message: str) -> None:
        if not message.strip():
            raise ValueError("chat message cannot be empty")
        await self.send({"type": "chat", "message": message})

    async def command(self, raw: str) -> None:
        if not raw.strip():
            raise ValueError("command cannot be empty")
        await self.send({"type": "command", "raw": raw})

    async def autocomplete(self, prefix: str) -> None:
        await self.send({"type": "autocomplete", "prefix": prefix})

    async def request_transfer(self, target_server_id: str) -> None:
        if not target_server_id:
            raise ValueError("target_server_id is required")
        await self.send({"type": "request_transfer", "target_server_id": target_server_id})

    async def ping(self) -> None:
        await self.send({"type": "ping", "ts_ms": time.time_ns() // 1_000_000})

    async def next_event(self, timeout: float | None = None) -> dict[str, Any]:
        try:
            event = await asyncio.wait_for(self._events.get(), timeout=timeout)
        except TimeoutError:
            raise
        self._events.task_done()
        if isinstance(event, BaseException):
            raise event
        return event

    async def events(self) -> AsyncIterator[dict[str, Any]]:
        while True:
            yield await self.next_event()

    async def disconnect(self) -> None:
        task, self._reader_task = self._reader_task, None
        if task is not None and task is not asyncio.current_task():
            task.cancel()
            await asyncio.gather(task, return_exceptions=True)
        ws, self._ws = self._ws, None
        if ws is not None:
            try:
                await ws.close()
            except Exception:
                log.debug("WebSocket close failed", exc_info=True)

    async def close(self) -> None:
        if self._closed:
            return
        await self.disconnect()
        if self._http is not None:
            await self._http.aclose()
            self._http = None
        self._closed = True


def _vec3(value: tuple[float, float, float]) -> dict[str, float]:
    if len(value) != 3:
        raise ValueError("3D vectors must contain exactly three coordinates")
    coords = tuple(float(part) for part in value)
    if not all(math.isfinite(part) for part in coords):
        raise ValueError("vector coordinates must be finite")
    return {"x": coords[0], "y": coords[1], "z": coords[2]}
