class_name SupplyCrateEntity
extends Node3D
## Lightweight 3D supply crate synced from ZServer-Engine WorldSnapshot.supply_crates.
## Uses no physics picking so nearby crates never interfere with mouse look.

var crate_id: int = -1
var tier: int = 1

var _beacon: OmniLight3D
var _beacon_mesh: MeshInstance3D
var _label: Label3D
var _pulse_time: float = 0.0

func _ready() -> void:
	_build_visual()

func _build_visual() -> void:
	var body := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(1.15, 0.72, 0.85)
	body.mesh = box
	body.position = Vector3(0.0, 0.36, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.11, 0.08, 0.08)
	mat.metallic = 0.35
	mat.roughness = 0.58
	body.material_override = mat
	add_child(body)

	var trim := MeshInstance3D.new()
	var tbox := BoxMesh.new()
	tbox.size = Vector3(1.18, 0.08, 0.88)
	trim.mesh = tbox
	trim.position = Vector3(0.0, 0.58, 0.0)
	var tmat := StandardMaterial3D.new()
	tmat.albedo_color = Color(0.86, 0.16, 0.18)
	tmat.emission_enabled = true
	tmat.emission = Color(0.92, 0.22, 0.18)
	tmat.emission_energy_multiplier = 1.2
	trim.material_override = tmat
	add_child(trim)

	_beacon_mesh = MeshInstance3D.new()
	var orb := SphereMesh.new()
	orb.radius = 0.11
	orb.height = 0.22
	_beacon_mesh.mesh = orb
	_beacon_mesh.position = Vector3(0.0, 0.88, 0.0)
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(1.0, 0.76, 0.34)
	bmat.emission_enabled = true
	bmat.emission = Color(1.0, 0.62, 0.22)
	bmat.emission_energy_multiplier = 2.0
	_beacon_mesh.material_override = bmat
	add_child(_beacon_mesh)

	_beacon = OmniLight3D.new()
	_beacon.position = Vector3(0.0, 1.15, 0.0)
	_beacon.light_color = Color(1.0, 0.64, 0.24)
	_beacon.light_energy = 1.8
	_beacon.omni_range = 8.5
	add_child(_beacon)

	_label = Label3D.new()
	_label.position = Vector3(0.0, 1.38, 0.0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 24
	_label.outline_size = 2
	_label.pixel_size = 0.0045
	_label.modulate = Color(1.0, 0.84, 0.56)
	add_child(_label)

func apply_snapshot(c: Dictionary) -> void:
	crate_id = int(c.get("crate_id", -1))
	tier = int(c.get("tier", 1))
	var pos_dict: Variant = c.get("position", {})
	if pos_dict is Dictionary:
		global_position = Vector3(
			float(pos_dict.get("x", 0.0)),
			float(pos_dict.get("y", 0.0)),
			float(pos_dict.get("z", 0.0))
		)
	_label.text = "CRATE #%d · T%d" % [crate_id, tier]

func _process(delta: float) -> void:
	_pulse_time += delta
	var pulse: float = 0.65 + 0.35 * sin(_pulse_time * 4.2)
	if _beacon != null:
		_beacon.light_energy = 1.1 + pulse * 1.4
	if _beacon_mesh != null:
		_beacon_mesh.position.y = 0.88 + sin(_pulse_time * 2.8) * 0.06
