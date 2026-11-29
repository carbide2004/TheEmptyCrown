extends SceneTree
## Debug timeline of one AI-vs-AI battle. Usage:
##   godot --headless --path . -s tests/ai_trace.gd -- --f0=aurelia --f1=aurelia --t0=5 --t1=5 --seed=7101 --terrain=steppe [--every=3]

func _init() -> void:
	var a: Dictionary = {}
	for raw in OS.get_cmdline_user_args():
		var s: String = String(raw).substr(2)
		var eq: int = s.find("=")
		a[s if eq < 0 else s.substr(0, eq)] = "1" if eq < 0 else s.substr(eq + 1)
	var reg: DataRegistry = DataRegistry.new()
	reg.load_all()
	var p: BattleSceneParams = BattleSceneParams.create_field_default(int(a.get("seed", "7101")))
	if String(a.get("terrain", "steppe")) == "steppe":
		p.biome = "steppe"
		p.ruggedness = 0.05
		p.forest_density = 0.15
	p.team0_ai_tier = int(a.get("t0", "5"))
	p.team1_ai_tier = int(a.get("t1", "5"))
	var f0: String = String(a.get("f0", "aurelia"))
	var f1: String = String(a.get("f1", "aurelia"))
	var setup: BattleSetup = BattleSetup.create_custom_battle(reg, p, f0, BattleSetup.create_default_faction_roster(reg, f0, false), f1, BattleSetup.create_default_faction_roster(reg, f1, false))
	var w: BattleWorld = BattleWorld.new()
	w.initialize(setup, reg, true)
	var every: float = float(a.get("every", "3"))
	var next_t: float = 0.0
	var order_names: Array[String] = ["HOLD", "MOVE", "ATK", "CHG", "ROUT"]
	while not w.battle_over and w.elapsed_time < 150.0:
		if w.elapsed_time >= next_t:
			next_t += every
			print("--- t=%.1f  fighting %d vs %d" % [w.elapsed_time, w.get_team_fighting_count(0), w.get_team_fighting_count(1)])
			for sq in w.squads:
				if sq.get_alive_count() <= 0:
					continue
				var c: Vector2 = sq.get_centroid()
				var ai: BattleAI = w.ai_controllers.get(sq.team, null) as BattleAI
				var ph: String = ""
				if ai != null:
					ph = String(ai.get_squad_state(sq.id).get("cav_phase", ""))
				print("  T%d #%-2d %-28s %-4s %-11s n=%2d m=%3.0f st=%3.0f (%6.1f,%6.1f) tgt=%-3d foc=%-3d %s%s" % [
					sq.team, sq.id, sq.unit_id, order_names[sq.order], sq.formation_id, sq.get_fighting_count(), sq.morale,
					sq.get_average_stamina(), c.x, c.y, sq.target_squad_id, sq.focus_target_squad_id,
					"MELEE " if sq.engaged_in_melee else "", ph])
		w.step(1.0 / 30.0)
		w.clear_visual_events()
	print("END t=%.1f winner=%d fighting %d vs %d" % [w.elapsed_time, w.winner_team, w.get_team_fighting_count(0), w.get_team_fighting_count(1)])
	quit(0)
