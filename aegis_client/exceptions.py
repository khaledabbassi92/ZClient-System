class AegisError(Exception):
    """Base exception for client failures."""


class AegisHTTPError(AegisError):
    def __init__(self, status_code: int, message: str, payload: object = None):
        self.status_code = status_code
        self.payload = payload
        super().__init__(f"HTTP {status_code}: {message}")


class AegisProtocolError(AegisError):
    """Malformed or unexpected protocol data."""


class AegisConnectionError(AegisError):
    """The WebSocket is unavailable or was closed."""
