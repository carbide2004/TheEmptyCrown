class_name ShowcaseFixtures
extends RefCounted
## Campaign-map fixtures for the automated showcase (docs/plans/gameplay_showcase_plan.md §5).
## No save files: every fixture is a fixed-seed start_new_campaign() followed by the scripted
## `setup` ops in data/showcase.json -> fixtures. Ops go through public CampaignWorld / CampaignParty /
## CampaignHero APIs wherever one exists; the few unavoidable direct writes are collected in the
## "Internal pokes" section below and commented.

const VALID_OPS: Array[String] = [
	"place_player", "clear_bandits_near_player", "spawn_bandit", "set_troops", "set_gold", "set_renown",
	"hire_companion", "assign_role", "set_hero_skill", "hero_xp", "set_hour",
	"faction_relation", "swear_vassal", "declare_war", "grant_fief", "found_kingdom", "ai_siege_march",
	"advance_hours",
]

var errors: Array[String] = []


## Builds the CampaignWorld for a fixture dictionary ({"seed", "faction", "company", "setup": [...]}).
## Returns null (and fills `errors`) when the base campaign cannot start; unknown/failed ops are
## recorded in `errors` but the world is still returned.
static func build(fixture: Dictionary, registry: DataRegistry = null, out_errors: Array[String] = []) -> CampaignWorld:
	var fx: ShowcaseFixtures = ShowcaseFixtures.new()
	var w: CampaignWorld = fx._build(fixture, registry)
	out_errors.append_array(fx.errors)
	return w


func _build(fixture: Dictionary, registry: DataRegistry) -> CampaignWorld:
	var w: CampaignWorld = CampaignWorld.new()
	var ok: bool = w.start_new_campaign(
		String(fixture.get("faction", "aurelia")),
		String(fixture.get("company", "穹下自由佣兵团")),
		int(fixture.get("seed", 420619)),
		registry
	)
	if not ok:
		errors.append("start_new_campaign failed")
		return null
	var log_size: int = w.event_log.size()
	for op_var in fixture.get("setup", []) as Array:
		var op: Dictionary = op_var as Dictionary
		var name: String = String(op.get("op", ""))
		if not _apply(w, name, op):
			errors.append("op %s failed: %s" % [name, str(op)])
	_truncate_event_log(w, log_size)
	# Fresh, idle start: no pending interactions left over from the setup.
	w.stop_player()
	w.pending_settlement_id = ""
	w.pending_encounter_bandit_id = ""
	return w


func _apply(w: CampaignWorld, op_name: String, op: Dictionary) -> bool:
	match op_name:
		"place_player":
			return _op_place_player(w, op)
		"clear_bandits_near_player":
			_op_clear_bandits(w, float(op.get("radius", 24.0)))
			return true
		"spawn_bandit":
			return _op_spawn_bandit(w, op) != null
		"set_troops":
			return _op_set_troops(w, op.get("troops", []) as Array)
		"set_gold":
			_set_party_gold(w.player, int(op.get("value", 0)))
			return true
		"set_renown":
			_set_party_renown(w.player, int(op.get("value", 0)))
			return true
		"hire_companion":
			return _op_hire_companion(w, String(op.get("hero_id", "")))
		"assign_role":
			return bool(w.assign_party_role(String(op.get("role", "")), String(op.get("hero_id", ""))).get("ok", false))
		"set_hero_skill":
			var h: CampaignHero = _hero(w, String(op.get("hero", "player")))
			if h == null:
				return false
			_set_hero_skill(h, String(op.get("skill", "")), int(op.get("level", 0)))
			return true
		"hero_xp":
			var hx: CampaignHero = _hero(w, String(op.get("hero", "player")))
			if hx == null:
				return false
			hx.add_xp(int(op.get("xp", 0)), w.hero_rules)
			return true
		"set_hour":
			_set_campaign_hour(w, float(op.get("hour", 8.0)))
			return true
		"faction_relation":
			var fid: String = String(op.get("faction", ""))
			w.change_faction_relation(fid, int(op.get("value", 0)) - w.get_faction_relation(fid))
			return w.get_faction_relation(fid) == int(op.get("value", 0))
		"swear_vassal":
			return bool(w.swear_vassal_oath(String(op.get("faction", ""))).get("ok", false))
		"declare_war":
			var aggressor: String = String(op.get("aggressor", ""))
			var defender: String = String(op.get("defender", ""))
			var why: String = String(op.get("why_zh", "边境争端"))
			if not w.diplomacy.declare_war(aggressor, defender, w.get_current_day(), why):
				return false
			w.announce_war(aggressor, defender, why)
			return true
		"grant_fief":
			# An enemy fort taken by the liege's realm and granted to the player (conquest hand-over path).
			var site: CampaignSettlement = w.get_settlement(String(op.get("settlement", "")))
			if site == null:
				return false
			return bool(w.transfer_settlement(site.id, w.diplomacy.player_liege, w.player.id, "grant").get("ok", false))
		"found_kingdom":
			return bool(w.crown.found(w, String(op.get("name_zh", "")), Color(String(op.get("color", "#3F8587")))).get("ok", false))
		"ai_siege_march":
			return _op_ai_siege_march(w, op)
		"advance_hours":
			_op_advance_hours(w, float(op.get("hours", 1.0)))
			return true
	return false


static func _hero(w: CampaignWorld, ref: String) -> CampaignHero:
	if ref == "player":
		return w.player.get_player_hero()
	return w.player.get_hero(ref)


## Puts the warband between two settlements (`between` + `t`), or next to one (`at` + `offset`).
func _op_place_player(w: CampaignWorld, op: Dictionary) -> bool:
	var pos: Vector2
	if op.has("between"):
		var pair: Array = op.get("between", []) as Array
		var a: CampaignSettlement = w.get_settlement(String(pair[0])) if pair.size() == 2 else null
		var b: CampaignSettlement = w.get_settlement(String(pair[1])) if pair.size() == 2 else null
		if a == null or b == null:
			return false
		pos = a.pos.lerp(b.pos, float(op.get("t", 0.5)))
	else:
		var s: CampaignSettlement = w.get_settlement(String(op.get("at", "")))
		if s == null:
			return false
		var off: Array = op.get("offset", [0.0, 0.0]) as Array
		pos = s.pos + Vector2(float(off[0]), float(off[1]))
	_set_party_position(w.player, w.terrain.clamp_to_passable(pos))
	return true


## Removes roaming bandits around the player so scripted shots are not hijacked by random ambushes.
func _op_clear_bandits(w: CampaignWorld, radius: float) -> void:
	for i in range(w.bandits.size() - 1, -1, -1):
		var b: CampaignParty = w.bandits[i]
		if b.pos.distance_to(w.player.pos) <= radius and not b.is_in_overworld_battle():
			_remove_bandit(w, b.id)


## Spawns a small named bandit band at a fixed offset from the player (deterministic id for shots).
func _op_spawn_bandit(w: CampaignWorld, op: Dictionary) -> CampaignParty:
	var off: Array = op.get("offset", [10.0, 0.0]) as Array
	var spot: Vector2 = w.terrain.clamp_to_passable(w.player.pos + Vector2(float(off[0]), float(off[1])))
	if not w.terrain.is_passable(spot.x, spot.y) or w.terrain.find_path(w.player.pos, spot).is_empty():
		return null
	var b: CampaignParty = CampaignParty.new()
	b.id = String(op.get("id", "showcase_bandit"))
	b.name_zh = String(op.get("name_zh", "流寇劫匪"))
	b.kind = "bandit"
	b.template_id = String(op.get("template", "looters"))
	b.faction_id = String(op.get("region_faction", w.player.faction_id))
	b.color_hex = String(op.get("color_hex", "#7D6B5D"))
	b.ai_tier = 1
	for t_var in op.get("troops", []) as Array:
		var t: Dictionary = t_var as Dictionary
		var uid: String = String(t.get("unit_id", ""))
		if not w.registry.has_unit(uid):
			return null
		b.add_troops(uid, int(t.get("count", 1)))
	if b.get_total_troops() <= 0:
		return null
	b.pos = spot
	b.home_pos = spot
	b.target_pos = spot
	b.patrol_radius = float(op.get("patrol_radius", 5.0))
	b.ai_state = "patrol"
	b.ai_rethink_timer = 6.0
	# Optional head start: a band on encounter cooldown keeps patrolling instead of fleeing the player
	# (an ordered intercept still catches it, see CampaignNpcSim bandit encounter check).
	b.encounter_cooldown = float(op.get("unaware_hours", 0.0))
	_add_bandit(w, b)
	return b


## A war-AI siege operation, set up through the same calls CampaignWarAI.daily_tick makes: the first
## `lords` active lords of `faction` gather around `from` (offset from the target, spread in a row),
## start the march on `target` (CampaignSieges.start_ai_march) and form an army (create_ai_army).
func _op_ai_siege_march(w: CampaignWorld, op: Dictionary) -> bool:
	var fort: CampaignSettlement = w.get_settlement(String(op.get("target", "")))
	var faction: String = String(op.get("faction", ""))
	if fort == null:
		return false
	var off: Array = op.get("from", [30.0, 0.0]) as Array
	var gather: Vector2 = fort.pos + Vector2(float(off[0]), float(off[1]))
	var ids: Array[String] = []
	for lord in w.lords:
		if ids.size() >= int(op.get("lords", 3)):
			break
		if lord.faction_id != faction or not lord.is_active_on_map() or lord.is_in_overworld_battle():
			continue
		var slot: Vector2 = gather + Vector2(0.0, (float(ids.size()) - 1.0) * 3.5)
		_set_party_position(lord, w.terrain.clamp_to_passable(slot))
		lord.rest_timer_hours = 0.0
		ids.append(lord.id)
	if ids.is_empty():
		return false
	var siege: Dictionary = w.sieges.start_ai_march(w, fort.id, ids)
	if siege.is_empty():
		return false
	w.armies.create_ai_army(w, ids, String(siege["id"]))
	return true


## Runs the world clock forward (camping, so the player stays put) in real-step increments.
func _op_advance_hours(w: CampaignWorld, hours: float) -> void:
	var prev_speed: float = w.time_speed
	w.time_speed = 1.0
	w.set_waiting_in_camp(true)
	var dt: float = 0.1
	var steps: int = ceili(hours / (CampaignWorld.HOURS_PER_REAL_SECOND * dt))
	for i in range(steps):
		w.step(dt)
	w.set_waiting_in_camp(false)
	w.time_speed = prev_speed


func _op_set_troops(w: CampaignWorld, troops: Array) -> bool:
	_clear_party_troops(w.player)
	for t_var in troops:
		var t: Dictionary = t_var as Dictionary
		var uid: String = String(t.get("unit_id", ""))
		if not w.registry.has_unit(uid):
			return false
		w.player.add_troops(uid, int(t.get("count", 1)), 0, int(t.get("xp", 0)))
	w.player.battle_groups_pref = w.player.build_default_battle_groups(w.registry, w.get_max_battle_squads())
	return w.player.get_total_troops() > 0


## Hires a tavern companion wherever the world placed them (the fee is refunded by a later set_gold).
func _op_hire_companion(w: CampaignWorld, hero_id: String) -> bool:
	for s in w.settlements:
		if s.kind != "town":
			continue
		for h in s.tavern_companions:
			if h.id == hero_id:
				_set_party_gold(w.player, maxi(w.player.gold, h.hire_cost))
				return bool(w.hire_tavern_companion(s.id, hero_id).get("ok", false))
	return false


# =========================================================================
# Internal pokes (no public setter exists; showcase fixtures only)
# =========================================================================

## Teleport: CampaignWorld only moves the player through order_* pathing.
static func _set_party_position(p: CampaignParty, pos: Vector2) -> void:
	p.pos = pos
	p.target_pos = pos
	p.home_pos = pos
	p.nav_path.clear()
	p.is_moving = false


static func _set_party_gold(p: CampaignParty, gold: int) -> void:
	p.gold = maxi(0, gold)


static func _set_party_renown(p: CampaignParty, renown: int) -> void:
	p.renown = maxi(0, renown)


static func _clear_party_troops(p: CampaignParty) -> void:
	p.troops.clear()


## Skill levels normally only grow through learn-by-doing XP (CampaignHero.add_skill_xp).
static func _set_hero_skill(h: CampaignHero, skill_id: String, level: int) -> void:
	if SkillSystem.SKILL_IDS.has(skill_id):
		h.skills[skill_id] = clampi(level, 0, 100)


## Campaign clock (hour of day 0..24 on day 1) for lighting; daily ticks are not replayed.
static func _set_campaign_hour(w: CampaignWorld, hour: float) -> void:
	w.campaign_hours = clampf(hour, 0.0, 23.9)


## Mirrors CampaignKingdomOps.spawn_quest_bandits' registration of a scripted bandit party.
static func _add_bandit(w: CampaignWorld, b: CampaignParty) -> void:
	w.bandits.append(b)
	w.bandit_by_id[b.id] = b


## Setup ops (e.g. hiring companions in far-away taverns) must not leave entries in the map event log.
static func _truncate_event_log(w: CampaignWorld, keep: int) -> void:
	if w.event_log.size() > keep:
		w.event_log.resize(keep)


static func _remove_bandit(w: CampaignWorld, bandit_id: String) -> void:
	w.npc_sim._remove_bandit_by_id(w, bandit_id)
