extends SceneTree
## Headless playtest bot runner: plays a fresh campaign with one persona and writes pacing metrics.
##   Godot_v4.7.2-stable_win64_console.exe --headless --path . -s res://tools/playtest_bot.gd -- \
##     --persona=mercenary --seed=1 --days=60 --difficulty=auto --out=build/playtest/merc_s1
## Options:
##   --persona=<id>        persona from data/playtest_personas.json (default mercenary; --list shows ids)
##   --seed=<n>            campaign world seed (default 1)
##   --days=<n>            in-game days to play (default 60)
##   --difficulty=<d>      NPC tactical AI difficulty: auto|0..5 (GameSession.npc_ai_difficulty; only affects
##                         --battle=tactical, the auto-resolve formula ignores AI tiers)
##   --battle=auto|tactical  auto = encounter panel 「坐镇指挥 · 自动结算」 (default); tactical = real BattleWorld
##                         with our side under AI takeover (slow)
##   --faction=<id>        starting culture (default from persona defaults, aurelia)
##   --out=<dir>           output directory (relative to the project root or absolute; default build/playtest/<persona>_s<seed>)
##   --set="k=v;k2=v2"     override persona knobs for what-if runs (JSON values), e.g. --set="attack_ratio=1.2"
##   --verbose             print every decision
## Never touches user://: no save/prefs path is called and GameSession.showcase_mode blocks them anyway.


func _initialize() -> void:
	var args: Dictionary = {}
	for a: String in OS.get_cmdline_user_args():
		var s: String = a.trim_prefix("--")
		var eq: int = s.find("=")
		if eq > 0:
			args[s.substr(0, eq)] = s.substr(eq + 1)
		else:
			args[s] = "1"
	if args.has("list"):
		print("personas: ", ", ".join(PlaytestPersona.list_ids()))
		quit(0)
		return
	var persona_id: String = String(args.get("persona", "mercenary"))
	var seed_val: int = int(args.get("seed", "1"))
	var days: int = maxi(1, int(args.get("days", "60")))
	var difficulty_s: String = String(args.get("difficulty", "auto")).to_lower()
	var battle_mode: String = String(args.get("battle", "auto")).to_lower()
	var out_arg: String = String(args.get("out", "build/playtest/%s_s%d" % [persona_id, seed_val]))

	var persona: PlaytestPersona = PlaytestPersona.load_persona(persona_id)
	if persona == null:
		printerr("[playtest] unknown persona '%s' (have: %s)" % [persona_id, ", ".join(PlaytestPersona.list_ids())])
		quit(2)
		return
	# --set=key=value[;key=value...] overrides persona knobs for what-if runs (values parsed as JSON when possible).
	for kv: String in String(args.get("set", "")).split(";", false):
		var eq2: int = kv.find("=")
		if eq2 <= 0:
			continue
		var raw: String = kv.substr(eq2 + 1)
		var parsed: Variant = JSON.parse_string(raw)
		persona.params[kv.substr(0, eq2).strip_edges()] = parsed if parsed != null else raw
	if battle_mode != "auto" and battle_mode != "tactical":
		printerr("[playtest] --battle must be auto or tactical")
		quit(2)
		return
	var difficulty: int = GameSession.NPC_AI_DIFFICULTY_AUTO
	if difficulty_s != "auto" and difficulty_s != "dynamic":
		if not difficulty_s.is_valid_int() or int(difficulty_s) < 0 or int(difficulty_s) > 5:
			printerr("[playtest] --difficulty must be auto or 0..5")
			quit(2)
			return
		difficulty = int(difficulty_s)

	# Guard rails: the bot never saves, and showcase mode makes every user:// save/prefs write a no-op.
	GameSession.showcase_mode = true
	GameSession.set_npc_ai_difficulty(difficulty)

	var reg: DataRegistry = DataRegistry.new()
	if not reg.load_all():
		printerr("[playtest] DataRegistry failed to load")
		quit(1)
		return
	var faction: String = String(args.get("faction", persona.s("start_faction", "aurelia")))
	var world: CampaignWorld = CampaignWorld.new()
	if not world.start_new_campaign(faction, persona.s("company_name_zh", "试玩机器人团"), seed_val, reg):
		printerr("[playtest] start_new_campaign failed")
		quit(1)
		return

	var bot: PlaytestBot = PlaytestBot.new()
	bot.battle_mode = battle_mode
	bot.verbose = args.has("verbose")
	bot.setup(world, persona, seed_val)
	var t0: int = Time.get_ticks_msec()
	var res: Dictionary = bot.run(days)
	var runtime: float = float(Time.get_ticks_msec() - t0) / 1000.0

	var out_dir: String = out_arg if out_arg.is_absolute_path() else ProjectSettings.globalize_path("res://").path_join(out_arg)
	var info: Dictionary = {
		"schema": 1,
		"persona": persona_id,
		"persona_label": persona.s("label_zh", persona_id),
		"seed": seed_val,
		"days": days,
		"difficulty": difficulty,
		"battle_mode": battle_mode,
		"faction": faction,
		"runtime_sec": snappedf(runtime, 0.01),
		"end_day": int(res.get("end_day", 0)),
		"end_hours": snappedf(float(res.get("end_hours", 0.0)), 0.01),
		"engine": Engine.get_version_info().get("string", ""),
		"persona_params": persona.params,
		"final": {
			"gold": world.player.gold,
			"troops": world.player.get_total_troops(),
			"renown": world.player.renown,
			"status": world.diplomacy.player_status,
			"liege": world.diplomacy.player_liege,
			"fiefs": world.diplomacy.fief_ids.duplicate(),
		},
	}
	var wr: Dictionary = bot.metrics.write_outputs(out_dir, info)
	var m: PlaytestMetrics = bot.metrics
	print("[playtest] persona=%s seed=%d days=%d diff=%d battle=%s runtime=%.1fs | gold %d troops %d renown %d status %s | battles %d (W%d L%d R%d) | idle %.1f%% | anomalies %d | out %s" % [
		persona_id, seed_val, days, difficulty, battle_mode, runtime, world.player.gold, world.player.get_total_troops(),
		world.player.renown, world.diplomacy.player_status, m.counter("battles"), m.counter("wins"), m.counter("losses"),
		m.counter("retreats"), float(m.summary_dict()["idle_share"]) * 100.0, m.anomalies.size(), out_dir])
	quit(0 if bool(wr.get("ok", false)) else 1)
