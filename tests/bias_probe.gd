extends SceneTree
## Starting-side (team order) bias probe.
## Plays identical mirror battles (same faction, same roster, same AI tier on both sides) and
## reports how often each team wins. In a fair sim this is ~50/50 averaged over seeds.
## Usage:
##   godot --headless --path . -s tests/bias_probe.gd -- [--faction=aurelia] [--tier=3] [--seeds=40]
##        [--flat] [--reverse] [--noai] [--seed0=5000] [--shard=0 --nshards=1]
##   --flat     flat, treeless terrain (removes terrain asymmetry)
##   --reverse  reverse squad/soldier update order (team 1 processed first)
##   --noai     no AI: every squad simply attacks its nearest enemy squad once at t=0
## Prints: PROBE,<faction>,<seed>,<winner>,<t0_fight>,<t1_fight>,<time>

const SIM_DT: float = 1.0 / 30.0
const MAX_SEC: float = 150.0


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
	var reg: DataRegistry = DataRegistry.new()
	if not reg.load_all():
		quit(1)
		return
	var factions: PackedStringArray = String(args.get("faction", "aurelia,greystone,valgard,frostmarch,ashland,solari")).split(",", false)
	var tier: int = int(args.get("tier", "3"))
	var n_seeds: int = int(args.get("seeds", "16"))
	var seed0: int = int(args.get("seed0", "5000"))
	var shard: int = int(args.get("shard", "0"))
	var nshards: int = maxi(1, int(args.get("nshards", "1")))
	var idx: int = 0
	for f in factions:
		for k in range(n_seeds):
			if idx % nshards == shard:
				_run(reg, String(f), seed0 + k * 101, tier, args.has("flat"), args.has("reverse"), args.has("noai"))
			idx += 1
	quit(0)


func _run(reg: DataRegistry, f: String, sd: int, tier: int, flat: bool, reverse: bool, noai: bool) -> void:
	var p: BattleSceneParams = BattleSceneParams.create_field_default(sd)
	if flat:
		p.biome = "steppe"
		p.ruggedness = 0.0
		p.forest_density = 0.0
	p.team0_ai_tier = 0 if noai else tier
	p.team1_ai_tier = tier
	var r0: Array[Dictionary] = BattleSetup.create_default_faction_roster(reg, f, false)
	var r1: Array[Dictionary] = BattleSetup.create_default_faction_roster(reg, f, false)
	var setup: BattleSetup = BattleSetup.create_custom_battle(reg, p, f, r0, f, r1)
	var w: BattleWorld = BattleWorld.new()
	w.initialize(setup, reg, not noai)
	if reverse:
		w.squads.reverse()
		w.all_soldiers.reverse()
	if noai:
		for sq in w.squads:
			var best: SquadSim = null
			var bd: float = INF
			for e in w.squads:
				if e.team != sq.team and e.get_centroid().distance_to(sq.get_centroid()) < bd:
					bd = e.get_centroid().distance_to(sq.get_centroid())
					best = e
			if best != null:
				sq.issue_attack(best.id, false)
	for _i in range(int(MAX_SEC / SIM_DT)):
		w.step(SIM_DT)
		w.clear_visual_events()
		if w.battle_over:
			break
	print("PROBE,%s,%d,%d,%d,%d,%.1f,%d" % [f, sd, w.winner_team, w.get_team_fighting_count(0), w.get_team_fighting_count(1), w.elapsed_time, int(w.terrain.sides_flipped)])
