class_name TutorialBattleScenario
extends RefCounted
## Pure simulation rules for the existing staged tutorial battle.
## The caller advances tutorial steps; rendering reacts to squad_spawned.

signal squad_spawned(squad: SquadSim)

const ORDER_REFRESH_SEC: float = 1.0

var _world: BattleWorld = null
var _cfg: Dictionary = {}
var _staged: bool = false
var _done_fired: Dictionary = {}
var _spawned_steps: Dictionary = {}
var _named_squads: Dictionary = {}
var _scripted_orders: Dictionary = {}
var _released: bool = false
var _order_timer: float = 0.0


func begin(world: BattleWorld, config: Dictionary, staged: bool) -> void:
	_world = world
	_cfg = config
	_staged = staged
	_done_fired.clear()
	_spawned_steps.clear()
	_named_squads.clear()
	_scripted_orders.clear()
	_released = false
	_order_timer = 0.0
	if _staged and _world != null:
		_world.hold_battle_end = true
		_world.enable_ai_for_team(1, false)


func advance_to_step(idx: int) -> void:
	if not _staged or _world == null:
		return
	var steps: Array[Dictionary] = TutorialState.get_battle_steps()
	# Catch up skipped/completed stages before entering the current one.
	for i in range(mini(idx, steps.size())):
		var sid: String = String(steps[i].get("id", ""))
		_do_spawns(sid)
		complete_step(sid)
		if bool(_step_cfg(sid).get("release_enemy_ai", false)):
			_release_enemy()
	if idx >= 0 and idx < steps.size():
		var sid: String = String(steps[idx].get("id", ""))
		_do_spawns(sid)
		if bool(_step_cfg(sid).get("release_enemy_ai", false)):
			_release_enemy()


func close() -> void:
	if _staged and not _released:
		advance_to_step(TutorialState.get_battle_steps().size())
		_release_enemy()


func get_named_squad(name: String) -> SquadSim:
	return _world.get_squad(int(_named_squads.get(name, -1))) if _world != null else null


func _step_cfg(step_id: String) -> Dictionary:
	return (_cfg.get("steps", {}) as Dictionary).get(step_id, {}) as Dictionary


func complete_step(sid: String) -> void:
	if _done_fired.has(sid):
		return
	_done_fired[sid] = true
	if not _staged:
		return
	for o_var in _step_cfg(sid).get("on_leave_or_done", []) as Array:
		var o: Dictionary = o_var as Dictionary
		var sq_id: int = int(_named_squads.get(String(o.get("squad", "")), -1))
		if sq_id < 0:
			continue
		_scripted_orders[sq_id] = {"order": String(o.get("order", "hold")), "role": String(o.get("role", ""))}
		_apply_scripted_order(sq_id)


func _do_spawns(sid: String) -> void:
	if not _staged or _spawned_steps.has(sid):
		return
	_spawned_steps[sid] = true
	for sp_var in _step_cfg(sid).get("spawn", []) as Array:
		var sp: Dictionary = sp_var as Dictionary
		var pa: Array = sp.get("pos", [0.0, -40.0]) as Array
		var pos: Vector2 = Vector2(float(pa[0]), float(pa[1]))
		var sq: SquadSim = _world.spawn_squad({
			"team": 1,
			"unit_id": String(sp.get("unit_id", "")),
			"count": int(sp.get("count", 10)),
			"start_pos": pos,
			"facing": (Vector2(0.0, 30.0) - pos).normalized(),
			"formation_id": String(sp.get("formation", "")),
		})
		if sq == null:
			continue
		squad_spawned.emit(sq)
		_named_squads[String(sp.get("id", str(sq.id)))] = sq.id
		_scripted_orders[sq.id] = {"order": String(sp.get("order", "hold")), "role": String(sp.get("role", ""))}
		_apply_scripted_order(sq.id)


func _release_enemy() -> void:
	if not _staged or _released or _world == null:
		return
	_released = true
	_scripted_orders.clear()
	_world.hold_battle_end = false
	_world.enable_ai_for_team(1, true, int(_cfg.get("enemy_ai_tier", 1)))


func step(delta: float) -> void:
	if _world == null or _scripted_orders.is_empty():
		return
	_order_timer -= delta
	if _order_timer > 0.0:
		return
	_order_timer = ORDER_REFRESH_SEC
	for sq_id in _scripted_orders.keys():
		var sq: SquadSim = _world.get_squad(int(sq_id))
		if sq == null or sq.get_fighting_count() <= 0 or sq.order == SquadSim.Order.ROUTING:
			continue
		var tgt: SquadSim = _world.get_squad(sq.target_squad_id) if sq.target_squad_id > 0 else null
		var target_gone: bool = tgt == null or tgt.get_fighting_count() <= 0 or tgt.order == SquadSim.Order.ROUTING
		var attacking: bool = sq.order == SquadSim.Order.ATTACK_SQUAD or sq.order == SquadSim.Order.CHARGE
		var mode: String = String((_scripted_orders[sq_id] as Dictionary).get("order", "hold"))
		if mode != "hold" and (not attacking or target_gone):
			_apply_scripted_order(int(sq_id))


func _apply_scripted_order(sq_id: int) -> void:
	if _world == null:
		return
	var sq: SquadSim = _world.get_squad(sq_id)
	if sq == null or sq.get_fighting_count() <= 0:
		return
	var o: Dictionary = _scripted_orders.get(sq_id, {}) as Dictionary
	var mode: String = String(o.get("order", "hold"))
	if mode == "hold":
		sq.issue_move(sq.get_centroid(), sq.target_facing)
		return
	var tgt: SquadSim = _find_player_squad(String(o.get("role", "")), sq.get_centroid())
	if tgt != null:
		sq.issue_attack(tgt.id, mode == "charge_role")


func _find_player_squad(role: String, near: Vector2) -> SquadSim:
	if _world == null:
		return null
	var best: SquadSim = null
	var best_d: float = INF
	for pass_i in range(2):
		for sq in _world.squads:
			if sq.team != 0 or sq.get_fighting_count() <= 0 or sq.order == SquadSim.Order.ROUTING:
				continue
			if pass_i == 0 and String(sq.unit_def.get("role", "")) != role:
				continue
			var d: float = sq.get_centroid().distance_to(near)
			if d < best_d:
				best_d = d
				best = sq
		if best != null:
			return best
	return null
