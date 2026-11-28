class_name BattleHUD
extends CanvasLayer
## Clean Medieval RTS HUD built procedurally in GDScript.
## Includes Top War Balance Bar, Bottom Squad Command Cards, Formation & Commander Skill Bar,
## Toggleable Controls Help Card, Box-Selection Marquee Overlay, Callout Banner, and Result Modal.

signal squad_card_clicked(squad_id: int, shift_held: bool, double_click: bool)
signal formation_requested(formation_id: String)
signal skill_requested(skill_id: String)
signal pause_toggled()
signal speed_toggled()
signal restart_requested()
signal regenerate_requested(params: BattleSceneParams)
signal setup_requested()
signal custom_battle_requested(
	params: BattleSceneParams,
	team0_faction: String,
	team0_roster: Array[Dictionary],
	team1_faction: String,
	team1_roster: Array[Dictionary]
)
signal setup_cancelled()

const COLOR_BG_DARK: Color = Color(0.11, 0.10, 0.09, 0.90)
const COLOR_BG_PANEL: Color = Color(0.16, 0.14, 0.12, 0.92)
const COLOR_BORDER_GOLD: Color = Color(0.76, 0.61, 0.28, 0.95)
const COLOR_BORDER_MUTED: Color = Color(0.42, 0.36, 0.26, 0.85)
const COLOR_TEXT_MAIN: Color = Color(0.95, 0.92, 0.84, 1.0)
const COLOR_TEXT_DIM: Color = Color(0.74, 0.69, 0.60, 1.0)

# Box selection overlay child class
class BoxSelectOverlay extends Control:
	var active: bool = false
	var rect: Rect2 = Rect2()

	func _draw() -> void:
		if not active:
			return
		draw_rect(rect, Color(0.85, 0.70, 0.30, 0.18), true)
		draw_rect(rect, Color(0.95, 0.82, 0.42, 0.95), false, 2.0)

var _root: Control
var _box_overlay: BoxSelectOverlay

# Top war balance bar widgets
var _lbl_team0_name: Label
var _lbl_team0_count: Label
var _lbl_team1_name: Label
var _lbl_team1_count: Label
var _bar_team0_fill: ColorRect
var _bar_team1_fill: ColorRect
var _bar_team0_morale: ProgressBar
var _bar_team1_morale: ProgressBar
var _lbl_timer: Label
var _lbl_fps: Label
var _btn_pause: Button
var _btn_speed: Button
var _btn_scene_gen: Button
var _btn_help: Button

# Siege mode compact status bar (shown only when world.siege_layout != null)
var _siege_bar_anchor: CenterContainer
var _lbl_ladders_count: Label
var _lbl_keep_cap: Label
var _bar_keep_cap: ProgressBar
var _last_siege_texts: Dictionary = {}

# Right-click formation drag elevation readout pill
var _elev_pill_panel: PanelContainer
var _elev_pill_label: Label
var _last_elev_pill_text: String = ""

# Left-side Battle Scene Generator & Mode Switcher panel
var _scene_gen_panel: PanelContainer
var _gen_mode: String = "field"
var _gen_biome: String = "temperate"
var _mode_buttons: Dictionary = {} # mode_id -> Button
var _biome_buttons: Dictionary = {} # biome_id -> Button
var _slider_rugged: HSlider
var _lbl_rugged_val: Label
var _slider_forest: HSlider
var _lbl_forest_val: Label
var _chk_river: CheckBox
var _edit_seed: LineEdit
var _seed_rng: RandomNumberGenerator = RandomNumberGenerator.new()

# Cached reusable StyleBoxes (eliminates per-frame StyleBoxFlat allocations & layout invalidation)
var _style_form_normal: StyleBoxFlat
var _style_form_active: StyleBoxFlat
var _style_card_normal: StyleBoxFlat
var _style_card_selected: StyleBoxFlat
var _style_card_routing: StyleBoxFlat
var _style_card_dead: StyleBoxFlat
var _style_stamina_fresh: StyleBoxFlat
var _style_stamina_tired: StyleBoxFlat
var _style_stamina_exhausted: StyleBoxFlat
var _last_active_form: String = "__init__"

# Help card
var _help_panel: PanelContainer

# Toast callout
var _callout_anchor: CenterContainer
var _callout_panel: PanelContainer
var _callout_label: Label
var _callout_timer: float = 0.0

# Bottom action bar
var _form_buttons: Dictionary = {} # form_id -> Button
var _btn_skill_hold: Button
var _btn_skill_charge: Button

# Bottom squad cards
var _cards_hbox: HBoxContainer
var _card_widgets: Dictionary = {} # squad_id -> Dictionary of refs
var _last_card_click_id: int = -1
var _last_card_click_time: float = 0.0

# Result modal
var _result_backdrop: ColorRect
var _result_title: Label
var _result_summary: Label
var _result_rows_vbox: VBoxContainer

# Modular Pre-Battle Faction & Roster Setup modal
var _pre_battle_panel: PreBattlePanel


func _ready() -> void:
	layer = 10
	_seed_rng.randomize()
	_style_form_normal = _make_panel_style(COLOR_BG_PANEL, COLOR_BORDER_MUTED, 1)
	_style_form_active = _make_panel_style(Color(0.32, 0.25, 0.14, 0.96), COLOR_BORDER_GOLD, 2)
	_style_card_normal = _make_panel_style(COLOR_BG_PANEL, COLOR_BORDER_MUTED, 1)
	_style_card_selected = _make_panel_style(Color(0.26, 0.21, 0.13, 0.96), COLOR_BORDER_GOLD, 3)
	_style_card_routing = _make_panel_style(Color(0.28, 0.14, 0.14, 0.92), Color(0.92, 0.88, 0.82, 0.95), 2)
	_style_card_dead = _make_panel_style(Color(0.10, 0.09, 0.09, 0.65), COLOR_BORDER_MUTED, 1)
	_style_stamina_fresh = _make_bar_fill_style(Color(0.32, 0.78, 0.62))
	_style_stamina_tired = _make_bar_fill_style(Color(0.92, 0.68, 0.24))
	_style_stamina_exhausted = _make_bar_fill_style(Color(0.88, 0.30, 0.25))
	_build_ui()


func _process(delta: float) -> void:
	if _callout_timer > 0.0:
		_callout_timer -= delta
		if _callout_timer <= 0.0:
			_callout_panel.visible = false
		elif _callout_timer < 0.5:
			_callout_panel.modulate.a = clampf(_callout_timer / 0.5, 0.0, 1.0)


func show_callout(text: String, accent_color: Color = COLOR_BORDER_GOLD, duration: float = 2.6) -> void:
	_callout_label.text = text
	_callout_label.add_theme_color_override("font_color", accent_color)
	_callout_panel.visible = true
	_callout_panel.modulate.a = 1.0
	_callout_timer = duration


func set_box_select(active: bool, rect: Rect2 = Rect2()) -> void:
	_box_overlay.active = active
	_box_overlay.rect = rect
	_box_overlay.queue_redraw()


func toggle_help() -> void:
	_help_panel.visible = not _help_panel.visible


func toggle_scene_generator() -> void:
	if _scene_gen_panel == null:
		return
	_scene_gen_panel.visible = not _scene_gen_panel.visible
	_btn_scene_gen.add_theme_stylebox_override("normal", _style_form_active if _scene_gen_panel.visible else _style_form_normal)


func sync_scene_params(params: BattleSceneParams) -> void:
	if params == null or _scene_gen_panel == null:
		return
	_set_gen_mode(params.battle_mode)
	_set_gen_biome(params.biome)
	_slider_rugged.value = clampf(params.ruggedness, 0.0, 1.0)
	_update_rugged_label(_slider_rugged.value)
	_slider_forest.value = clampf(params.forest_density, 0.0, 1.0)
	_update_forest_label(_slider_forest.value)
	_chk_river.button_pressed = params.has_river
	_edit_seed.text = str(params.seed)


func set_drag_elevation_pill(active: bool, screen_pos: Vector2 = Vector2.ZERO, elev_m: float = 0.0, tag: String = "") -> void:
	if _elev_pill_panel == null:
		return
	if not active:
		_elev_pill_panel.visible = false
		return
	_elev_pill_panel.visible = true
	var sign_str: String = "+" if elev_m >= 0.0 else ""
	var tag_suffix: String = ("  " + tag) if not tag.is_empty() else ""
	var next_txt: String = "目标海拔 %s%.1fm%s" % [sign_str, elev_m, tag_suffix]
	if next_txt != _last_elev_pill_text:
		_last_elev_pill_text = next_txt
		_elev_pill_label.text = next_txt
		if tag.find("高地") >= 0 or tag.find("城墙") >= 0:
			_elev_pill_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.38))
		elif tag.find("密林") >= 0:
			_elev_pill_label.add_theme_color_override("font_color", Color(0.54, 0.92, 0.52))
		elif tag.find("涉水") >= 0:
			_elev_pill_label.add_theme_color_override("font_color", Color(0.55, 0.88, 1.0))
		elif tag.find("雪地") >= 0:
			_elev_pill_label.add_theme_color_override("font_color", Color(0.76, 0.92, 1.0))
		elif tag.find("沙漠") >= 0:
			_elev_pill_label.add_theme_color_override("font_color", Color(0.98, 0.80, 0.44))
		else:
			_elev_pill_label.add_theme_color_override("font_color", COLOR_TEXT_MAIN)

	var vp_size: Vector2 = get_viewport().get_visible_rect().size
	var pill_w: float = maxf(165.0, _elev_pill_panel.size.x)
	var px: float = clampf(screen_pos.x + 18.0, 10.0, maxf(10.0, vp_size.x - pill_w - 14.0))
	var py: float = clampf(screen_pos.y - 42.0, 92.0, maxf(92.0, vp_size.y - 210.0))
	_elev_pill_panel.position = Vector2(px, py)


func hide_result_modal() -> void:
	_result_backdrop.visible = false


func init_pre_battle(registry: DataRegistry) -> void:
	if _pre_battle_panel != null:
		_pre_battle_panel.initialize(registry)


func open_pre_battle(
	params: BattleSceneParams,
	f0: String,
	r0: Array[Dictionary],
	f1: String,
	r1: Array[Dictionary],
	allow_cancel: bool = true
) -> void:
	if _pre_battle_panel != null:
		hide_result_modal()
		_pre_battle_panel.open_panel(params, f0, r0, f1, r1, allow_cancel)


func close_pre_battle() -> void:
	if _pre_battle_panel != null:
		_pre_battle_panel.close_panel()


func is_pre_battle_open() -> bool:
	return _pre_battle_panel != null and _pre_battle_panel.visible


func setup_for_battle(world: BattleWorld, unit_textures: Dictionary) -> void:
	hide_result_modal()
	set_drag_elevation_pill(false)
	_last_active_form = "__init__"
	_last_siege_texts.clear()

	var is_siege: bool = (world.siege_layout != null)
	if _siege_bar_anchor != null:
		_siege_bar_anchor.visible = is_siege
	if _callout_anchor != null:
		_callout_anchor.offset_top = 128.0 if is_siege else 94.0
		_callout_anchor.offset_bottom = 172.0 if is_siege else 138.0

	# Faction headers & colors
	var f0_id: String = String(world.setup.team_factions.get(0, "aurelia"))
	var f1_id: String = String(world.setup.team_factions.get(1, "greystone"))
	var f0: Dictionary = world.registry.get_faction(f0_id)
	var f1: Dictionary = world.registry.get_faction(f1_id)

	var c0: Color = Color.from_string(String(f0.get("primary_color", "#9E2A2B")), Color(0.62, 0.16, 0.17))
	var c1: Color = Color.from_string(String(f1.get("primary_color", "#2D5A3D")), Color(0.18, 0.35, 0.24))
	var c0_sec: Color = Color.from_string(String(f0.get("secondary_color", "#D4A338")), COLOR_BORDER_GOLD)

	_lbl_team0_name.text = String(f0.get("name_zh", "奥瑞恩王国"))
	_lbl_team1_name.text = String(f1.get("name_zh", "格雷石共和国"))
	_lbl_team0_name.add_theme_color_override("font_color", c0_sec)
	_lbl_team1_name.add_theme_color_override("font_color", Color(0.68, 0.85, 0.72))
	_bar_team0_fill.color = c0
	_bar_team1_fill.color = c1

	# Rebuild player squad command cards
	for child in _cards_hbox.get_children():
		child.queue_free()
	_card_widgets.clear()

	var hotkey_idx: int = 1
	for sq in world.squads:
		if sq.team != 0:
			continue
		var tex: Texture2D = unit_textures.get(sq.unit_id, null) as Texture2D
		var card_info: Dictionary = _create_squad_card(sq, hotkey_idx, c0, c0_sec, tex)
		_card_widgets[sq.id] = card_info
		hotkey_idx += 1


func refresh_state(
	world: BattleWorld,
	selected_ids: Array[int],
	paused: bool,
	time_scale: float
) -> void:
	_refresh_top_bar(world, paused, time_scale)
	_refresh_siege_bar(world)
	_refresh_action_bar(world, selected_ids)
	_refresh_squad_cards(world, selected_ids)


func _refresh_top_bar(world: BattleWorld, paused: bool, time_scale: float) -> void:
	var t0_alive: int = world.get_team_alive_count(0)
	var t1_alive: int = world.get_team_alive_count(1)
	var t0_init: int = maxi(1, world.get_team_initial_count(0))
	var t1_init: int = maxi(1, world.get_team_initial_count(1))
	var total_alive: int = maxi(1, t0_alive + t1_alive)

	_lbl_team0_count.text = "%d / %d" % [t0_alive, t0_init]
	_lbl_team1_count.text = "%d / %d" % [t1_alive, t1_init]

	var ratio_0: float = float(t0_alive) / float(total_alive)
	_bar_team0_fill.size_flags_stretch_ratio = maxf(0.02, ratio_0)
	_bar_team1_fill.size_flags_stretch_ratio = maxf(0.02, 1.0 - ratio_0)

	_bar_team0_morale.value = world.get_team_average_morale(0)
	_bar_team1_morale.value = world.get_team_average_morale(1)

	var mins: int = int(world.elapsed_time) / 60
	var secs: int = int(world.elapsed_time) % 60
	_lbl_timer.text = "%02d:%02d" % [mins, secs]
	_lbl_fps.text = "%d FPS" % Engine.get_frames_per_second()
	_btn_pause.text = "▶ 继续" if paused else "⏸ 暂停"
	_btn_speed.text = "2x 速度" if time_scale > 1.5 else "1x 速度"


func _refresh_siege_bar(world: BattleWorld) -> void:
	if _siege_bar_anchor == null:
		return
	if world.siege_layout == null:
		_siege_bar_anchor.visible = false
		return

	var siege: SiegeLayout = world.siege_layout
	_siege_bar_anchor.visible = true

	var raised_cnt: int = siege.ladders_raised_count
	_set_siege_label("ladders", _lbl_ladders_count, "🪜 已架云梯: %d / 4" % raised_cnt, Color(1.0, 0.86, 0.36) if raised_cnt > 0 else COLOR_TEXT_MAIN)

	var cap_pct: int = int(round(siege.capture_progress * 100.0))
	var keep_txt: String = "⚔ 主堡争夺: %d%%" % cap_pct if siege.capture_contested else "🚩 主堡占领: %d%%" % cap_pct
	_set_siege_label("keep", _lbl_keep_cap, keep_txt, Color(1.0, 0.78, 0.32) if (siege.capture_contested or cap_pct >= 50) else COLOR_BORDER_GOLD)
	_bar_keep_cap.value = siege.capture_progress * 100.0


func _refresh_action_bar(world: BattleWorld, selected_ids: Array[int]) -> void:
	var active_form: String = ""
	if not selected_ids.is_empty():
		var first_sq: SquadSim = world.get_squad(selected_ids[0])
		if first_sq != null:
			active_form = first_sq.formation_id

	if active_form != _last_active_form:
		_last_active_form = active_form
		for fid in _form_buttons.keys():
			var btn: Button = _form_buttons[fid] as Button
			btn.add_theme_stylebox_override("normal", _style_form_active if String(fid) == active_form else _style_form_normal)

	var cd_hold: float = world.get_skill_cooldown(0, "hold")
	var cd_charge: float = world.get_skill_cooldown(0, "charge")
	_btn_skill_hold.disabled = cd_hold > 0.05 or world.battle_over
	_btn_skill_hold.text = "[Q] 坚守阵线 (%ds)" % int(ceil(cd_hold)) if cd_hold > 0.05 else "[Q] 坚守阵线"
	_btn_skill_charge.disabled = cd_charge > 0.05 or world.battle_over
	_btn_skill_charge.text = "[E] 全军冲锋 (%ds)" % int(ceil(cd_charge)) if cd_charge > 0.05 else "[E] 全军冲锋"


func _refresh_squad_cards(world: BattleWorld, selected_ids: Array[int]) -> void:
	for sq_id_var in _card_widgets.keys():
		var sq_id: int = int(sq_id_var)
		var sq: SquadSim = world.get_squad(sq_id)
		if sq == null:
			continue
		var w: Dictionary = _card_widgets[sq_id] as Dictionary
		var panel: PanelContainer = w["panel"] as PanelContainer
		var lbl_count: Label = w["count"] as Label
		var lbl_order: Label = w["order"] as Label
		var bar_strength: ProgressBar = w["strength"] as ProgressBar
		var bar_morale: ProgressBar = w["morale"] as ProgressBar
		var bar_stamina: ProgressBar = w["stamina"] as ProgressBar
		var bar_ammo: ProgressBar = w.get("ammo_bar", null) as ProgressBar
		var lbl_ammo: Label = w.get("ammo_lbl", null) as Label

		var alive_n: int = sq.get_alive_count()
		lbl_count.text = "%d/%d" % [alive_n, sq.initial_count]
		bar_strength.value = clampf(float(alive_n) / float(maxi(1, sq.initial_count)) * 100.0, 0.0, 100.0)
		var f_tier: int = sq.get_fatigue_tier()
		var is_routing: bool = (sq.order == SquadSim.Order.ROUTING)
		lbl_order.text = ("%s·%s" % [sq.get_order_label_zh(), sq.get_fatigue_label_zh()]) if (not is_routing and alive_n > 0 and f_tier >= SoldierSim.FatigueTier.TIRED) else sq.get_order_label_zh()
		bar_morale.value = sq.morale
		bar_stamina.value = sq.cached_avg_stamina

		if bar_ammo != null and lbl_ammo != null:
			var is_thrown_only: bool = bool(w.get("ammo_is_thrown", false))
			var has_dual_thrown: bool = bool(w.get("has_dual_thrown", false))
			var max_ammo: int = maxi(1, sq.get_max_thrown_ammo() if is_thrown_only else sq.get_max_ammo())
			var avg_ammo: int = int(round(sq.get_average_thrown_ammo() if is_thrown_only else sq.get_average_ammo()))
			bar_ammo.value = clampf(float(avg_ammo) / float(max_ammo) * 100.0, 0.0, 100.0)
			var ammo_txt: String = "掷尽" if (is_thrown_only and avg_ammo <= 0) else ("弹尽" if avg_ammo <= 0 else "%d/%d" % [avg_ammo, max_ammo])
			if has_dual_thrown:
				var avg_t: int = int(round(sq.get_average_thrown_ammo()))
				var tag_t: String = "斧" if sq.get_thrown_weapon_kind() == "throwing_axe" else "标"
				ammo_txt = "%s·%s%d" % [ammo_txt, tag_t, avg_t]
			if ammo_txt != String(w.get("last_ammo_txt", "")):
				w["last_ammo_txt"] = ammo_txt
				lbl_ammo.text = ammo_txt
				var ammo_col: Color = Color(0.95, 0.36, 0.32) if avg_ammo <= 0 else (Color(0.96, 0.72, 0.28) if avg_ammo * 4 <= max_ammo else (Color(0.96, 0.78, 0.44) if is_thrown_only else Color(0.68, 0.84, 0.96)))
				lbl_ammo.add_theme_color_override("font_color", ammo_col)

		var stam_col_key: int = 2 if f_tier >= SoldierSim.FatigueTier.VERY_TIRED else (1 if f_tier >= SoldierSim.FatigueTier.TIRED else 0)
		if stam_col_key != int(w.get("last_stam_col", -1)):
			w["last_stam_col"] = stam_col_key
			bar_stamina.add_theme_stylebox_override("fill", _style_stamina_exhausted if stam_col_key == 2 else (_style_stamina_tired if stam_col_key == 1 else _style_stamina_fresh))

		var visual_state: int = 3 if alive_n <= 0 else (2 if is_routing else (1 if selected_ids.has(sq_id) else 0))
		if visual_state != int(w.get("last_state", -1)):
			w["last_state"] = visual_state
			match visual_state:
				3:
					panel.add_theme_stylebox_override("panel", _style_card_dead)
					panel.modulate = Color(0.55, 0.55, 0.55, 0.85)
				2:
					panel.add_theme_stylebox_override("panel", _style_card_routing)
					panel.modulate = Color.WHITE
				1:
					panel.add_theme_stylebox_override("panel", _style_card_selected)
					panel.modulate = Color.WHITE
				_:
					panel.add_theme_stylebox_override("panel", _style_card_normal)
					panel.modulate = Color.WHITE

		var order_color_key: int = 2 if is_routing else (1 if sq.order == SquadSim.Order.CHARGE else 0)
		if order_color_key != int(w.get("last_order_col", -1)):
			w["last_order_col"] = order_color_key
			lbl_order.add_theme_color_override("font_color", Color(1.0, 0.45, 0.45) if order_color_key == 2 else (Color(1.0, 0.78, 0.35) if order_color_key == 1 else COLOR_TEXT_DIM))


func show_result_modal(result: BattleResult, registry: DataRegistry) -> void:
	_result_backdrop.visible = true

	var f0_id: String = String(result.team_factions.get(0, "aurelia"))
	var f1_id: String = String(result.team_factions.get(1, "greystone"))
	var f0_name: String = String(registry.get_faction(f0_id).get("name_zh", "奥瑞恩王国"))
	var f1_name: String = String(registry.get_faction(f1_id).get("name_zh", "格雷石共和国"))

	if result.winner_team == 0:
		_result_title.text = "⚔ 大获全胜 — %s 凯旋" % f0_name
		_result_title.add_theme_color_override("font_color", Color(0.95, 0.80, 0.36))
	elif result.winner_team == 1:
		_result_title.text = "☠ 遗憾败北 — %s 击溃我军" % f1_name
		_result_title.add_theme_color_override("font_color", Color(0.90, 0.38, 0.35))
	else:
		_result_title.text = "⚖ 惨烈平局"
		_result_title.add_theme_color_override("font_color", COLOR_TEXT_MAIN)

	var t0: Dictionary = result.team_totals.get(0, {}) as Dictionary
	var t1: Dictionary = result.team_totals.get(1, {}) as Dictionary
	var mins: int = int(result.elapsed_time) / 60
	var secs: int = int(result.elapsed_time) % 60

	_result_summary.text = (
		"战斗耗时 %02d:%02d   |   我军生还 %d/%d（阵亡 %d · 溃逃 %d · 击杀 %d · 获得经验 +%d XP）\n"
		+ "敌军（%s）生还 %d/%d（阵亡 %d · 溃逃 %d · 击杀 %d）"
	) % [
		mins, secs,
		int(t0.get("survivors", 0)), int(t0.get("initial", 0)),
		int(t0.get("casualties", 0)), int(t0.get("routed", 0)),
		int(t0.get("kills", 0)), int(t0.get("xp", 0)),
		f1_name,
		int(t1.get("survivors", 0)), int(t1.get("initial", 0)),
		int(t1.get("casualties", 0)), int(t1.get("routed", 0)),
		int(t1.get("kills", 0)),
	]

	for child in _result_rows_vbox.get_children():
		child.queue_free()

	# Header row
	_add_result_row("我军编制", "生还/初始", "阵亡", "溃逃", "击杀", "经验 XP", true)
	for sq_res in result.squad_results:
		if int(sq_res.get("team", 0)) != 0:
			continue
		var prefix: String = "★ " if bool(sq_res.get("is_commander", false)) else ""
		_add_result_row(
			prefix + String(sq_res.get("name_zh", "")),
			"%d / %d" % [int(sq_res.get("survivors", 0)), int(sq_res.get("initial", 0))],
			str(int(sq_res.get("casualties", 0))),
			str(int(sq_res.get("routed", 0))),
			str(int(sq_res.get("kills", 0))),
			"+%d" % int(sq_res.get("xp", 0)),
			false
		)


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "HUDRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	# Box-selection overlay
	_box_overlay = BoxSelectOverlay.new()
	_box_overlay.name = "BoxSelectOverlay"
	_box_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_box_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_box_overlay)

	_build_top_bar()
	_build_siege_status_bar()
	_build_scene_generator_panel()
	_build_help_card()
	_build_callout_banner()
	_build_elevation_pill()
	_build_bottom_dock()
	_build_result_modal()
	_pre_battle_panel = PreBattlePanel.new()
	_pre_battle_panel.name = "PreBattlePanel"
	_pre_battle_panel.battle_configured.connect(func(p: BattleSceneParams, f0: String, r0: Array[Dictionary], f1: String, r1: Array[Dictionary]) -> void:
		custom_battle_requested.emit(p, f0, r0, f1, r1)
	)
	_pre_battle_panel.cancelled.connect(func() -> void: setup_cancelled.emit())
	_root.add_child(_pre_battle_panel)


func _build_top_bar() -> void:
	var top_anchor: CenterContainer = CenterContainer.new()
	top_anchor.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_anchor.offset_top = 10.0
	top_anchor.offset_bottom = 86.0
	top_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(top_anchor)

	var bar_panel: PanelContainer = PanelContainer.new()
	bar_panel.custom_minimum_size = Vector2(1120.0, 68.0)
	bar_panel.add_theme_stylebox_override("panel", _make_panel_style(COLOR_BG_DARK, COLOR_BORDER_GOLD, 2))
	top_anchor.add_child(bar_panel)

	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 14)
	bar_panel.add_child(hbox)

	# Team 0 Info
	var t0_box: VBoxContainer = VBoxContainer.new()
	t0_box.custom_minimum_size = Vector2(165.0, 0.0)
	t0_box.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_child(t0_box)

	var t0_top: HBoxContainer = HBoxContainer.new()
	t0_box.add_child(t0_top)
	_lbl_team0_name = _make_label("奥瑞恩王国", 15, COLOR_BORDER_GOLD)
	_lbl_team0_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t0_top.add_child(_lbl_team0_name)
	_lbl_team0_count = _make_label("112 / 112", 14, COLOR_TEXT_MAIN)
	t0_top.add_child(_lbl_team0_count)

	_bar_team0_morale = _make_morale_bar(Color(0.84, 0.65, 0.25))
	t0_box.add_child(_bar_team0_morale)

	# Center Power Balance + Timer + Speed Controls
	var center_box: VBoxContainer = VBoxContainer.new()
	center_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_box.alignment = BoxContainer.ALIGNMENT_CENTER
	center_box.add_theme_constant_override("separation", 5)
	hbox.add_child(center_box)

	var power_track: HBoxContainer = HBoxContainer.new()
	power_track.custom_minimum_size = Vector2(360.0, 14.0)
	power_track.add_theme_constant_override("separation", 2)
	center_box.add_child(power_track)

	_bar_team0_fill = ColorRect.new()
	_bar_team0_fill.color = Color(0.62, 0.16, 0.17)
	_bar_team0_fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar_team0_fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	power_track.add_child(_bar_team0_fill)

	_bar_team1_fill = ColorRect.new()
	_bar_team1_fill.color = Color(0.18, 0.35, 0.24)
	_bar_team1_fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar_team1_fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	power_track.add_child(_bar_team1_fill)

	var ctrl_row: HBoxContainer = HBoxContainer.new()
	ctrl_row.alignment = BoxContainer.ALIGNMENT_CENTER
	ctrl_row.add_theme_constant_override("separation", 8)
	center_box.add_child(ctrl_row)

	_lbl_timer = _make_label("00:00", 14, COLOR_TEXT_MAIN)
	_lbl_timer.custom_minimum_size = Vector2(52.0, 0.0)
	_lbl_timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ctrl_row.add_child(_lbl_timer)

	_lbl_fps = _make_label("60 FPS", 12, COLOR_TEXT_DIM)
	_lbl_fps.custom_minimum_size = Vector2(54.0, 0.0)
	_lbl_fps.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ctrl_row.add_child(_lbl_fps)

	_btn_pause = _make_button("⏸ 暂停", Vector2(78.0, 26.0), 12)
	_btn_pause.pressed.connect(func() -> void: pause_toggled.emit())
	ctrl_row.add_child(_btn_pause)

	_btn_speed = _make_button("1x 速度", Vector2(76.0, 26.0), 12)
	_btn_speed.pressed.connect(func() -> void: speed_toggled.emit())
	ctrl_row.add_child(_btn_speed)

	var btn_restart: Button = _make_button("↻ 重开", Vector2(68.0, 26.0), 12)
	btn_restart.pressed.connect(func() -> void: restart_requested.emit())
	ctrl_row.add_child(btn_restart)

	var btn_setup: Button = _make_button("⚔ 整军 (B)", Vector2(92.0, 26.0), 12)
	btn_setup.add_theme_color_override("font_color", COLOR_BORDER_GOLD)
	btn_setup.pressed.connect(func() -> void: setup_requested.emit())
	ctrl_row.add_child(btn_setup)

	_btn_scene_gen = _make_button("🗺 场景 (G)", Vector2(92.0, 26.0), 12)
	_btn_scene_gen.add_theme_color_override("font_color", COLOR_BORDER_GOLD)
	_btn_scene_gen.pressed.connect(toggle_scene_generator)
	ctrl_row.add_child(_btn_scene_gen)

	_btn_help = _make_button("? 帮助", Vector2(66.0, 26.0), 12)
	_btn_help.pressed.connect(toggle_help)
	ctrl_row.add_child(_btn_help)

	# Team 1 Info
	var t1_box: VBoxContainer = VBoxContainer.new()
	t1_box.custom_minimum_size = Vector2(165.0, 0.0)
	t1_box.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_child(t1_box)

	var t1_top: HBoxContainer = HBoxContainer.new()
	t1_box.add_child(t1_top)
	_lbl_team1_count = _make_label("112 / 112", 14, COLOR_TEXT_MAIN)
	t1_top.add_child(_lbl_team1_count)
	_lbl_team1_name = _make_label("格雷石共和国", 15, Color(0.68, 0.85, 0.72))
	_lbl_team1_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_team1_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	t1_top.add_child(_lbl_team1_name)

	_bar_team1_morale = _make_morale_bar(Color(0.36, 0.72, 0.48))
	t1_box.add_child(_bar_team1_morale)


func _build_help_card() -> void:
	_help_panel = PanelContainer.new()
	_help_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_help_panel.offset_left = -310.0
	_help_panel.offset_right = -14.0
	_help_panel.offset_top = 90.0
	_help_panel.offset_bottom = 460.0
	_help_panel.add_theme_stylebox_override("panel", _make_panel_style(COLOR_BG_DARK, COLOR_BORDER_MUTED, 2))
	_root.add_child(_help_panel)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	_help_panel.add_child(vb)

	var head: HBoxContainer = HBoxContainer.new()
	vb.add_child(head)
	var title: Label = _make_label("⚔ 战场指挥指南 (H 收起)", 14, COLOR_BORDER_GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close_btn: Button = _make_button("×", Vector2(24.0, 22.0), 12)
	close_btn.pressed.connect(toggle_help)
	head.add_child(close_btn)

	var lines: PackedStringArray = PackedStringArray([
		"• 左键点击 / 拖拽框选：选中部队 (Shift 多选)",
		"• 右键地面：移动 | 右键敌军：进攻/冲锋（右键溃逃敌军可追击阻止重整）",
		"• Shift+右键 / Shift+右键拖拽：设置连续行军/绕后包抄途径点",
		"• 右键按住拖拽地面：拉出战线宽度与朝向（显示海拔与密林/雪地/涉水）",
		"• 1-6：快选部队 | F1-F4：横列/盾墙/散兵/楔形",
		"• 云梯攻城：选步兵右键云梯架设攀登，夺城头后沿内阶杀入主堡！",
		"• Q 坚守阵线（提士气、回体力、鼓舞溃逃重整）| E 全军冲锋",
		"• G 战场生成器（切换野战/攻城、霜原雪地与林木密度）",
		"• WASD/方向键 平移 | 滚轮 缩放 | 中键/Z,X 旋转",
		"• Space 暂停 | Tab 1x/2x 加速 | R 重开",
		"• 战术提示：密林挡箭且克骑兵，雪地降速耗体力，轮换休息保持体力充沛！",
	])
	for line in lines:
		var lbl: Label = _make_label(line, 12, COLOR_TEXT_MAIN)
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vb.add_child(lbl)


func _build_siege_status_bar() -> void:
	_siege_bar_anchor = CenterContainer.new()
	_siege_bar_anchor.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_siege_bar_anchor.offset_top = 82.0
	_siege_bar_anchor.offset_bottom = 120.0
	_siege_bar_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_siege_bar_anchor.visible = false
	_root.add_child(_siege_bar_anchor)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(480.0, 34.0)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _make_panel_style(COLOR_BG_DARK, COLOR_BORDER_GOLD, 1))
	_siege_bar_anchor.add_child(panel)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 14)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(hb)

	_lbl_ladders_count = _make_label("🪜 已架云梯: 0 / 4", 13, COLOR_TEXT_MAIN)
	hb.add_child(_lbl_ladders_count)

	var sep: VSeparator = VSeparator.new()
	hb.add_child(sep)

	_lbl_keep_cap = _make_label("🚩 主堡占领: 0%", 13, COLOR_BORDER_GOLD)
	_lbl_keep_cap.custom_minimum_size = Vector2(124.0, 0.0)
	hb.add_child(_lbl_keep_cap)

	_bar_keep_cap = _make_morale_bar(Color(0.84, 0.26, 0.24))
	_bar_keep_cap.custom_minimum_size = Vector2(110.0, 10.0)
	_bar_keep_cap.value = 0.0
	hb.add_child(_bar_keep_cap)


func _set_siege_label(key: String, lbl: Label, text: String, col: Color) -> void:
	if lbl == null:
		return
	if text != String(_last_siege_texts.get(key, "")):
		_last_siege_texts[key] = text
		lbl.text = text
		lbl.add_theme_color_override("font_color", col)


func _build_elevation_pill() -> void:
	_elev_pill_panel = PanelContainer.new()
	_elev_pill_panel.visible = false
	_elev_pill_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_elev_pill_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.10, 0.09, 0.08, 0.92), COLOR_BORDER_GOLD, 1))
	_root.add_child(_elev_pill_panel)

	_elev_pill_label = _make_label("目标海拔 +0.0m", 13, COLOR_TEXT_MAIN)
	_elev_pill_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_elev_pill_panel.add_child(_elev_pill_label)


func _build_scene_generator_panel() -> void:
	_scene_gen_panel = PanelContainer.new()
	_scene_gen_panel.visible = false
	_scene_gen_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_scene_gen_panel.offset_left = 14.0
	_scene_gen_panel.offset_top = 92.0
	_scene_gen_panel.offset_right = 338.0
	_scene_gen_panel.offset_bottom = 582.0
	_scene_gen_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_scene_gen_panel.add_theme_stylebox_override("panel", _make_panel_style(COLOR_BG_DARK, COLOR_BORDER_GOLD, 2))
	_root.add_child(_scene_gen_panel)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 9)
	_scene_gen_panel.add_child(vb)

	# Header
	var head: HBoxContainer = HBoxContainer.new()
	vb.add_child(head)
	var title: Label = _make_label("🗺 战场生成器（野战 / 攻城）", 14, COLOR_BORDER_GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close_btn: Button = _make_button("×", Vector2(24.0, 22.0), 12)
	close_btn.pressed.connect(toggle_scene_generator)
	head.add_child(close_btn)

	vb.add_child(HSeparator.new())

	# 1. Mode Switcher
	vb.add_child(_make_label("战斗模式", 12, COLOR_TEXT_DIM))
	var mode_hb: HBoxContainer = HBoxContainer.new()
	mode_hb.add_theme_constant_override("separation", 8)
	vb.add_child(mode_hb)

	var mode_specs: Array[Array] = [
		["field", "⚔ 野外遭遇战"],
		["siege", "🏰 攻城突袭战"],
	]
	for ms in mode_specs:
		var mid: String = String(ms[0])
		var btn: Button = _make_button(String(ms[1]), Vector2(142.0, 32.0), 13)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(func() -> void: _set_gen_mode(mid))
		mode_hb.add_child(btn)
		_mode_buttons[mid] = btn

	# 2. Biome Selector (2-column Grid for all 5 biomes)
	vb.add_child(_make_label("地理风貌", 12, COLOR_TEXT_DIM))
	var biome_grid: GridContainer = GridContainer.new()
	biome_grid.columns = 2
	biome_grid.add_theme_constant_override("h_separation", 8)
	biome_grid.add_theme_constant_override("v_separation", 6)
	vb.add_child(biome_grid)

	var biome_specs: Array[Array] = [
		["temperate", "温带草原"],
		["highland", "格雷石山地"],
		["snow", "霜原雪地"],
		["steppe", "阿什兰荒原"],
		["desert", "日轮沙漠"],
	]
	for bs in biome_specs:
		var bid: String = String(bs[0])
		var btn: Button = _make_button(String(bs[1]), Vector2(142.0, 28.0), 12)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(func() -> void: _set_gen_biome(bid))
		biome_grid.add_child(btn)
		_biome_buttons[bid] = btn

	# 3. Terrain Ruggedness Slider
	var rug_head: HBoxContainer = HBoxContainer.new()
	vb.add_child(rug_head)
	var rug_title: Label = _make_label("地势崎岖度", 12, COLOR_TEXT_DIM)
	rug_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rug_head.add_child(rug_title)
	_lbl_rugged_val = _make_label("丘陵 (65%)", 12, COLOR_BORDER_GOLD)
	rug_head.add_child(_lbl_rugged_val)

	_slider_rugged = HSlider.new()
	_slider_rugged.min_value = 0.0
	_slider_rugged.max_value = 1.0
	_slider_rugged.step = 0.05
	_slider_rugged.value = 0.65
	_slider_rugged.value_changed.connect(_update_rugged_label)
	vb.add_child(_slider_rugged)

	# 4. Forest Density Slider
	var for_head: HBoxContainer = HBoxContainer.new()
	vb.add_child(for_head)
	var for_title: Label = _make_label("林木密度（密林挡箭·克骑兵）", 12, COLOR_TEXT_DIM)
	for_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for_head.add_child(for_title)
	_lbl_forest_val = _make_label("45%", 12, COLOR_BORDER_GOLD)
	for_head.add_child(_lbl_forest_val)

	_slider_forest = HSlider.new()
	_slider_forest.min_value = 0.0
	_slider_forest.max_value = 1.0
	_slider_forest.step = 0.05
	_slider_forest.value = 0.45
	_slider_forest.value_changed.connect(_update_forest_label)
	vb.add_child(_slider_forest)

	# 5. River Checkbox
	_chk_river = CheckBox.new()
	_chk_river.text = "🌊 生成可涉水河谷（浅滩降速）"
	_chk_river.focus_mode = Control.FOCUS_NONE
	_chk_river.add_theme_font_size_override("font_size", 12)
	_chk_river.add_theme_color_override("font_color", COLOR_TEXT_MAIN)
	vb.add_child(_chk_river)

	# 6. Numeric Seed Input + Random button
	var seed_row: HBoxContainer = HBoxContainer.new()
	seed_row.add_theme_constant_override("separation", 6)
	vb.add_child(seed_row)
	seed_row.add_child(_make_label("随机种子", 12, COLOR_TEXT_DIM))

	_edit_seed = LineEdit.new()
	_edit_seed.text = "104729"
	_edit_seed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_edit_seed.add_theme_font_size_override("font_size", 13)
	_edit_seed.add_theme_color_override("font_color", COLOR_TEXT_MAIN)
	_edit_seed.add_theme_stylebox_override("normal", _style_form_normal)
	seed_row.add_child(_edit_seed)

	var btn_rand: Button = _make_button("🎲 随机", Vector2(72.0, 28.0), 12)
	btn_rand.pressed.connect(func() -> void:
		_edit_seed.text = str(_seed_rng.randi_range(10000, 999999))
	)
	seed_row.add_child(btn_rand)

	# 7. Primary Apply & Launch Button
	var btn_apply: Button = _make_button("⚔ 应用参数并开战", Vector2(0.0, 38.0), 14)
	btn_apply.add_theme_color_override("font_color", Color(1.0, 0.88, 0.44))
	btn_apply.add_theme_stylebox_override("normal", _make_panel_style(Color(0.36, 0.24, 0.13, 0.96), COLOR_BORDER_GOLD, 2))
	btn_apply.pressed.connect(_on_apply_scene_params_pressed)
	vb.add_child(btn_apply)

	_set_gen_mode("field")
	_set_gen_biome("temperate")


func _set_gen_mode(mode_id: String) -> void:
	_gen_mode = mode_id
	for k in _mode_buttons.keys():
		var btn: Button = _mode_buttons[k] as Button
		btn.add_theme_stylebox_override("normal", _style_form_active if String(k) == _gen_mode else _style_form_normal)


func _set_gen_biome(biome_id: String) -> void:
	_gen_biome = biome_id
	for k in _biome_buttons.keys():
		var btn: Button = _biome_buttons[k] as Button
		btn.add_theme_stylebox_override("normal", _style_form_active if String(k) == _gen_biome else _style_form_normal)


func _update_rugged_label(val: float) -> void:
	if _lbl_rugged_val == null:
		return
	var desc: String = "平坦"
	if val >= 0.72:
		desc = "险峻山岭"
	elif val >= 0.32:
		desc = "丘陵"
	_lbl_rugged_val.text = "%s (%d%%)" % [desc, int(round(val * 100.0))]


func _update_forest_label(val: float) -> void:
	if _lbl_forest_val == null:
		return
	_lbl_forest_val.text = "%d%%" % int(round(val * 100.0))


func _on_apply_scene_params_pressed() -> void:
	var p: BattleSceneParams = BattleSceneParams.new()
	var parsed_seed: int = int(_edit_seed.text.strip_edges())
	if parsed_seed <= 0:
		parsed_seed = _seed_rng.randi_range(10000, 999999)
		_edit_seed.text = str(parsed_seed)
	p.seed = parsed_seed
	p.battle_mode = _gen_mode
	p.biome = _gen_biome
	p.ruggedness = clampf(_slider_rugged.value, 0.0, 1.0)
	p.forest_density = clampf(_slider_forest.value, 0.0, 1.0)
	p.has_river = _chk_river.button_pressed
	p.siege_tier = 2

	_edit_seed.release_focus()
	_scene_gen_panel.visible = false
	_btn_scene_gen.add_theme_stylebox_override("normal", _style_form_normal)
	regenerate_requested.emit(p)


func _build_callout_banner() -> void:
	_callout_anchor = CenterContainer.new()
	_callout_anchor.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_callout_anchor.offset_top = 94.0
	_callout_anchor.offset_bottom = 138.0
	_callout_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_callout_anchor)

	_callout_panel = PanelContainer.new()
	_callout_panel.visible = false
	_callout_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_callout_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.12, 0.10, 0.08, 0.88), COLOR_BORDER_GOLD, 2))
	_callout_anchor.add_child(_callout_panel)

	_callout_label = _make_label("", 18, COLOR_BORDER_GOLD)
	_callout_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_callout_panel.add_child(_callout_label)


func _build_bottom_dock() -> void:
	var bottom_vbox: VBoxContainer = VBoxContainer.new()
	bottom_vbox.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom_vbox.offset_top = -226.0
	bottom_vbox.offset_bottom = -10.0
	bottom_vbox.alignment = BoxContainer.ALIGNMENT_END
	bottom_vbox.add_theme_constant_override("separation", 8)
	bottom_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(bottom_vbox)

	# Formation & Commander Skills Bar
	var action_center: CenterContainer = CenterContainer.new()
	action_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_vbox.add_child(action_center)

	var action_panel: PanelContainer = PanelContainer.new()
	action_panel.add_theme_stylebox_override("panel", _make_panel_style(COLOR_BG_DARK, COLOR_BORDER_MUTED, 1))
	action_center.add_child(action_panel)

	var action_hbox: HBoxContainer = HBoxContainer.new()
	action_hbox.add_theme_constant_override("separation", 8)
	action_panel.add_child(action_hbox)

	var form_specs: Array[Array] = [
		["line", "[F1] 横列阵"],
		["shield_wall", "[F2] 盾墙阵"],
		["loose", "[F3] 散兵阵"],
		["wedge", "[F4] 楔形阵"],
	]
	for spec in form_specs:
		var fid: String = String(spec[0])
		var label_text: String = String(spec[1])
		var btn: Button = _make_button(label_text, Vector2(106.0, 32.0), 13)
		btn.pressed.connect(func() -> void: formation_requested.emit(fid))
		action_hbox.add_child(btn)
		_form_buttons[fid] = btn

	var sep: VSeparator = VSeparator.new()
	action_hbox.add_child(sep)

	_btn_skill_hold = _make_button("[Q] 坚守阵线", Vector2(138.0, 32.0), 13)
	_btn_skill_hold.add_theme_color_override("font_color", Color(0.95, 0.85, 0.45))
	_btn_skill_hold.pressed.connect(func() -> void: skill_requested.emit("hold"))
	action_hbox.add_child(_btn_skill_hold)

	_btn_skill_charge = _make_button("[E] 全军冲锋", Vector2(138.0, 32.0), 13)
	_btn_skill_charge.add_theme_color_override("font_color", Color(1.0, 0.56, 0.36))
	_btn_skill_charge.pressed.connect(func() -> void: skill_requested.emit("charge"))
	action_hbox.add_child(_btn_skill_charge)

	# Squad Command Cards Row
	var cards_center: CenterContainer = CenterContainer.new()
	cards_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_vbox.add_child(cards_center)

	_cards_hbox = HBoxContainer.new()
	_cards_hbox.add_theme_constant_override("separation", 10)
	_cards_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cards_center.add_child(_cards_hbox)


func _create_squad_card(
	sq: SquadSim,
	hotkey: int,
	faction_color: Color,
	trim_color: Color,
	tex: Texture2D
) -> Dictionary:
	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(150.0, 156.0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_theme_stylebox_override("panel", _make_panel_style(COLOR_BG_PANEL, COLOR_BORDER_MUTED, 1))
	_cards_hbox.add_child(panel)

	var sq_id: int = sq.id
	panel.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton:
			var mb: InputEventMouseButton = ev as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				var now: float = Time.get_ticks_msec() * 0.001
				var is_double: bool = (_last_card_click_id == sq_id and (now - _last_card_click_time) < 0.35)
				_last_card_click_id = sq_id
				_last_card_click_time = now
				squad_card_clicked.emit(sq_id, mb.shift_pressed, is_double)
	)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(vb)

	# Top faction color ribbon + hotkey + commander star
	var ribbon: HBoxContainer = HBoxContainer.new()
	ribbon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(ribbon)

	var badge: ColorRect = ColorRect.new()
	badge.custom_minimum_size = Vector2(8.0, 16.0)
	badge.color = faction_color
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ribbon.add_child(badge)

	var hk_lbl: Label = _make_label("[%d]" % hotkey, 12, trim_color)
	hk_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ribbon.add_child(hk_lbl)

	var star_text: String = " ★统帅" if sq.is_commander_squad else ""
	var unit_name: String = String(sq.unit_def.get("name_zh", sq.unit_id))
	var name_lbl: Label = _make_label(unit_name + star_text, 12, COLOR_TEXT_MAIN)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.clip_text = true
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ribbon.add_child(name_lbl)

	# Sprite thumbnail
	var thumb_wrap: CenterContainer = CenterContainer.new()
	thumb_wrap.custom_minimum_size = Vector2(0.0, 50.0)
	thumb_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(thumb_wrap)

	var thumb: TextureRect = TextureRect.new()
	thumb.custom_minimum_size = Vector2(54.0, 50.0)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	thumb.texture = tex
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	thumb_wrap.add_child(thumb)

	# Compact order / fatigue status label
	var order_lbl: Label = _make_label("驻守", 11, COLOR_TEXT_DIM)
	order_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	order_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(order_lbl)

	# Unified labeled stat bars: 兵(Red strength) + 士(Gold morale) + 体(Stamina) + 箭(Ammo, ranged only)
	var hp_row: Dictionary = _add_card_stat_bar(vb, "兵", Color(0.84, 0.26, 0.23), 7.0, 100.0, "%d/%d" % [sq.initial_count, sq.initial_count])
	var m_row: Dictionary = _add_card_stat_bar(vb, "士", Color(0.84, 0.68, 0.28), 6.0, 85.0)
	var s_row: Dictionary = _add_card_stat_bar(vb, "体", Color(0.32, 0.78, 0.62), 6.0, 100.0)

	var a_bar: ProgressBar = null
	var a_lbl: Label = null
	var ammo_is_thrown: bool = false
	var has_dual_thrown: bool = false
	if sq.is_ranged():
		var max_ammo: int = sq.get_max_ammo()
		var init_txt: String = "%d/%d" % [max_ammo, max_ammo]
		if sq.has_thrown_weapon():
			has_dual_thrown = true
			var tag_d: String = "斧" if sq.get_thrown_weapon_kind() == "throwing_axe" else "标"
			init_txt = "%s·%s%d" % [init_txt, tag_d, sq.get_max_thrown_ammo()]
		var a_row: Dictionary = _add_card_stat_bar(vb, "箭", Color(0.45, 0.72, 0.92), 6.0, 100.0, init_txt)
		a_bar = a_row["bar"] as ProgressBar
		a_lbl = a_row["val"] as Label
	elif sq.has_thrown_weapon():
		ammo_is_thrown = true
		var max_t: int = sq.get_max_thrown_ammo()
		var tag_t: String = "斧" if sq.get_thrown_weapon_kind() == "throwing_axe" else "标"
		var a_row: Dictionary = _add_card_stat_bar(vb, tag_t, Color(0.90, 0.68, 0.34), 6.0, 100.0, "%d/%d" % [max_t, max_t])
		a_bar = a_row["bar"] as ProgressBar
		a_lbl = a_row["val"] as Label

	return {
		"panel": panel,
		"strength": hp_row["bar"] as ProgressBar,
		"count": hp_row["val"] as Label,
		"order": order_lbl,
		"morale": m_row["bar"] as ProgressBar,
		"stamina": s_row["bar"] as ProgressBar,
		"ammo_bar": a_bar,
		"ammo_lbl": a_lbl,
		"ammo_is_thrown": ammo_is_thrown,
		"has_dual_thrown": has_dual_thrown,
		"last_ammo_txt": "",
	}


func _add_card_stat_bar(
	parent: VBoxContainer,
	tag_text: String,
	fill_color: Color,
	bar_h: float,
	init_val: float,
	right_text: String = ""
) -> Dictionary:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(row)

	var tag: Label = _make_label(tag_text, 10, fill_color.lightened(0.25))
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(tag)

	var pb: ProgressBar = _make_morale_bar(fill_color)
	pb.custom_minimum_size = Vector2(0.0, bar_h)
	pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pb.value = init_val
	pb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(pb)

	var val_lbl: Label = null
	if not right_text.is_empty():
		val_lbl = _make_label(right_text, 10, fill_color.lightened(0.35))
		val_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(val_lbl)

	return {"bar": pb, "val": val_lbl}


func _build_result_modal() -> void:
	_result_backdrop = ColorRect.new()
	_result_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_backdrop.color = Color(0.04, 0.03, 0.03, 0.72)
	_result_backdrop.visible = false
	_result_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_result_backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_backdrop.add_child(center)

	var modal: PanelContainer = PanelContainer.new()
	modal.custom_minimum_size = Vector2(720.0, 440.0)
	modal.add_theme_stylebox_override("panel", _make_panel_style(Color(0.13, 0.11, 0.09, 0.97), COLOR_BORDER_GOLD, 3))
	center.add_child(modal)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	modal.add_child(vb)

	_result_title = _make_label("战斗结束", 26, COLOR_BORDER_GOLD)
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_result_title)

	_result_summary = _make_label("", 14, COLOR_TEXT_MAIN)
	_result_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_result_summary)

	var sep: HSeparator = HSeparator.new()
	vb.add_child(sep)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0.0, 210.0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(scroll)

	_result_rows_vbox = VBoxContainer.new()
	_result_rows_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_result_rows_vbox.add_theme_constant_override("separation", 6)
	scroll.add_child(_result_rows_vbox)

	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 14)
	vb.add_child(btn_row)

	var btn_again: Button = _make_button("⚔ 再来一局 (R)", Vector2(185.0, 42.0), 15)
	btn_again.add_theme_color_override("font_color", COLOR_BORDER_GOLD)
	btn_again.pressed.connect(func() -> void: restart_requested.emit())
	btn_row.add_child(btn_again)

	var btn_reconfig: Button = _make_button("🛡 重新选阵营/配兵 (B)", Vector2(215.0, 42.0), 15)
	btn_reconfig.pressed.connect(func() -> void: setup_requested.emit())
	btn_row.add_child(btn_reconfig)


func _add_result_row(c1: String, c2: String, c3: String, c4: String, c5: String, c6: String, is_header: bool) -> void:
	var hb: HBoxContainer = HBoxContainer.new()
	hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_result_rows_vbox.add_child(hb)

	var col_color: Color = COLOR_BORDER_GOLD if is_header else COLOR_TEXT_MAIN
	var fsize: int = 14 if is_header else 13
	var widths: Array[float] = [220.0, 100.0, 75.0, 75.0, 75.0, 95.0]
	var texts: Array[String] = [c1, c2, c3, c4, c5, c6]
	for i in range(6):
		var lbl: Label = _make_label(texts[i], fsize, col_color)
		lbl.custom_minimum_size = Vector2(widths[i], 0.0)
		if i > 0:
			lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hb.add_child(lbl)


func _make_label(text: String, font_size: int, color: Color) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	return lbl


func _make_button(text: String, min_size: Vector2, font_size: int) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	btn.custom_minimum_size = min_size
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", COLOR_TEXT_MAIN)
	btn.add_theme_stylebox_override("normal", _make_panel_style(COLOR_BG_PANEL, COLOR_BORDER_MUTED, 1))
	btn.add_theme_stylebox_override("hover", _make_panel_style(Color(0.25, 0.21, 0.16, 0.96), COLOR_BORDER_GOLD, 2))
	btn.add_theme_stylebox_override("pressed", _make_panel_style(Color(0.32, 0.26, 0.16, 0.98), COLOR_BORDER_GOLD, 2))
	btn.add_theme_stylebox_override("disabled", _make_panel_style(Color(0.12, 0.11, 0.10, 0.72), Color(0.28, 0.25, 0.22, 0.6), 1))
	return btn


func _make_morale_bar(fill_color: Color) -> ProgressBar:
	var pb: ProgressBar = ProgressBar.new()
	pb.min_value = 0.0
	pb.max_value = 100.0
	pb.value = 85.0
	pb.show_percentage = false
	pb.custom_minimum_size = Vector2(0.0, 9.0)

	var bg: StyleBoxFlat = StyleBoxFlat.new()
	bg.bg_color = Color(0.08, 0.07, 0.06, 0.95)
	bg.corner_radius_top_left = 2
	bg.corner_radius_top_right = 2
	bg.corner_radius_bottom_left = 2
	bg.corner_radius_bottom_right = 2
	pb.add_theme_stylebox_override("background", bg)

	var fg: StyleBoxFlat = _make_bar_fill_style(fill_color)
	pb.add_theme_stylebox_override("fill", fg)
	return pb


func _make_bar_fill_style(fill_color: Color) -> StyleBoxFlat:
	var fg: StyleBoxFlat = StyleBoxFlat.new()
	fg.bg_color = fill_color
	fg.corner_radius_top_left = 2
	fg.corner_radius_top_right = 2
	fg.corner_radius_bottom_left = 2
	fg.corner_radius_bottom_right = 2
	return fg


func _make_panel_style(bg_color: Color, border_color: Color, border_w: int) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg_color
	sb.border_color = border_color
	sb.border_width_left = border_w
	sb.border_width_right = border_w
	sb.border_width_top = border_w
	sb.border_width_bottom = border_w
	sb.corner_radius_top_left = 4
	sb.corner_radius_top_right = 4
	sb.corner_radius_bottom_left = 4
	sb.corner_radius_bottom_right = 4
	sb.content_margin_left = 8.0
	sb.content_margin_right = 8.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 6.0
	return sb
