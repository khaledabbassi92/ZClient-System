# ZClient-System (Godot 4)

Survival-horror multiplayer client for **ZServer-Engine** (`khaledabbassi92/ZServer-Engine`).

## Open in Godot 4

1. Start the Rust server (`cargo run -p zs-server`, default `http://127.0.0.1:8090` / `ws://127.0.0.1:8090/ws`).
2. Open **Godot 4**, click **Import**, and select `project.godot` in this folder.
3. Press **Play (F5)**.

## Red & Black Rebuild Summary

- **Mouse-Lock Fixes (`scripts/entities/local_player.gd`, `scripts/entities/zombie_entity.gd`, `scripts/world/quarantine_arena.gd`)**: Disabled viewport `physics_object_picking`, set `input_ray_pickable = false` and `monitoring = false` on zombie hitbox `Area3D`s, moved mouse look and weapon switching (`1–5`) directly into `_input()`, deferred mouse capture on scene load and window focus-in, added `F2` mouse lock toggle and click-to-recapture, allowed looking around while downed, cached zombie HP text updates, and disabled directional shadows for smoother GL Compatibility frame pacing.
- **Main Menu (`scripts/ui/main_menu.gd`)**: Red-and-black sidebar layout built around the single global `ZSERVER` instance (Online / Offline status, player count, measured HTTP ping, Connect / Reconnect, readable errors), auth/register flow, categorized Settings (`Audio`, `Display`, `Controls`, `Gameplay`), and Controls reference. Existing `servers_listed` signal handling stays intact for future multi-server expansion.
- **Minimal Horror HUD & Pause (`scripts/ui/game_hud.gd`)**: Red-and-black explicit-offset HUD keeping health numeral + crimson bar, active weapon (`1–5`, no fabricated ammo since protocol v1 omits ammo), hairline crosshair with hit/headshot ticks, wave + player count, reactive damage/proximity vignette, atmospheric Hive Mind flicker banner, and downed indication. All HUD nodes enforce `MOUSE_FILTER_IGNORE` so they never block mouse look. Technical diagnostics (server ID, tick rate, latency, entity counts) live in **Pause → Settings → Gameplay**. Pause menu is strictly `Resume`, `Settings`, `Controls`, `Disconnect`.
- **Always-Visible Horror Chat (`scripts/ui/command_chat.gd`)**: Red-and-black translucent comms panel anchored explicitly above the bottom-left HP readout (`COMMS · ZSERVER` header + `[T] Transmit [/] Command` hint always visible, `MOUSE_FILTER_IGNORE` while closed). Preserves `All` / `Radio` / `Hive` / `Cmd` filters with unread counts, timestamps, `RADIO ›` / `CMD ›` prompt cue, repeated `Tab` autocomplete cycling, 30-entry `Up`/`Down` history, `PgUp`/`PgDn` scrolling, safe BBCode escaping, and crimson interference pulse on Hive Mind alerts and errors.
- **Shaders (`shaders/damage_vignette.gdshader`, `shaders/horror_crt.gdshader`)**: Lightweight branchless red-tinted shaders preserving existing uniforms and adding subtle contextual `interference` distortion for Hive Mind events and damage spikes.

- **ZServer-Engine Sector Sync (`scripts/autoload/zserver_client.gd`, `scripts/data/zserver_catalog.gd`, `scripts/autoload/world_sync_manager.gd`)**: Caught up to `khaledabbassi92/ZServer-Engine` commit `9a15916` with `claim_crate`, `wallet_update`, `loot_drop`, `death_summary`, `crate_claimed`, live `/api/v1/catalog` hydration, authenticated `/api/v1/me/{wallet,items,trades}` and `/api/v1/market` calls, `active_wave`/`safe_zone`/event/mutation tracking, `move_speed_multiplier`, initial equipped weapon sync, and `±30.0` arena bounds.
- **Sector Terminal (`scripts/ui/sector_terminal.gd`)**: Red-and-black overlay (`B`) covering `LOADOUT`, `STORE`, `MARKET`, `TRADES`, and `SECTORS & PROFILE` wired to real server REST data and slash commands (`/equip`, `/use`, `/extract`, `/stash upgrade`, `/shop`, `/bank`, `/market`, `/trade`, and sector transfers). Keeps `MOUSE_FILTER_IGNORE` while closed.
- **Supply Crates (`scripts/entities/supply_crate.gd`)**: Lightweight 3D crate beacons synced from `WorldSnapshot.supply_crates` with proximity `[E]` claim prompt (server-validated `<= 12m`).

All autoloads preserve backwards-compatible signal signatures and remain pure Godot 4.

## Controls

| Action | Key |
| :--- | :--- |
| Move / Strafe | `W A S D` / Arrows |
| Sprint / Jump | `Shift` / `Space` |
| Fire / Melee | Left Mouse |
| Switch Weapons | `1` M9 · `2` MK18 · `3` M24 · `4` M320 · `5` K-Bar |
| Claim Supply Crate | `E` |
| Sector Terminal | `B` |
| Radio Chat | `T` |
| Command Prompt | `/` |
| Autocomplete Cycle | `Tab` |
| Chat / Command History | `Up` / `Down` |
| Scroll Comms | `PgUp` / `PgDn` |
| Mouse Lock Toggle | `F2` |
| Pause Menu | `Esc` |

---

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
