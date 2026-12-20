# AEGIS Quarantine: Godot client

Server-authoritative horror client for ZServer. Built and tested with **Godot 4.4.1** (GL Compatibility renderer). No art or audio assets: capsules and procedurally generated sound.

## Run it
1. Start the server (from the ZServer folder): set `AEGIS_TOKEN_SECRET` to a long random string, then `cargo run -p zs-server`.
2. Open this folder in Godot 4.4+ (Import, then select `project.godot`) and press **F5**.
3. First time on a fresh server: use **CLAIM OVERSEER** once. After that, **REGISTER NEW OPERATIVE** for more accounts. Run several copies of the game to test multiplayer.
Different server: type it into the "server" field on the login screen, or run with `-- --server=host:port`.

## Controls
WASD move, Shift sprint, mouse aim, LMB fire, 1-5 weapon, F flashlight, Enter/T chat, `/` command, Tab scoreboard, Esc pause, F3 net debug, F10 staff console (staff accounts only).
Chat: anything starting with `/` is a server command (Up/Down history, Tab autocomplete). Local-only: `/clear /fx 0-2 /volume 0-100 /debug /netsim <ms> <jitter>`.

## How sync works
- **Snapshots** arrive 20x/s. They are buffered and drawn ~100 ms in the past, interpolated between two snapshots. The delay widens automatically when the network is jittery (`ClockSync`).
- **Your movement** is predicted locally (no input lag) and sent to the server at up to 20 Hz, only when it changed. If the server ignores you (it silently drops moves >12 units away), `Reconciler` notices and resyncs.
- **Other players** get a small low-pass filter, because the server only moves a player when that player's packet arrives, so raw snapshot positions advance unevenly.
- **Send budget:** the server allows 30 messages/s per account across everything. `Net` keeps its own token bucket: shots/chat/commands are queued, movement is dropped first.
- **Shooting:** the client picks the target, the server decides if it hit.

## Layout (reuse points)
- `scripts/autoload/`: `Cfg` (all tunables), `Bus` (events), `Session`, `Net` (HTTP+WebSocket), `WorldSync` (snapshots, clock), `HorrorAudio`.
- `scripts/core/`: pure logic with no scene dependencies (budget, buffer, clock, reconciler, target picker, message routing, audio synthesis).
- `scripts/game/`: `Avatar`, `WorldView`, `LocalPlayer`. `scripts/ui/`: HUD, `ChatPanel`, `AdminPanel`, theme, post effect. `scripts/screens/`: one script per screen.

## Adding real models and animations
Nothing outside `Avatar` knows the body is a capsule. Call `avatar.attach_model(preload("res://your_model.tscn"))`. If the model has an `AnimationPlayer` with clips named `idle, walk, run, attack, hit, death`, they play automatically. Real sounds: put a stream in `HorrorAudio.streams["groan"]` (etc.) before it finishes loading.

## Horror audio
Layers (drone, tension, heartbeat, breathing) are mixed continuously from a danger value (nearest zombies, count, wave phase, low health, hive alerts). Whispers and creaks are placed around you at random; nearby zombies groan from their real positions.

## Performance
Pooled avatars with shared meshes/materials, no shadows or glow, entities created only when a new snapshot arrives, far entities culled, menus capped at 60 fps, three screen-effect levels (Off / Light / Full) in Settings.

## Tests (optional, need a running server for the last three)
`godot --headless --path . --script res://test/unit_tests.gd`
`godot --headless --path . res://test/ui_flow.tscn`
`godot --headless --path . res://test/bot.tscn -- --name=bot1 --mode=circle|hunter --duration=30`
