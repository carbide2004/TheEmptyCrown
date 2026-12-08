class_name ShowcaseBattlePrep
extends RefCounted
## Builds a deterministic, pre-rolled BattleWorld for a showcase battle fixture (data/showcase.json -> fixtures).
## Ported from the legacy 3D prologue's CutPreparation: build BattleSetup -> BattleWorld, issue the scripted
## orders that fall inside the pre-roll window, step the simulation, then bake the CPU-side terrain mesh.
## Pure data + sim: no scene nodes are touched, so it also runs under --headless tests.
##
## Shot actions use shot-local time `t`. Actions with t < 0 are issued during the pre-roll
## (at pre-roll clock prewarm + t), actions with t >= 0 are left in `pending` for the director.

const VALID_OPS: Array[String] = ["order", "skill"]
const VALID_SKILLS: Array[String] = ["charge", "hold"]
const VALID_CMDS: Array[String] = ["charge", "attack", "move", "hold", "formation"]
const VALID_MODES: Array[String] = ["field", "siege", "village"]

var fixture_id: String = ""
var setup: BattleSetup
var world: BattleWorld
var terrain_bake: TerrainMeshView.TerrainBake
var pending: Array[Dictionary] = []
var prewarm_seconds: float = 0.0


## Field fixtures place every squad at its scripted x/z. Siege and village fixtures ("mode": "siege" |
## "village" + "template" from data/battle_templates.json) go through the real campaign deployer
## (BattleSetup.create_campaign_battle), so squads land on the template's ladders/walls/streets; their
## x/z are ignored. team0 attacks in both modes. "team0_ai" > 0 hands team 0 to the tactical AI.
static func build_setup(fixture: Dictionary, registry: DataRegistry = null) -> BattleSetup:
	var seed_v: int = int(fixture.get("seed", 61200))
	var mode: String = String(fixture.get("mode", "field"))
	var params: BattleSceneParams = BattleSceneParams.create_field_default(seed_v)
	if mode == "siege":
		params = BattleSceneParams.create_siege_default(seed_v)
	params.seed = seed_v
	params.biome = String(fixture.get("biome", "temperate"))
	params.ruggedness = float(fixture.get("ruggedness", params.ruggedness))
	params.forest_density = float(fixture.get("forest", params.forest_density))
	params.has_river = bool(fixture.get("river", false))
	params.team0_ai_tier = int(fixture.get("team0_ai", 0))
	params.team1_ai_tier = clampi(int(fixture.get("team1_ai", 0)), 1, 5)
	var factions: Array = fixture.get("factions", ["aurelia", "greystone"]) as Array
	if mode == "siege" or mode == "village":
		params.battle_mode = mode
		params.battle_template_id = String(fixture.get("template", ""))
		params.village_attacker_team = 0
		var reg: DataRegistry = registry
		if reg == null:
			reg = DataRegistry.new()
			reg.load_all()
		var g0: Array[Dictionary] = []
		var g1: Array[Dictionary] = []
		for s_var in fixture.get("squads", []) as Array:
			var s: Dictionary = s_var as Dictionary
			var entry: Dictionary = {
				"unit_id": String(s.get("unit", "")),
				"count": int(s.get("count", 16)),
				"is_commander": bool(s.get("cmd", false)),
				"formation_id": String(s.get("formation", "")),
			}
			if int(s.get("team", 0)) == 0:
				g0.append(entry)
			else:
				g1.append(entry)
		var setup_t: BattleSetup = BattleSetup.create_campaign_battle(reg, params, String(factions[0]), g0,
			String(factions[1]), g1, true)
		setup_t.battle_size_limit = maxi(setup_t.battle_size_limit, _fixture_headcount(fixture))
		return setup_t
	var setup_v: BattleSetup = BattleSetup.new()
	setup_v.terrain_seed = seed_v
	setup_v.scene_params = params
	setup_v.team_factions = {0: String(factions[0]), 1: String(factions[1])}
	for s_var in fixture.get("squads", []) as Array:
		var s: Dictionary = s_var as Dictionary
		var facing: Vector2 = Vector2(float(s.get("fx", 0.0)), float(s.get("fz", -1.0))).normalized()
		setup_v.add_squad(int(s.get("team", 0)), String(s.get("unit", "")), int(s.get("count", 16)),
			Vector2(float(s.get("x", 0.0)), float(s.get("z", 0.0))), facing,
			bool(s.get("cmd", false)), String(s.get("formation", "")))
	setup_v.battle_size_limit = maxi(setup_v.battle_size_limit, _fixture_headcount(fixture))
	return setup_v


static func _fixture_headcount(fixture: Dictionary) -> int:
	var total: int = 0
	for s_var in fixture.get("squads", []) as Array:
		total += int((s_var as Dictionary).get("count", 16))
	return total


## Builds the world, issues pre-roll orders and steps `prewarm` seconds. Returns null on failure.
static func prepare(p_fixture_id: String, fixture: Dictionary, actions: Array, prewarm: float,
		registry: DataRegistry, bake_terrain: bool = true) -> ShowcaseBattlePrep:
	var prep: ShowcaseBattlePrep = ShowcaseBattlePrep.new()
	prep.fixture_id = p_fixture_id
	prep.prewarm_seconds = maxf(0.0, prewarm)
	prep.setup = build_setup(fixture, registry)
	prep.world = BattleWorld.new()
	var team1_ai: bool = int(fixture.get("team1_ai", 0)) > 0
	if not prep.world.initialize(prep.setup, registry, team1_ai):
		push_error("ShowcaseBattlePrep: BattleWorld failed to initialize for fixture '%s'." % p_fixture_id)
		return null
	# Keep simulating after one side breaks so routers keep fleeing and winners keep pursuing on camera.
	prep.world.hold_battle_end = true

	var sorted: Array[Dictionary] = []
	for a_var in actions:
		if a_var is Dictionary:
			sorted.append((a_var as Dictionary).duplicate(true))
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("t", 0.0)) < float(b.get("t", 0.0)))

	# Pre-roll: shot time runs from -prewarm up to 0.
	var steps: int = int(round(prep.prewarm_seconds / BattleView.FIXED_SIM_DT))
	var pre_pending: Array[Dictionary] = sorted
	pre_pending = _issue_until(prep.world, pre_pending, -prep.prewarm_seconds)
	for i in range(steps):
		var now: float = -prep.prewarm_seconds + float(i) * BattleView.FIXED_SIM_DT
		pre_pending = _issue_until(prep.world, pre_pending, now)
		prep.world.step(BattleView.FIXED_SIM_DT)
		prep.world.clear_visual_events()
		if prep.world.battle_over:
			break
	prep.pending = _issue_until(prep.world, pre_pending, -0.0001)
	if bake_terrain:
		prep.terrain_bake = TerrainMeshView.bake_terrain(prep.world.terrain)
	return prep


## Issues every pending action whose `t` is due at shot time `now`; keeps the rest.
func issue_due(now: float) -> void:
	if world == null or pending.is_empty():
		return
	pending = _issue_until(world, pending, now)


static func _issue_until(w: BattleWorld, queue: Array[Dictionary], now: float) -> Array[Dictionary]:
	var keep: Array[Dictionary] = []
	for a in queue:
		if float(a.get("t", 0.0)) > now:
			keep.append(a)
			continue
		apply_action(w, a)
	return keep


static func apply_action(w: BattleWorld, a: Dictionary) -> bool:
	var op: String = String(a.get("op", "order"))
	if op == "skill":
		# Commander skill (same entry point as the HUD buttons): {team, skill: charge|hold}
		return w.trigger_commander_skill(int(a.get("team", 0)), String(a.get("skill", "charge")))
	if op != "order":
		return false
	var cmd: String = String(a.get("cmd", "attack"))
	var refs: Array = a.get("squads", []) as Array
	if a.has("squad"):
		refs = [a.get("squad")]
	var ok: bool = false
	for r_var in refs:
		var sq: SquadSim = resolve_squad(w, String(r_var))
		if sq == null or sq.get_fighting_count() == 0:
			continue
		match cmd:
			"charge", "attack":
				var target: SquadSim = resolve_squad(w, String(a.get("target", "")))
				if target == null:
					target = _nearest_enemy(w, sq)
				if target != null:
					sq.issue_attack(target.id, cmd == "charge", bool(a.get("pursue", false)))
					ok = true
			"move":
				var p: Array = a.get("pos", [0.0, 0.0]) as Array
				var f: Array = a.get("facing", [0.0, 0.0]) as Array
				var facing: Vector2 = Vector2(float(f[0]), float(f[1])) if f.size() >= 2 else Vector2.ZERO
				sq.issue_move(Vector2(float(p[0]), float(p[1])), facing, int(a.get("columns", -1)))
				ok = true
			"hold":
				sq.issue_hold()
				ok = true
			"formation":
				var fid: String = String(a.get("formation", "line"))
				var fdef: Dictionary = w.registry.get_formation(fid)
				if not fdef.is_empty():
					sq.set_formation(fid, fdef)
					ok = true
	return ok


## Resolves "team0:squad:N" / "team1:squad:N" (N-th squad of that team in spawn order).
static func resolve_squad(w: BattleWorld, ref: String) -> SquadSim:
	var parts: PackedStringArray = ref.split(":")
	if parts.size() != 3 or parts[1] != "squad" or not parts[0].begins_with("team"):
		return null
	var team: int = int(parts[0].substr(4))
	var idx: int = int(parts[2])
	var n: int = 0
	for sq in w.squads:
		if sq.team != team:
			continue
		if n == idx:
			return sq
		n += 1
	return null


static func is_valid_squad_ref(ref: String) -> bool:
	var parts: PackedStringArray = ref.split(":")
	return parts.size() == 3 and (parts[0] == "team0" or parts[0] == "team1") and parts[1] == "squad" and parts[2].is_valid_int()


static func _nearest_enemy(w: BattleWorld, sq: SquadSim) -> SquadSim:
	var best: SquadSim = null
	var best_d: float = INF
	for o in w.squads:
		if o.team == sq.team or o.get_fighting_count() == 0:
			continue
		var d: float = o.get_centroid().distance_squared_to(sq.get_centroid())
		if d < best_d:
			best_d = d
			best = o
	return best
