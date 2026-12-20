<<<<<<< HEAD
# Aegis Python Client

An asynchronous Python SDK and terminal client for the Aegis Quarantine Rust server.

This is a protocol client, not a second game engine. The Rust server remains authoritative for movement validation, hit detection, damage, XP, ranks, permissions, zombie simulation, moderation, and persistence. Python submits intents and consumes server events.

## Capabilities

- HTTP health checks, Prometheus metrics, shard discovery, account registration/login, and player cards.
- WebSocket protocol-v1 authentication and live event streaming.
- Movement and fire intents, chat, commands, autocomplete, transfer requests, and ping.
- Bounded event buffering, request timeouts, safe retries for idempotent GET requests, and protocol validation.
- A headless terminal interface for testing real server logic without rendering or physics.

## Requirements and installation

Python 3.11+ and a running Aegis server (HTTP/WebSocket gateway defaults to port 8090).

PowerShell:

```powershell
py -m venv .venv
.\.venv\Scripts\Activate.ps1
py -m pip install --upgrade pip
py -m pip install -e .
```

Linux/macOS:

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install --upgrade pip
python -m pip install -e .
```

## Run

Start the Rust server from its own repository:

```bash
cargo run -p zs-server
```

Then check the gateway:

```powershell
aegis --url http://127.0.0.1:8090 health
aegis --url http://127.0.0.1:8090 servers
```

Register or log in. The password is requested interactively and is not stored in shell history:

```powershell
aegis --url http://127.0.0.1:8090 register Operator01
aegis --url http://127.0.0.1:8090 login Operator01
```

Interactive commands:
- `/help`, `/who`, `/stats`, `/rank list`: execute a server command.
- `:chat MESSAGE`: send chat.
- `:complete PREFIX`: request command suggestions.
- `:ping`: application-level ping.
- `:card`: fetch the player card.
- `:quit`: disconnect cleanly.

Set `AEGIS_URL` to change the default gateway URL. The `--insecure` flag disables TLS verification and is intended only for local testing with a self-signed certificate.

## SDK example

```python
import asyncio
from aegis_client import AegisClient, AegisConfig

async def main():
    async with AegisClient(AegisConfig("http://127.0.0.1:8090")) as client:
        await client.login("Operator01", "your-password")
        authenticated = await client.connect()
        print("Connected as", authenticated["card"]["username"])
        await client.command("/who")
        await client.ping()

        try:
            while True:
                print(await client.next_event(timeout=30))
        except TimeoutError:
            print("No server event during the last 30 seconds.")
        finally:
            await client.disconnect()

asyncio.run(main())
```

## Protocol mapping

The SDK follows the server's tagged JSON protocol in `crates/zs-network/src/protocol.rs`:

- First WebSocket frame: `authenticate` with the session token and `client_version: 1`.
- Client messages: `move_intent`, `fire_intent`, `chat`, `command`, `autocomplete`, `request_transfer`, and `ping`.
- Server messages: `authenticated`, `world_snapshot`, `combat_result`, `chat_broadcast`, `announcement`, `hive_alert`, `command_result`, `autocomplete_suggestions`, `transfer_ticket`, `kicked`, `error`, and `pong`.

## Security boundaries

- Session tokens stay in memory; this client does not persist credentials or tokens.
- Use HTTPS outside local development.
- The client never grants itself privileges or treats client-supplied damage, XP, rank, or permission data as authoritative.
- Fire intents carry a fresh nonce and monotonic sequence number; the server owns replay detection and gameplay validation.
- Authentication POST requests are never automatically retried.
- The event queue is bounded to prevent unbounded memory growth.

## Development

```bash
python -m pip install -e ".[dev]"
pytest
```

This repository contains the SDK and headless test client only. It does not render graphics, simulate physics, or duplicate the Rust rank, zombie, combat, or permission systems.
=======
# ZServer Quarantine Client (Godot 4.3+)

Ready-to-run multiplayer Godot 4.3+ client wired directly to
[`khaledabbassi92/ZServer-Engine`](https://github.com/khaledabbassi92/ZServer-Engine).

## Quickstart

1. Start the Rust central server:
   ```bash
   cargo run -p zs-server
   ```
   Default endpoints: HTTP/WS `http://127.0.0.1:8090` and `ws://127.0.0.1:8090/ws`.

2. Unzip this archive, open **Godot 4.3+**, click **Import**, select `project.godot`, and press **Play (F5)**.

3. To test multiple clients on one machine:
   - Run multiple instances via Godot's **Debug -> Customize Run Instances** (enable 2–4 instances), OR export a build and run alongside the editor.
   - Register distinct accounts on the Containment Terminal screen (e.g. `alpha`, `bravo`) and click **Deploy**.

## Controls

| Action | Key |
| :--- | :--- |
| Move / Strafe | `W A S D` |
| Sprint / Jump | `Shift` / `Space` |
| Fire / Melee | `Left Mouse` |
| Switch Weapons | `1` `2` `3` `4` `5` (M9, MK18, M24, M320, K-Bar) |
| Open Radio Chat | `T` or `Enter` |
| Open Command Prompt (`/`) | `/` |
| Server Autocomplete | `Tab` (while chat/command is open) |
| Command History | `Up` / `Down` |
| Pause / Audio Mixer | `Esc` |

## Sync Philosophy (Zero Overhead)

- **Instant local movement**: Input moves your capsule on the very next physics frame.
- **20 Hz throttled intents**: `move_intent` is sent at `20 Hz` only when position or aim actually changes.
- **Lightweight drift snap**: Local position only snaps if authoritative server position drifts by more than `2.5 m`.
- **Direct remote snapshot updates**: `remote_blend_factor = 0` (`0.0` snaps straight to latest server tick with zero buffering latency; raise slightly to `0.25`–`0.35` only if desired).

## Swapping Future 3D Models, Animations & Audio

- **Player / Zombie Models**: Open `remote_player.gd` or `zombie_entity.gd`. Replace the capsule mesh created inside `VisualMount` with your `.glb` / `PackedScene`. Keep `HitboxHead` and `HitboxBody` intact for accurate headshot raycasts.
- **Animations**: Attach your `AnimationTree` controller to `VisualMount` and extend `scripts/entities/animation_bridge.gd`. All network events (`set_locomotion`, `trigger_fire`, `trigger_hit`, `trigger_attack`, `trigger_death`, `set_rallied`) are already wired.
- **Audio Assets**: Call `HorrorAudio.register_override_stream("mk18_fire", preload("res://audio/mk18.wav"))` to replace any procedural cue with recorded Foley—all Godot audio buses (`HorrorAmbience`, `Heartbeat`, `Weapons`, `DiegeticSFX`, `Comms`) remain intact.
>>>>>>> fe5e3dc (Initial upload of ZClient-System)
