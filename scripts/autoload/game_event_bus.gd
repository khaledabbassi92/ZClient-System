extends Node
## Decoupled signal bus linking ZServerClient, WorldSyncManager, HorrorAudio, and UI.

# Auth & Connection
signal connection_state_changed(state: String, detail: String)
signal auth_succeeded(card: Dictionary, server_id: String, tick_rate_hz: int, resumed: bool)
signal auth_failed(reason: String)
signal health_checked(ok: bool, info: Dictionary)
signal servers_listed(servers: Array)
signal kicked(reason: String)
signal rtt_updated(rtt_ms: int)
signal transfer_ticket_received(to_server_id: String, endpoint: String, ticket: String)

# World & Combat
signal world_snapshot_received(snapshot: Dictionary)
signal combat_result_received(hit: Dictionary, xp: Variant)
signal hive_alert_received(wave: int, event_name: Variant, warnings: Array)
signal local_player_damaged(new_hp: float, max_hp: float, delta: float)
signal local_player_weapon_changed(weapon_id: String)
signal local_player_fired(weapon_id: String, muzzle_pos: Vector3)
signal local_player_stepped(sprinting: bool)
signal threat_proximity_changed(nearest_zombie_dist: float, hp_ratio: float, wave_phase: String)
signal nearest_crate_changed(crate_info: Dictionary)
signal extract_zone_updated(zone_pos: Vector3, radius: float, active: bool)
signal profile_updated(card: Dictionary, is_staff: bool, staff_priority: Variant)

# Economy, Loot & Sector State
signal wallet_updated(banked_cash: int, carried_cash: int, delta_banked: int, delta_carried: int, reason: String)
signal loot_dropped(item_id: String, display_name: String, quantity: int, cash_awarded: int, bag_full: bool)
signal death_summary_received(mode: String, carried_cash_lost: int, repair_fee: int, bag_items_lost: Array, durability_lost: int)
signal crate_claimed(crate_id: int, cash_awarded: int, item_id: Variant, quantity: int)
signal sector_data_updated(kind: String, payload: Dictionary)

# Chat & UI Focus
signal chat_received(sender_name: String, primary_tag: Variant, staff_tag: Variant, message: String)
signal announcement_received(actor: String, message: String)
signal command_result_received(output: Dictionary)
signal autocomplete_received(suggestions: Array)
signal server_error_received(message: String)
signal chat_focus_changed(is_open: bool)
signal terminal_focus_changed(is_open: bool)
