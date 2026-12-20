extends Node
## Global event bus. Systems never reference each other directly; they emit and listen here.
## That is what makes the pieces (chat, HUD, audio, admin panel...) reusable and swappable.

# connection / session
signal net_state_changed(state: int)
signal authenticated(card: Dictionary)
signal kicked(reason: String)
signal net_error(message: String)
signal rtt_updated(rtt_ms: float, jitter_ms: float)
signal transfer_ticket(to_server_id: String, endpoint: String, ticket: String)

# world / gameplay
signal wave_changed(wave: int, phase: String, remaining: float)
signal hive_alert(wave: int, event: Variant, warnings: Array)
signal combat_result(hit: Dictionary, xp: Variant)
signal local_hp_changed(hp: float, max_hp: float, delta: float)
signal local_alive_changed(alive: bool)
signal remote_fired(world_pos: Vector3, weapon_id: String)
signal local_fired(weapon_id: String)

# text
signal chat_line(sender: String, primary_tag: String, staff_tag: String, text: String)
signal command_result(ok: bool, lines: Array)
signal announcement(actor: String, text: String)
signal autocomplete(suggestions: Array)
signal system_line(kind: String, text: String)   # kind: info | warn | error

# ui
signal toast(text: String, kind: String)
signal goto_screen(screen_id: String, args: Dictionary)
signal settings_changed
signal chat_prefill(text: String)     # open the chat input with this text (e.g. "/kick bob ")
signal run_command(raw: String)       # send a slash command and show it in the log
signal fx_danger(danger: float, desaturation: float)   # drives the screen post effect
