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
