class_name OverworldBattle
extends RefCounted
## Pure headless-safe state for an active overworld AI-vs-AI battle (v0.10.1).
## Side A represents the Order/Friendly/Neutral force (Kingdom Lords and/or Caravans).
## Side B represents the Hostile force (Roaming Bandits / Bandit Bosses).
## Ticks round-by-round in the background while giving the player a real window to march in and intervene.

var id: String = ""
var pos: Vector2 = Vector2.ZERO
var side_a_ids: Array[String] = [] # Order side (Lords / Caravans)
var side_b_ids: Array[String] = [] # Hostile side (Bandits)
var started_hour: float = 0.0
var elapsed_hours: float = 0.0
var round_accum: float = 0.0
var rounds_fought: int = 0
var max_rounds: int = 8
var side_a_initial_troops: int = 0
var side_b_initial_troops: int = 0
var side_a_casualties: int = 0
var side_b_casualties: int = 0
var label_zh: String = ""


func has_party(party_id: String) -> bool:
	return side_a_ids.has(party_id) or side_b_ids.has(party_id)


func get_side_of(party_id: String) -> String:
	if side_a_ids.has(party_id):
		return "a"
	if side_b_ids.has(party_id):
		return "b"
	return ""


func add_party(party_id: String, side: String) -> void:
	if party_id.is_empty():
		return
	if side == "a":
		if not side_a_ids.has(party_id):
			side_a_ids.append(party_id)
	elif side == "b":
		if not side_b_ids.has(party_id):
			side_b_ids.append(party_id)


func to_dict() -> Dictionary:
	return {
		"id": id,
		"pos": [pos.x, pos.y],
		"side_a_ids": side_a_ids.duplicate(),
		"side_b_ids": side_b_ids.duplicate(),
		"started_hour": started_hour,
		"elapsed_hours": elapsed_hours,
		"round_accum": round_accum,
		"rounds_fought": rounds_fought,
		"max_rounds": max_rounds,
		"side_a_initial_troops": side_a_initial_troops,
		"side_b_initial_troops": side_b_initial_troops,
		"side_a_casualties": side_a_casualties,
		"side_b_casualties": side_b_casualties,
		"label_zh": label_zh,
	}


static func from_dict(d: Dictionary) -> OverworldBattle:
	var ob: OverworldBattle = OverworldBattle.new()
	ob.id = String(d.get("id", ""))
	var p_arr: Array = d.get("pos", [0.0, 0.0]) as Array
	if p_arr.size() >= 2:
		ob.pos = Vector2(float(p_arr[0]), float(p_arr[1]))
	ob.side_a_ids.clear()
	for a_var in (d.get("side_a_ids", []) as Array):
		var aid: String = String(a_var)
		if not aid.is_empty():
			ob.side_a_ids.append(aid)
	ob.side_b_ids.clear()
	for b_var in (d.get("side_b_ids", []) as Array):
		var bid: String = String(b_var)
		if not bid.is_empty():
			ob.side_b_ids.append(bid)
	ob.started_hour = float(d.get("started_hour", 0.0))
	ob.elapsed_hours = float(d.get("elapsed_hours", 0.0))
	ob.round_accum = float(d.get("round_accum", 0.0))
	ob.rounds_fought = int(d.get("rounds_fought", 0))
	ob.max_rounds = maxi(1, int(d.get("max_rounds", 8)))
	ob.side_a_initial_troops = int(d.get("side_a_initial_troops", 0))
	ob.side_b_initial_troops = int(d.get("side_b_initial_troops", 0))
	ob.side_a_casualties = int(d.get("side_a_casualties", 0))
	ob.side_b_casualties = int(d.get("side_b_casualties", 0))
	ob.label_zh = String(d.get("label_zh", ""))
	return ob
