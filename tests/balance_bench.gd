extends SceneTree
## Headless balance benchmark (shardable). Both sides use the same AI tier unless stated.
## Modes:
##   --mode=mono     For every unit of every faction: an army made of ONLY that unit, sized to the same
##                   total wage as the faction's default mixed army, vs that mixed army.
##                   Prints MONO,<faction>,<unit>,<role>,<tier>,<mono_men>,<mono_wage>,<mix_wage>,<terrain>,<seed>,<mono_team>,<winner>,<mono_fight>,<mix_fight>,<time>
##   --mode=faction  Default faction rosters, scaled to an equal total wage, against each other (both sides).
##                   Prints FAC,<fa>,<fb>,<wage_a>,<wage_b>,<terrain>,<seed>,<a_team>,<winner>,<a_fight>,<b_fight>,<time>
##   --mode=siege    Same-faction siege assaults. The attacker (team 0) keeps its default siege roster; the
##                   defender's squads are shrunk so attacker_wage / defender_wage ~= each --ratios value.
##                   Timeouts count as a defender win. Prints SIEGE,<faction>,<ratio_target>,<att_wage>,<def_wage>,<seed>,<winner>,<att_fight>,<def_fight>,<time>
##   --mode=random   Random 6-squad rosters (equal wage budget per side) for AI ladder robustness, --pairs=5v3,...
##                   Prints RAND,<hi>,<lo>,<fa>,<fb>,<seed>,<hi_team>,<winner>,<hi_fight>,<lo_fight>,<time>,<roster_tags>
## Common: --tier=5 --seeds=2 --shard=0 --nshards=1 [--faction=aurelia] [--roles=archer,crossbowman]
## Run several shards as parallel processes and aggregate.

const SIM_DT: float = 1.0 / 30.0
const MAX_SEC: float = 150.0
const SIEGE_MAX_SEC: float = 300.0
const FACTIONS: Array[String] = ["aurelia", "greystone", "valgard", "frostmarch", "ashland", "solari"]
const TERRAINS: Array[String] = ["steppe", "temperate"]
const SEED_POOL: Array[int] = [7101, 8202, 9303, 1404, 5505, 6606, 3707, 2808]
const MAX_SQUADS: int = 6
const MIN_COUNT: int = 4
const MAX_COUNT: int = 40
const FACTION_BUDGET: int = 2800 # --mode=faction scales every default roster to this total wage

var _reg: DataRegistry
var _idx: int = 0
var _shard: int = 0
var _nshards: int = 1
var _roles: PackedStringArray = PackedStringArray()
var _mono_price: float = 1.0 # experiment: pretend the mono unit's wage is this many times higher


func _init() -> void:
	var args: Dictionary = {}
	for a in OS.get_cmdline_user_args():
		var s: String = String(a)
		if s.begins_with("--"):
			s = s.substr(2)
			var eq: int = s.find("=")
			if eq < 0:
				args[s] = "1"
			else:
				args[s.substr(0, eq)] = s.substr(eq + 1)
	_reg = DataRegistry.new()
	if not _reg.load_all():
		printerr("[FATAL] DataRegistry failed to load")
		quit(1)
		return
	_shard = int(args.get("shard", "0"))
	_nshards = maxi(1, int(args.get("nshards", "1")))
	var tier: int = int(args.get("tier", "5"))
	var n_seeds: int = clampi(int(args.get("seeds", "2")), 1, SEED_POOL.size())
	var only_f: String = String(args.get("faction", ""))
	var mode: String = String(args.get("mode", "mono"))
	_roles = String(args.get("roles", "")).split(",", false)
	_mono_price = float(args.get("mono_price", "1.0"))
	match mode:
		"mono":
			_mode_mono(tier, n_seeds, only_f)
		"faction":
			_mode_faction(tier, n_seeds)
		"siege":
			var ratios: Array[float] = []
			for tok in String(args.get("ratios", "1,1.5,2,3,4")).split(",", false):
				ratios.append(float(tok))
			_mode_siege(tier, n_seeds, ratios, only_f)
		"random":
			var pairs: Array[Vector2i] = []
			for tok in String(args.get("pairs", "5v3")).split(",", false):
				var parts: PackedStringArray = tok.split("v")
				if parts.size() == 2:
					pairs.append(Vector2i(int(parts[0]), int(parts[1])))
			_mode_random(pairs, int(args.get("battles", "96")))
	quit(0)


func _mine() -> bool:
	var m: bool = (_idx % _nshards) == _shard
	_idx += 1
	return m


# ---------------------------------------------------------------------------

static func roster_wage(reg: DataRegistry, roster: Array[Dictionary]) -> int:
	var w: int = 0
	for e in roster:
		w += int(reg.get_unit(String(e["unit_id"])).get("wage", 0)) * int(e["count"])
	return w


static func scale_to_wage(reg: DataRegistry, roster: Array[Dictionary], budget: int) -> Array[Dictionary]:
	## Same squads, counts scaled so the army's total wage ~= budget (equal-cost comparisons).
	var k: float = float(budget) / maxf(1.0, float(roster_wage(reg, roster)))
	var out: Array[Dictionary] = []
	for e in roster:
		out.append({"unit_id": e["unit_id"], "count": clampi(int(round(float(e["count"]) * k)), MIN_COUNT, MAX_COUNT), "is_commander": e["is_commander"]})
	return out


static func mono_roster(udef: Dictionary, budget: int) -> Array[Dictionary]:
	## Up to 6 squads of a single unit type whose total wage is as close to `budget` as the squad caps allow.
	var wage: int = maxi(1, int(udef.get("wage", 1)))
	var men: int = clampi(int(round(float(budget) / float(wage))), MIN_COUNT, MAX_SQUADS * MAX_COUNT)
	var base_size: int = int(udef.get("default_squad_size", 18))
	var n_sq: int = clampi(int(round(float(men) / float(base_size))), 1, MAX_SQUADS)
	while n_sq < MAX_SQUADS and float(men) / float(n_sq) > float(MAX_COUNT):
		n_sq += 1
	var out: Array[Dictionary] = []
	var left: int = men
	for i in range(n_sq):
		var c: int = clampi(int(round(float(left) / float(n_sq - i))), MIN_COUNT, MAX_COUNT)
		left -= c
		out.append({"unit_id": String(udef["id"]), "count": c, "is_commander": i == 0})
	return out


func _params(terr: String, sd: int, t0: int, t1: int) -> BattleSceneParams:
	var p: BattleSceneParams = BattleSceneParams.create_field_default(sd)
	if terr == "steppe":
		p.biome = "steppe"
		p.ruggedness = 0.05
		p.forest_density = 0.15
	p.team0_ai_tier = t0
	p.team1_ai_tier = t1
	return p


func _fight(p: BattleSceneParams, f0: String, r0: Array[Dictionary], f1: String, r1: Array[Dictionary]) -> BattleWorld:
	var setup: BattleSetup = BattleSetup.create_custom_battle(_reg, p, f0, r0, f1, r1)
	var w: BattleWorld = BattleWorld.new()
	w.initialize(setup, _reg, true)
	for _i in range(int(MAX_SEC / SIM_DT)):
		w.step(SIM_DT)
		w.clear_visual_events()
		if w.battle_over:
			break
	return w


# ---------------------------------------------------------------------------

func _mode_mono(tier: int, n_seeds: int, only_f: String) -> void:
	for f in FACTIONS:
		if only_f != "" and f != only_f:
			continue
		var mix: Array[Dictionary] = BattleSetup.create_default_faction_roster(_reg, f, false)
		var mix_w: int = roster_wage(_reg, mix)
		for udef in _reg.get_units_by_faction(f):
			if not _roles.is_empty() and not _roles.has(String(udef.get("role", ""))):
				continue
			var mono: Array[Dictionary] = mono_roster(udef, int(round(float(mix_w) / _mono_price)))
			var mono_men: int = 0
			for e in mono:
				mono_men += int(e["count"])
			var mono_w: int = roster_wage(_reg, mono)
			for terr in TERRAINS:
				for si in range(n_seeds):
					for mono_team in [0, 1]:
						if not _mine():
							continue
						var sd: int = SEED_POOL[si]
						var p: BattleSceneParams = _params(terr, sd, tier, tier)
						var w: BattleWorld
						if mono_team == 0:
							w = _fight(p, f, mono, f, mix)
						else:
							w = _fight(p, f, mix, f, mono)
						print("MONO,%s,%s,%s,%d,%d,%d,%d,%s,%d,%d,%d,%d,%d,%.1f" % [
							f, String(udef["id"]), String(udef.get("role", "")), int(udef.get("tier", 0)),
							mono_men, mono_w, mix_w, terr, sd, mono_team, w.winner_team,
							w.get_team_fighting_count(mono_team), w.get_team_fighting_count(1 - mono_team), w.elapsed_time,
						])


func _mode_faction(tier: int, n_seeds: int) -> void:
	for fa in FACTIONS:
		for fb in FACTIONS:
			if fa >= fb:
				continue
			var ra: Array[Dictionary] = scale_to_wage(_reg, BattleSetup.create_default_faction_roster(_reg, fa, false), FACTION_BUDGET)
			var rb: Array[Dictionary] = scale_to_wage(_reg, BattleSetup.create_default_faction_roster(_reg, fb, false), FACTION_BUDGET)
			for terr in TERRAINS:
				for si in range(n_seeds):
					for a_team in [0, 1]:
						if not _mine():
							continue
						var sd: int = SEED_POOL[si]
						var p: BattleSceneParams = _params(terr, sd, tier, tier)
						var w: BattleWorld = _fight(p, fa, ra, fb, rb) if a_team == 0 else _fight(p, fb, rb, fa, ra)
						print("FAC,%s,%s,%d,%d,%s,%d,%d,%d,%d,%d,%.1f" % [
							fa, fb, roster_wage(_reg, ra), roster_wage(_reg, rb), terr, sd, a_team, w.winner_team,
							w.get_team_fighting_count(a_team), w.get_team_fighting_count(1 - a_team), w.elapsed_time,
						])


static func random_roster(reg: DataRegistry, f: String, budget: int, rng: RandomNumberGenerator) -> Array[Dictionary]:
	## Random 3-6 squads from the faction pool (skewed toward odd mixes: e.g. many horses, no pikes),
	## scaled to `budget` total wage.
	var pool: Array[Dictionary] = reg.get_units_by_faction(f)
	var n_sq: int = rng.randi_range(3, MAX_SQUADS)
	var picks: Array[Dictionary] = []
	for _i in range(n_sq):
		picks.append(pool[rng.randi_range(0, pool.size() - 1)])
	var raw_w: float = 0.0
	for u in picks:
		raw_w += float(u.get("wage", 1)) * float(u.get("default_squad_size", 18))
	var scale: float = float(budget) / maxf(1.0, raw_w)
	var out: Array[Dictionary] = []
	for i in range(picks.size()):
		var u: Dictionary = picks[i]
		var c: int = clampi(int(round(float(u.get("default_squad_size", 18)) * scale)), MIN_COUNT, MAX_COUNT)
		out.append({"unit_id": String(u["id"]), "count": c, "is_commander": i == 0})
	return out


static func roster_tag(reg: DataRegistry, r: Array[Dictionary]) -> String:
	var parts: PackedStringArray = []
	for e in r:
		var u: Dictionary = reg.get_unit(String(e["unit_id"]))
		parts.append("%s%d" % [String(u.get("role", "?")).substr(0, 3), int(e["count"])])
	return "|".join(parts)


func _mode_random(pairs: Array[Vector2i], battles: int) -> void:
	for pair in pairs:
		for b in range(battles):
			var rng: RandomNumberGenerator = RandomNumberGenerator.new()
			rng.seed = 900001 + b * 7919
			var fa: String = FACTIONS[rng.randi_range(0, FACTIONS.size() - 1)]
			var fb: String = FACTIONS[rng.randi_range(0, FACTIONS.size() - 1)]
			var ra: Array[Dictionary] = random_roster(_reg, fa, 2400, rng)
			var rb: Array[Dictionary] = random_roster(_reg, fb, 2400, rng)
			var terr: String = TERRAINS[b % 2]
			var sd: int = 40000 + b * 37
			for hi_team in [0, 1]:
				if not _mine():
					continue
				# Armies stay on their sides; the AI tiers swap, so the higher tier commands each roster once.
				var p: BattleSceneParams = _params(terr, sd, pair.x if hi_team == 0 else pair.y, pair.y if hi_team == 0 else pair.x)
				var w: BattleWorld = _fight(p, fa, ra, fb, rb)
				print("RAND,%d,%d,%s,%s,%d,%d,%d,%d,%d,%.1f,%s/%s" % [
					pair.x, pair.y, fa, fb, sd, hi_team, w.winner_team,
					w.get_team_fighting_count(hi_team), w.get_team_fighting_count(1 - hi_team), w.elapsed_time,
					roster_tag(_reg, ra), roster_tag(_reg, rb),
				])


func _mode_siege(tier: int, n_seeds: int, ratios: Array[float], only_f: String) -> void:
	for f in FACTIONS:
		if only_f != "" and f != only_f:
			continue
		var att: Array[Dictionary] = BattleSetup.create_default_faction_roster(_reg, f, true)
		var base_def: Array[Dictionary] = BattleSetup.create_default_faction_roster(_reg, f, true)
		var att_w: int = roster_wage(_reg, att)
		for ratio in ratios:
			var dfn: Array[Dictionary] = []
			for e in base_def:
				var c: int = clampi(int(round(float(e["count"]) / ratio)), MIN_COUNT, MAX_COUNT)
				dfn.append({"unit_id": e["unit_id"], "count": c, "is_commander": e["is_commander"]})
			var def_w: int = roster_wage(_reg, dfn)
			for si in range(n_seeds):
				if not _mine():
					continue
				var sd: int = SEED_POOL[si]
				var p: BattleSceneParams = BattleSceneParams.create_siege_default(sd)
				p.team0_ai_tier = tier
				p.team1_ai_tier = tier
				var setup: BattleSetup = BattleSetup.create_custom_battle(_reg, p, f, att, f, dfn)
				var w: BattleWorld = BattleWorld.new()
				w.initialize(setup, _reg, true)
				for _i in range(int(SIEGE_MAX_SEC / SIM_DT)):
					w.step(SIM_DT)
					w.clear_visual_events()
					if w.battle_over:
						break
				print("SIEGE,%s,%.2f,%d,%d,%d,%d,%d,%d,%.1f" % [
					f, ratio, att_w, def_w, sd, w.winner_team,
					w.get_team_fighting_count(0), w.get_team_fighting_count(1), w.elapsed_time,
				])
