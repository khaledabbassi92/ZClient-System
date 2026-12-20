extends Node
## Who we are and what the server told us about itself: token, player card, staff status,
## weapon catalog. All HTTP calls return {ok, status, data, error} and never throw.

var token: String = ""
var card: Dictionary = {}
var username: String = ""
var account_id: String = ""
var staff_roles: Array = []
var is_staff: bool = false
var weapons: Dictionary = {}          # id -> catalog entry (range, fire interval, unlock level)
var zombie_ids: Array = ["DRONE", "STALKER", "BULWARK", "BILE_CASTER", "SYNAPSE_NODE", "APEX_STRAIN"]
var server_name: String = ""
var server_id: String = ""
var bootstrap_open: bool = false

func is_logged_in() -> bool:
	return token != ""

func level() -> int:
	return int(card.get("progression", {}).get("stats", {}).get("level", 1))

func equipped_weapon() -> String:
	return str(card.get("inventory", {}).get("equipped_primary", "MK18_CARBINE"))

func unlocked_weapons() -> Array:
	var w: Array = card.get("inventory", {}).get("unlocked_weapons", [])
	return w if not w.is_empty() else ["MK18_CARBINE"]

func weapon_info(id: String) -> Dictionary:
	return weapons.get(id, {"id": id, "fire_interval_ms": 250, "max_range": 40.0, "display_name": id})

func apply_card(new_card: Dictionary) -> void:
	card = new_card
	username = str(card.get("username", username))
	account_id = str(card.get("account_id", account_id))
	staff_roles = card.get("identity", {}).get("staff_roles", [])
	is_staff = not staff_roles.is_empty()

func clear() -> void:
	token = ""
	card = {}
	username = ""
	account_id = ""
	staff_roles = []
	is_staff = false

# ---------------------------------------------------------------------------------------------
func server_status() -> Dictionary:
	var r := await Net.http(HTTPClient.METHOD_GET, "/api/v1/auth/bootstrap-status")
	if r.ok:
		bootstrap_open = bool(r.data.get("bootstrap_open", not bool(r.data.get("has_overseer", true))))
		server_name = str(r.data.get("display_name", ""))
		server_id = str(r.data.get("server_id", ""))
	return r

func login(user: String, password: String) -> Dictionary:
	return await _auth("/api/v1/auth/login", user, password)

func register(user: String, password: String) -> Dictionary:
	return await _auth("/api/v1/auth/register", user, password)

func claim_overseer(user: String, password: String) -> Dictionary:
	return await _auth("/api/v1/auth/bootstrap-overseer", user, password)

func _auth(path: String, user: String, password: String) -> Dictionary:
	var r := await Net.http(HTTPClient.METHOD_POST, path, {"username": user, "password": password})
	if r.ok and typeof(r.data) == TYPE_DICTIONARY and r.data.has("token"):
		token = str(r.data["token"])
		apply_card(r.data.get("card", {}))
		Cfg.last_username = user
		Cfg.save_settings()
		await fetch_catalog()
	return r

func refresh_profile() -> Dictionary:
	var r := await Net.http(HTTPClient.METHOD_GET, "/api/v1/auth/me", null, token)
	if r.ok and typeof(r.data) == TYPE_DICTIONARY:
		apply_card(r.data.get("card", r.data))
	return r

func fetch_catalog() -> Dictionary:
	var r := await Net.http(HTTPClient.METHOD_GET, "/api/v1/catalog")
	if r.ok and typeof(r.data) == TYPE_DICTIONARY:
		weapons.clear()
		for w in r.data.get("weapons", []):
			weapons[str(w.get("id", ""))] = w
		var zs: Array = r.data.get("zombies", r.data.get("archetypes", []))
		var ids: Array = []
		for z in zs:
			if typeof(z) == TYPE_DICTIONARY and z.has("id"):
				ids.append(str(z["id"]))
		if not ids.is_empty():
			zombie_ids = ids
	return r

func fetch_servers() -> Dictionary:
	return await Net.http(HTTPClient.METHOD_GET, "/api/v1/servers")
