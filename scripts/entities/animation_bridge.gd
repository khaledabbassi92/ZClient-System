class_name AnimationBridge
extends Node
## Drop-in animation adapter attached under VisualMount on players and zombies.
## Currently drives minimal capsule squash/flash feedback; subclass or replace it
## once real .glb rigs and AnimationTree state machines are imported.

signal locomotion_updated(speed: float, grounded: bool, sprinting: bool)
signal action_triggered(action_name: String)

var _visual_root: Node3D = null
var _accent_material: StandardMaterial3D = null
var _base_color: Color = Color.WHITE
var _flash_timer: float = 0.0
var _rallied: bool = false

func setup(visual_root: Node3D, accent_material: StandardMaterial3D = null) -> void:
	_visual_root = visual_root
	_accent_material = accent_material
	if _accent_material != null:
		_base_color = _accent_material.albedo_color

func _process(delta: float) -> void:
	if _flash_timer > 0.0:
		_flash_timer -= delta
		if _flash_timer <= 0.0 and _accent_material != null:
			_accent_material.albedo_color = _base_color
			_accent_material.emission_energy_multiplier = 1.15 if _rallied else 0.35

func set_locomotion(speed: float, grounded: bool, sprinting: bool) -> void:
	locomotion_updated.emit(speed, grounded, sprinting)

func trigger_fire(weapon_id: String) -> void:
	action_triggered.emit("fire:" + weapon_id)

func trigger_hit(headshot: bool) -> void:
	_flash_timer = 0.11
	if _accent_material != null:
		_accent_material.albedo_color = Color(1.0, 0.92, 0.72) if headshot else Color(1.0, 0.45, 0.45)
		_accent_material.emission_energy_multiplier = 1.8
	if _visual_root != null:
		var tw := create_tween()
		tw.tween_property(_visual_root, "scale", Vector3(1.08, 0.94, 1.08), 0.05)
		tw.tween_property(_visual_root, "scale", Vector3.ONE, 0.09)
	action_triggered.emit("headshot" if headshot else "hit")

func trigger_attack() -> void:
	action_triggered.emit("attack")

func trigger_death() -> void:
	if _visual_root != null:
		var tw := create_tween()
		tw.tween_property(_visual_root, "scale", Vector3(1.1, 0.2, 1.1), 0.18)
	action_triggered.emit("death")

func set_rallied(active: bool) -> void:
	_rallied = active
	if _accent_material != null and _flash_timer <= 0.0:
		_accent_material.emission_energy_multiplier = 1.15 if active else 0.35
