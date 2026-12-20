import pytest

from aegis_client.client import AegisClient, AegisConfig, _vec3
from aegis_client.exceptions import AegisProtocolError


def test_websocket_url_conversion():
    assert AegisConfig("http://localhost:8090").ws_url == "ws://localhost:8090/ws"
    assert AegisConfig("https://example.com:9443").ws_url == "wss://example.com:9443/ws"


def test_vector_validation():
    assert _vec3((1, 2.5, -3)) == {"x": 1.0, "y": 2.5, "z": -3.0}
    with pytest.raises(ValueError):
        _vec3((1, 2))
    with pytest.raises(ValueError):
        _vec3((float("nan"), 0, 0))


def test_message_decoder():
    assert AegisClient._decode_message('{"type":"pong","ts_ms":12}')["type"] == "pong"
    with pytest.raises(AegisProtocolError):
        AegisClient._decode_message('{"message":"missing type"}')
    with pytest.raises(AegisProtocolError):
        AegisClient._decode_message("not json")


@pytest.mark.asyncio
async def test_client_lifecycle_without_network():
    async with AegisClient(AegisConfig()) as client:
        assert client.token is None
        assert not client.connected
