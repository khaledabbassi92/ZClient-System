class_name ServerEvents
extends Node
## Translates raw server messages into Bus signals. This is the ONLY place that knows the wire
## names of the text/combat messages, so UI and audio never touch the protocol. (World snapshots
## are handled by WorldSync, the connection itself by Net.) Add one to any scene tree to get events:
## the real client does it in Main, headless test bots do it themselves.

func _ready() -> void:
	Net.on("chat_broadcast", _on_chat)
	Net.on("command_result", _on_command_result)
	Net.on("announcement", _on_announcement)
	Net.on("hive_alert", _on_hive)
	Net.on("combat_result", _on_combat)
	Net.on("autocomplete_suggestions", _on_autocomplete)

func _exit_tree() -> void:
	Net.off("chat_broadcast", _on_chat)
	Net.off("command_result", _on_command_result)
	Net.off("announcement", _on_announcement)
	Net.off("hive_alert", _on_hive)
	Net.off("combat_result", _on_combat)
	Net.off("autocomplete_suggestions", _on_autocomplete)

func _on_chat(m: Dictionary) -> void:
	Bus.chat_line.emit(str(m.get("sender_name", "?")), str(m.get("primary_tag", "") if m.get("primary_tag") != null else ""),
			str(m.get("staff_tag", "") if m.get("staff_tag") != null else ""), str(m.get("message", "")))

func _on_command_result(m: Dictionary) -> void:
	Bus.command_result.emit(true, m.get("lines", []))

func _on_announcement(m: Dictionary) -> void:
	Bus.announcement.emit(str(m.get("actor", "")), str(m.get("message", "")))

func _on_hive(m: Dictionary) -> void:
	Bus.hive_alert.emit(int(m.get("wave", 0)), m.get("event"), m.get("warnings", []))

func _on_combat(m: Dictionary) -> void:
	Bus.combat_result.emit(m.get("hit", {}), m.get("xp"))

func _on_autocomplete(m: Dictionary) -> void:
	Bus.autocomplete.emit(m.get("suggestions", []))
