class_name BattleHUD
extends CanvasLayer
## Clean Medieval RTS HUD built procedurally in GDScript.
## Includes Top War Balance Bar, Bottom Squad Command Cards, Formation & Commander Skill Bar,
## Toggleable Controls Help Card, Box-Selection Marquee Overlay, Callout Banner, and Result Modal.

signal squad_card_clicked(squad_id: int, shift_held: bool, double_click: bool)
signal formation_requested(formation_id: String)
signal pause_toggled()
signal speed_toggled()
signal conclude_pursuit_requested()
signal mute_toggled()
signal restart_requested()
signal setup_requested()
signal custom_battle_requested(
	params: BattleSceneParams,
	team0_faction: String,
	team0_roster: Array[Dictionary],
	team1_faction: String,
	team1_roster: Array[Dictionary]
)
signal setup_cancelled()
signal minimap_camera_requested(world_xz: Vector2)
signal minimap_order_requested(world_xz: Vector2, shift_held: bool)
signal return_to_campaign_requested()
signal retreat_to_campaign_requested()
signal main_menu_requested()
signal ai_takeover_toggled()
signal tutorial_toggle_requested()
signal tutorial_finished(track: String)
signal settings_requested()
signal settings_closed()
signal sfx_mute_changed(muted: bool)
signal npc_ai_difficulty_changed(tier: int)

const COLOR_BG_DARK: Color = UITheme.BG_DARK
const COLOR_BG_PANEL: Color = UITheme.BG_PANEL
const COLOR_BORDER_GOLD: Color = UITheme.GOLD
const COLOR_BORDER_MUTED: Color = UITheme.BORDER_MUTED
const COLOR_TEXT_MAIN: Color = UITheme.TEXT_MAIN
const COLOR_TEXT_DIM: Color = UITheme.TEXT_DIM
# Stat bar pigments: earthy, low-saturation (blood, ochre, verdigris, steel).
const BAR_STRENGTH: Color = Color(0.62, 0.20, 0.16)
const BAR_MORALE: Color = Color(0.72, 0.57, 0.27)
const BAR_STAMINA: Color = Color(0.38, 0.55, 0.45)
const BAR_AMMO: Color = Color(0.45, 0.54, 0.62)
const BAR_THROWN: Color = Color(0.66, 0.50, 0.30)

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
var _btn_end_pursuit: Button
var _btn_ai_takeover: Button
var _btn_restart: Button
var _btn_setup: Button
var _btn_campaign_retreat: Button
var _btn_main_menu: Button
var _btn_help: Button
var _btn_tutorial: Button
var _btn_mute: Button
var _btn_settings: Button
var _btn_result_again: Button
var _btn_result_reconfig: Button
var _btn_result_campaign: Button
var _btn_result_menu: Button
var _menu_pulse_timer: float = 0.0
var _tut_highlight: TutorialHighlightOverlay
var _is_campaign_mode: bool = false
var _retreat_confirm_timer: float = 0.0
var _withdraw_block_reason: String = ""
var _team0_base_name: String = "奥瑞恩王国"
var _team0_pri_color: Color = Color(0.62, 0.16, 0.17)
var _team0_sec_color: Color = Color(0.83, 0.64, 0.22)
var _last_ai_takeover_tier: int = -1

# Siege mode compact status bar (shown only when world.siege_layout != null)
var _siege_bar_anchor: CenterContainer
var _lbl_ladders_count: Label
var _lbl_gate: Label
var _lbl_keep_cap: Label
var _bar_keep_cap: ProgressBar
var _last_siege_texts: Dictionary = {}

# Right-click formation drag elevation readout pill
var _elev_pill_panel: PanelContainer
var _elev_pill_label: Label
var _last_elev_pill_text: String = ""

# Cached reusable StyleBoxes (eliminates per-frame StyleBoxFlat allocations & layout invalidation)
var _style_form_normal: StyleBox
var _style_form_normal_hover: StyleBox
var _style_form_active: StyleBox
var _style_form_active_hover: StyleBox
var _style_card_normal: StyleBox
var _style_card_hover: StyleBox
var _style_card_selected: StyleBox
var _style_card_routing: StyleBox
var _style_card_dead: StyleBox
var _style_stamina_fresh: StyleBox
var _style_stamina_tired: StyleBox
var _style_stamina_exhausted: StyleBox
var _last_active_form: String = "__init__"

# Help card, Tutorial guide & Battlefield Minimap
var _help_panel: PanelContainer
var _help_lines_vbox: VBoxContainer
var tutorial_panel: TutorialGuidePanel
var _minimap: BattleMinimap

# Toast callout
var _callout_anchor: CenterContainer
var _callout_panel: PanelContainer
var _callout_label: Label
var _callout_timer: float = 0.0

# Bottom action bar
var _form_buttons: Dictionary = {} # form_id -> Button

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
var _settings_modal: GameSettingsModal


func _ready() -> void:
	layer = 10
	_style_form_normal = _make_uniform_box_style(COLOR_BG_PANEL, COLOR_BORDER_MUTED, 1, 10.0, 4.0)
	_style_form_normal.framed = false
	_style_form_normal_hover = _make_uniform_box_style(COLOR_BG_PANEL.lightened(0.08), COLOR_BORDER_GOLD.darkened(0.15), 1, 10.0, 4.0)
	_style_form_normal_hover.framed = false
	_style_form_active = _make_uniform_box_style(Color(0.32, 0.25, 0.14, 0.96), COLOR_BORDER_GOLD, 2, 10.0, 4.0, COLOR_BORDER_GOLD)
	_style_form_active.framed = false
	_style_form_active_hover = _make_uniform_box_style(Color(0.38, 0.30, 0.17, 0.98), COLOR_BORDER_GOLD.lightened(0.14), 2, 10.0, 4.0, COLOR_BORDER_GOLD.lightened(0.14))
	_style_form_active_hover.framed = false
	_style_card_normal = _make_uniform_box_style(COLOR_BG_PANEL, COLOR_BORDER_MUTED, 1, 10.0, 7.0)
	_style_card_hover = _make_uniform_box_style(Color(0.22, 0.18, 0.13, 0.96), COLOR_BORDER_GOLD.darkened(0.16), 2, 10.0, 7.0)
	_style_card_selected = _make_uniform_box_style(Color(0.28, 0.22, 0.13, 0.98), COLOR_BORDER_GOLD, 2, 10.0, 7.0, COLOR_BORDER_GOLD.lightened(0.16))
	_style_card_routing = _make_uniform_box_style(Color(0.28, 0.14, 0.14, 0.94), Color(0.92, 0.88, 0.82, 0.95), 2, 10.0, 7.0, Color(0.92, 0.88, 0.82, 0.90))
	_style_card_dead = _make_uniform_box_style(Color(0.10, 0.09, 0.09, 0.65), COLOR_BORDER_MUTED, 1, 10.0, 7.0)
	_style_stamina_fresh = _make_bar_fill_style(BAR_STAMINA)
	_style_stamina_tired = _make_bar_fill_style(Color(0.72, 0.54, 0.24))
	_style_stamina_exhausted = _make_bar_fill_style(Color(0.66, 0.24, 0.18))
	_build_ui()


func _process(delta: float) -> void:
	if _callout_timer > 0.0:
		_callout_timer -= delta
		if _callout_timer <= 0.0:
			_callout_panel.visible = false
		elif _callout_timer < 0.5:
			_callout_panel.modulate.a = clampf(_callout_timer / 0.5, 0.0, 1.0)
	if _retreat_confirm_timer > 0.0:
		_retreat_confirm_timer -= delta
		if _retreat_confirm_timer <= 0.0 and _btn_campaign_retreat != null:
			_btn_campaign_retreat.text = "撤退回大地图"
			_btn_campaign_retreat.add_theme_color_override("font_color", Color(0.98, 0.72, 0.36))
	if _menu_pulse_timer > 0.0:
		_menu_pulse_timer -= delta
		var glow: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.007)
		for b in [_btn_main_menu, _btn_result_menu]:
			if b != null:
				b.modulate = Color(1.0, 1.0, 1.0).lerp(Color(1.35, 1.15, 0.7), glow) if _menu_pulse_timer > 0.0 else Color.WHITE
				b.add_theme_color_override("font_color", COLOR_BORDER_GOLD if _menu_pulse_timer > 0.0 else COLOR_TEXT_MAIN)


## Tutorial attention marks. Keys: btn_pause, btn_speed, btn_ai, btn_main_menu, minimap, cards,
## formation_bar, formation:<form_id>, card:<squad_id>. Unknown keys are ignored.
func set_tutorial_highlights(keys: Array[String]) -> void:
	if _tut_highlight == null:
		return
	var targets: Array[Control] = []
	for k in keys:
		var c: Control = _resolve_highlight_key(k)
		if c != null:
			targets.append(c)
	_tut_highlight.set_targets(targets)


func _resolve_highlight_key(key: String) -> Control:
	match key:
		"btn_pause":
			return _btn_pause
		"btn_speed":
			return _btn_speed
		"btn_ai":
			return _btn_ai_takeover
		"btn_main_menu":
			return _btn_main_menu
		"minimap":
			return _minimap
		"cards":
			return _cards_hbox
		"formation_bar":
			return (_form_buttons.values()[0] as Control).get_parent() as Control if not _form_buttons.is_empty() else null
	if key.begins_with("formation:"):
		return _form_buttons.get(key.substr(10), null) as Control
	if key.begins_with("card:"):
		var w: Dictionary = _card_widgets.get(int(key.substr(5)), {}) as Dictionary
		return w.get("panel", null) as Control
	return null


## Draws the eye to the "主菜单" buttons (top-right strip and result window) for a while,
## e.g. after the standalone battle tutorial is finished.
func pulse_main_menu_button(seconds: float = 10.0) -> void:
	_menu_pulse_timer = seconds


func show_callout(text: String, accent_color: Color = COLOR_BORDER_GOLD, duration: float = 2.6) -> void:
	_callout_label.text = text
	# Callers pass bright signal colours; pull them toward parchment white so they read as ink, not neon.
	var tone: Color = accent_color.lerp(COLOR_TEXT_MAIN, 0.6)
	_callout_label.add_theme_color_override("font_color", tone)
	_callout_panel.visible = true
	_callout_panel.modulate.a = 1.0
	_callout_timer = duration


func set_box_select(active: bool, rect: Rect2 = Rect2()) -> void:
	_box_overlay.active = active
	_box_overlay.rect = rect
	_box_overlay.queue_redraw()


func toggle_help() -> void:
	_help_panel.visible = not _help_panel.visible
	if _help_panel.visible and GameSession.tutorial.active and GameSession.tutorial.track == "battle":
		GameSession.tutorial.collapsed = true
		if tutorial_panel != null:
			tutorial_panel.refresh()


func sync_tutorial_overlay() -> void:
	var tut_on: bool = GameSession.tutorial.active and GameSession.tutorial.track == "battle"
	if tut_on and not GameSession.tutorial.collapsed and _help_panel != null:
		_help_panel.visible = false
	if tutorial_panel != null:
		tutorial_panel.set_top_offset(92.0)
		if is_pre_battle_open() or is_settings_open():
			tutorial_panel.visible = false
		else:
			tutorial_panel.set_compact_mode(is_result_modal_open())
			tutorial_panel.refresh()
	if _tut_highlight != null:
		_tut_highlight.visible = not (is_pre_battle_open() or is_result_modal_open() or is_settings_open())
	if _btn_tutorial != null:
		_btn_tutorial.add_theme_color_override("font_color", UITheme.ACCENT_GOOD if tut_on else COLOR_TEXT_MAIN)


func is_help_open() -> bool:
	return _help_panel != null and _help_panel.visible


func toggle_minimap() -> void:
	if _minimap != null:
		_minimap.toggle_collapsed()


func refresh_minimap(world: BattleWorld, camera: RTSCamera, selected_ids: Array[int]) -> void:
	if _minimap != null:
		_minimap.refresh(world, camera, selected_ids)


func set_drag_elevation_pill(
	active: bool,
	screen_pos: Vector2 = Vector2.ZERO,
	elev_m: float = 0.0,
	tag: String = "",
	tag_color: Color = COLOR_TEXT_MAIN
) -> void:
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
		_elev_pill_label.add_theme_color_override("font_color", tag_color)

	var vp_size: Vector2 = get_viewport().get_visible_rect().size
	var pill_w: float = maxf(165.0, _elev_pill_panel.size.x)
	var px: float = clampf(screen_pos.x + 18.0, 10.0, maxf(10.0, vp_size.x - pill_w - 14.0))
	var py: float = clampf(screen_pos.y - 42.0, 92.0, maxf(92.0, vp_size.y - 210.0))
	_elev_pill_panel.position = Vector2(px, py)


func hide_result_modal() -> void:
	_result_backdrop.visible = false
	sync_tutorial_overlay()


func is_result_modal_open() -> bool:
	return _result_backdrop != null and _result_backdrop.visible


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
		sync_tutorial_overlay()


func close_pre_battle() -> void:
	if _pre_battle_panel != null:
		_pre_battle_panel.close_panel()
		sync_tutorial_overlay()


func is_pre_battle_open() -> bool:
	return _pre_battle_panel != null and _pre_battle_panel.visible


func open_settings_modal() -> void:
	if _settings_modal != null:
		_settings_modal.open_modal(GameSettingsModal.TAB_AUDIO, "返回战场 (Esc)")
		sync_tutorial_overlay()


func close_settings_modal() -> void:
	if _settings_modal != null and _settings_modal.visible:
		_settings_modal.close_modal()


func is_settings_open() -> bool:
	return _settings_modal != null and _settings_modal.visible


func set_muted(is_muted: bool) -> void:
	if _btn_mute != null:
		_btn_mute.text = "静音" if is_muted else "音效"
		_btn_mute.add_theme_color_override("font_color", COLOR_TEXT_DIM if is_muted else COLOR_TEXT_MAIN)


func setup_for_battle(world: BattleWorld, unit_textures: Dictionary) -> void:
	hide_result_modal()
	set_drag_elevation_pill(false)
	_last_active_form = "__init__"
	_last_siege_texts.clear()

	var is_siege: bool = world.siege_layout != null or world.village_layout != null
	if _siege_bar_anchor != null:
		_siege_bar_anchor.visible = is_siege
	if _callout_anchor != null:
		_callout_anchor.offset_top = 128.0 if is_siege else 94.0
		_callout_anchor.offset_bottom = 172.0 if is_siege else 138.0

	# Faction headers & resolved anti-collision team colors
	var f0_id: String = String(world.setup.team_factions.get(0, "aurelia"))
	var f1_id: String = String(world.setup.team_factions.get(1, "greystone"))
	var f0: Dictionary = world.registry.get_faction(f0_id)
	var f1: Dictionary = world.registry.get_faction(f1_id)

	var team_colors: Dictionary = BattleSetup.resolve_team_colors(world.registry, world.setup)
	var c0_dict: Dictionary = team_colors[0] as Dictionary
	var c1_dict: Dictionary = team_colors[1] as Dictionary
	var c0: Color = c0_dict["primary"] as Color
	var c1: Color = c1_dict["primary"] as Color
	var c0_sec: Color = c0_dict["secondary"] as Color
	var c1_sec: Color = c1_dict["secondary"] as Color
	var c0_bar: Color = c0.lightened(0.09) if c0.get_luminance() < 0.16 else c0
	var c1_bar: Color = c1.lightened(0.09) if c1.get_luminance() < 0.16 else c1

	var t0_name: String = String(world.setup.team_display_names.get(0, "")).strip_edges()
	if t0_name.is_empty():
		t0_name = String(f0.get("name_zh", "奥瑞恩王国"))
	var t1_name: String = String(world.setup.team_display_names.get(1, "")).strip_edges()
	if t1_name.is_empty():
		t1_name = String(f1.get("name_zh", "格雷石共和国"))
	_team0_base_name = t0_name
	_team0_pri_color = c0
	_team0_sec_color = c0_sec
	_last_ai_takeover_tier = -1
	# Names stay whole: the AI tier lives in the tooltip (and on the AI-takeover button), not in the name.
	_lbl_team0_name.text = t0_name
	_lbl_team1_name.text = t1_name
	_lbl_team0_name.tooltip_text = t0_name
	_lbl_team1_name.tooltip_text = t1_name + ("（敌军 AI：%s）" % world.get_ai_difficulty_label(1) if world.get_ai_difficulty(1) > 0 else "")
	_lbl_team0_name.mouse_filter = Control.MOUSE_FILTER_PASS
	_lbl_team1_name.mouse_filter = Control.MOUSE_FILTER_PASS
	_lbl_team0_name.add_theme_color_override("font_color", c0_sec.lerp(Color.WHITE, 0.15))
	_lbl_team1_name.add_theme_color_override("font_color", c1_sec.lerp(Color.WHITE, 0.25))
	_bar_team0_fill.color = c0_bar
	_bar_team1_fill.color = c1_bar
	_bar_team0_morale.add_theme_stylebox_override("fill", _make_bar_fill_style(c0_sec))
	_bar_team1_morale.add_theme_stylebox_override("fill", _make_bar_fill_style(c1_sec.lerp(c1, 0.35)))
	if _bar_keep_cap != null:
		_bar_keep_cap.add_theme_stylebox_override("fill", _make_bar_fill_style(c0.lerp(c0_sec, 0.25)))

	if _minimap != null:
		_minimap.setup_for_battle(world)

	# Rebuild player squad command cards
	for child in _cards_hbox.get_children():
		child.queue_free()
	_card_widgets.clear()

	var team0_sq_count: int = 0
	for sq_c in world.squads:
		if sq_c.team == 0 and not sq_c.is_allied_ai:
			team0_sq_count += 1
	var card_width: float = 114.0 if team0_sq_count > 9 else (132.0 if team0_sq_count > 6 else 150.0)

	var hotkey_idx: int = 1
	for sq in world.squads:
		if sq.team != 0 or sq.is_allied_ai:
			continue
		var tex: Texture2D = unit_textures.get(sq.unit_id, null) as Texture2D
		var card_info: Dictionary = _create_squad_card(sq, hotkey_idx, c0, c0_sec, tex, card_width)
		_card_widgets[sq.id] = card_info
		hotkey_idx += 1


func add_reinforcement_squad_cards(
	_world: BattleWorld,
	new_squads: Array[SquadSim],
	unit_textures: Dictionary
) -> void:
	var added_any: bool = false
	for sq in new_squads:
		if sq == null or sq.team != 0 or sq.is_allied_ai or _card_widgets.has(sq.id):
			continue
		var hotkey_idx: int = _card_widgets.size() + 1
		var tex: Texture2D = unit_textures.get(sq.unit_id, null) as Texture2D
		var card_info: Dictionary = _create_squad_card(sq, hotkey_idx, _team0_pri_color, _team0_sec_color, tex, 132.0)
		_card_widgets[sq.id] = card_info
		added_any = true
	if added_any:
		var total_cards: int = _card_widgets.size()
		var target_w: float = 104.0 if total_cards > 11 else (114.0 if total_cards > 9 else (132.0 if total_cards > 6 else 150.0))
		for w_var in _card_widgets.values():
			var w: Dictionary = w_var as Dictionary
			var p: PanelContainer = w.get("panel", null) as PanelContainer
			if p != null:
				p.custom_minimum_size = Vector2(target_w, 164.0)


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
	var t0_pending: int = world.get_pending_reinforcement_count(0)
	var t1_pending: int = world.get_pending_reinforcement_count(1)
	var total_alive: int = maxi(1, t0_alive + t1_alive)

	_lbl_team0_count.text = ("%d/%d (+%d援)" % [t0_alive, t0_init, t0_pending]) if t0_pending > 0 else ("%d / %d" % [t0_alive, t0_init])
	_lbl_team1_count.text = ("%d/%d (+%d援)" % [t1_alive, t1_init, t1_pending]) if t1_pending > 0 else ("%d / %d" % [t1_alive, t1_init])

	var ratio_0: float = float(t0_alive) / float(total_alive)
	_bar_team0_fill.size_flags_stretch_ratio = maxf(0.02, ratio_0)
	_bar_team1_fill.size_flags_stretch_ratio = maxf(0.02, 1.0 - ratio_0)

	_bar_team0_morale.value = world.get_team_average_morale(0)
	_bar_team1_morale.value = world.get_team_average_morale(1)

	var mins: int = int(world.elapsed_time) / 60
	var secs: int = int(world.elapsed_time) % 60
	_lbl_timer.text = "%02d:%02d" % [mins, secs]
	_lbl_fps.text = "%d FPS" % Engine.get_frames_per_second()
	_btn_pause.text = "▶ 继续" if paused else "暂停"
	_btn_speed.text = "2x 速度" if time_scale > 1.5 else "1x 速度"
	if _btn_end_pursuit != null:
		var can_end_pursuit: bool = world.can_conclude_pursuit_victory()
		_btn_end_pursuit.visible = can_end_pursuit
		if can_end_pursuit:
			_btn_end_pursuit.text = "结束追击 (%d逃)" % world.get_team_alive_count(1)

	var t0_ai_tier: int = world.get_ai_difficulty(0)
	if t0_ai_tier != _last_ai_takeover_tier:
		_last_ai_takeover_tier = t0_ai_tier
		var ai_on: bool = t0_ai_tier > 0
		var sp: BattleSceneParams = world.setup.scene_params if world.setup != null else null
		var avail_tier: int = 4
		if sp != null:
			avail_tier = sp.team0_ai_tier if sp.team0_ai_tier > 0 else sp.team0_ai_takeover_tier
		if _btn_ai_takeover != null:
			if ai_on:
				_btn_ai_takeover.text = "取消接管 (G)"
				_btn_ai_takeover.add_theme_color_override("font_color", COLOR_BORDER_GOLD)
			elif avail_tier <= 0:
				_btn_ai_takeover.text = "AI接管 (未解锁)"
				_btn_ai_takeover.add_theme_color_override("font_color", COLOR_TEXT_DIM)
			else:
				_btn_ai_takeover.text = "AI接管·T%d (G)" % avail_tier
				_btn_ai_takeover.add_theme_color_override("font_color", COLOR_TEXT_MAIN)
			var lock_r: String = sp.team0_ai_lock_reason_zh if sp != null else ""
			var cmd_h: String = sp.team0_ai_commander_hint_zh if sp != null else ""
			if avail_tier <= 0 and not lock_r.is_empty():
				_btn_ai_takeover.tooltip_text = "AI 接管未解锁：%s" % lock_r
			elif not cmd_h.is_empty():
				_btn_ai_takeover.tooltip_text = "快捷键 G：%s" % cmd_h
			else:
				_btn_ai_takeover.tooltip_text = "快捷键 G：交由战术 AI 接管我方全军，或收回指挥权"
		_lbl_team0_name.text = ("%s（AI）" % _team0_base_name) if ai_on else _team0_base_name


func _refresh_siege_bar(world: BattleWorld) -> void:
	if _siege_bar_anchor == null:
		return
	if world.village_layout != null:
		var village: VillageLayout = world.village_layout
		_siege_bar_anchor.visible = true
		_lbl_gate.visible = false
		var intact: int = 0
		for barricade in village.barricades:
			intact += int(not barricade.destroyed)
		_set_siege_label("ladders", _lbl_ladders_count, "路障 %d/%d" % [intact, village.barricades.size()], COLOR_TEXT_MAIN)
		var side: String = "敌军" if village.attacker_team == 1 else ""
		_set_siege_label("keep", _lbl_keep_cap, "%s%s%s: %d%%" % [side, village.objective_name_zh, "争夺" if village.contested else "占领",
			roundi(village.progress * 100.0)], COLOR_BORDER_GOLD)
		_bar_keep_cap.value = village.progress * 100.0
		return
	if world.siege_layout == null:
		_siege_bar_anchor.visible = false
		return

	var siege: SiegeLayout = world.siege_layout
	_siege_bar_anchor.visible = true

	var raised_cnt: int = siege.ladders_raised_count
	_set_siege_label("ladders", _lbl_ladders_count, "已架云梯: %d / %d" % [raised_cnt, siege.ladder_xs.size()], Color(1.0, 0.86, 0.36) if raised_cnt > 0 else COLOR_TEXT_MAIN)

	var progress: float = siege.capture_progress
	var title: String = siege.objective_name_zh + ("争夺" if siege.capture_contested else "占领")
	if not siege.can_capture_keep():
		progress = float(siege.wall_capture_progress.max())
		title = "城墙夺取"
	var cap_pct: int = roundi(progress * 100.0)
	if world.is_empty_fort_capture_pending():
		var rem_s: int = ceili(world.get_empty_fort_surrender_remaining())
		var obj_hint: String = siege.objective_name_zh if siege.can_capture_keep() else ("城墙/%s" % siege.objective_name_zh)
		_set_siege_label("keep", _lbl_keep_cap, "守军已全灭 — 占领%s以结束攻城（%d%% · %ds）" % [obj_hint, cap_pct, rem_s], Color(1.0, 0.86, 0.36))
	else:
		_set_siege_label("keep", _lbl_keep_cap, "%s: %d%%" % [title, cap_pct],
			Color(1.0, 0.78, 0.32) if (siege.capture_contested or cap_pct >= 50) else COLOR_BORDER_GOLD)
	_bar_keep_cap.value = progress * 100.0

	_lbl_gate.visible = siege.gate_max_hp > 0.0
	if _lbl_gate.visible:
		var gate_pct: int = ceili(siege.gate_hp / siege.gate_max_hp * 100.0)
		var gate_text: String = "城门已破" if siege.is_gate_breached() else "城门 %d%% · 步兵靠近破门" % gate_pct
		_set_siege_label("gate", _lbl_gate, gate_text, COLOR_BORDER_GOLD)


func _refresh_action_bar(world: BattleWorld, selected_ids: Array[int]) -> void:
	var active_form: String = ""
	for sid in selected_ids:
		var sq: SquadSim = world.get_squad(sid)
		if sq != null and sq.team == 0 and not sq.is_allied_ai and sq.get_fighting_count() > 0:
			active_form = sq.formation_id
			break

	if active_form != _last_active_form:
		_last_active_form = active_form
		for fid in _form_buttons.keys():
			var btn: Button = _form_buttons[fid] as Button
			var is_act: bool = String(fid) == active_form
			btn.add_theme_stylebox_override("normal", _style_form_active if is_act else _style_form_normal)
			btn.add_theme_stylebox_override("hover", _style_form_active_hover if is_act else _style_form_normal_hover)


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
		if sq.is_hero_squad:
			lbl_count.text = "%.0f/%.0f" % [sq.get_hero_hp(), sq.get_hero_max_hp()]
			bar_strength.value = clampf(sq.get_hero_hp_ratio() * 100.0, 0.0, 100.0)
		else:
			lbl_count.text = "%d/%d" % [alive_n, sq.initial_count]
			bar_strength.value = clampf(float(alive_n) / float(maxi(1, sq.initial_count)) * 100.0, 0.0, 100.0)
		if sq.is_mixed:
			var comp_tip: String = sq.get_composition_tooltip_zh()
			if comp_tip != String(w.get("last_comp_tip", "")):
				w["last_comp_tip"] = comp_tip
				panel.tooltip_text = comp_tip

		var f_tier: int = sq.get_fatigue_tier()
		var is_routing: bool = (sq.order == SquadSim.Order.ROUTING)
		if sq.is_hero_squad and alive_n <= 0:
			lbl_order.text = "重伤撤离"
		else:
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

		var is_hovered: bool = bool(w.get("hovered", false))
		var visual_state: int = 3 if alive_n <= 0 else (2 if is_routing else (1 if selected_ids.has(sq_id) else (4 if is_hovered else 0)))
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
				4:
					panel.add_theme_stylebox_override("panel", _style_card_hover)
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
	var f0_name: String = String(result.team_display_names.get(0, "")).strip_edges()
	if f0_name.is_empty():
		f0_name = String(registry.get_faction(f0_id).get("name_zh", "奥瑞恩王国"))
	var f1_name: String = String(result.team_display_names.get(1, "")).strip_edges()
	if f1_name.is_empty():
		f1_name = String(registry.get_faction(f1_id).get("name_zh", "格雷石共和国"))

	if result.winner_team == 0:
		_result_title.text = "战斗胜利 — %s" % f0_name
		_result_title.add_theme_color_override("font_color", Color(0.95, 0.80, 0.36))
	elif result.winner_team == 1:
		_result_title.text = "战斗失利 — %s 胜出" % f1_name
		_result_title.add_theme_color_override("font_color", Color(0.90, 0.38, 0.35))
	else:
		_result_title.text = "平局"
		_result_title.add_theme_color_override("font_color", COLOR_TEXT_MAIN)

	var t0: Dictionary = result.player_totals if not result.player_totals.is_empty() else (result.team_totals.get(0, {}) as Dictionary)
	var t1: Dictionary = result.team_totals.get(1, {}) as Dictionary
	var mins: int = int(result.elapsed_time) / 60
	var secs: int = int(result.elapsed_time) % 60
	var xp_label: String = "预估经验" if _is_campaign_mode else "获得经验"

	var extras: PackedStringArray = PackedStringArray()
	var h_init: int = int(t0.get("hero_initial", 0))
	if h_init > 0:
		extras.append("英雄 %d/%d" % [int(t0.get("hero_survivors", 0)), h_init])
	var a_init: int = int(t0.get("ally_initial", 0))
	if a_init > 0:
		extras.append("友军 %d/%d" % [int(t0.get("ally_survivors", 0)), a_init])
	var res_cnt: int = int(t0.get("reserve_count", 0))
	if res_cnt > 0:
		extras.append("未登场预备队 %d" % res_cnt)
	var extra_suffix: String = ("  [" + " · ".join(extras) + "]") if not extras.is_empty() else ""

	_result_summary.text = (
		"战斗耗时 %02d:%02d   |   我军生还 %d/%d（阵亡 %d · 溃逃 %d · 击杀 %d · %s +%d XP）%s\n"
		+ "敌军（%s）生还 %d/%d（阵亡 %d · 溃逃 %d · 击杀 %d）"
	) % [
		mins, secs,
		int(t0.get("survivors", 0)), int(t0.get("initial", 0)),
		int(t0.get("casualties", 0)), int(t0.get("routed", 0)),
		int(t0.get("kills", 0)), xp_label, int(t0.get("xp", 0)),
		extra_suffix,
		f1_name,
		int(t1.get("survivors", 0)), int(t1.get("initial", 0)),
		int(t1.get("casualties", 0)), int(t1.get("routed", 0)),
		int(t1.get("kills", 0)),
	]

	if _btn_campaign_retreat != null:
		_btn_campaign_retreat.visible = false
	for child in _result_rows_vbox.get_children():
		child.queue_free()

	# Header row
	_add_result_row("我军编制", "生还/初始", "阵亡", "溃逃", "击杀", "预估 XP" if _is_campaign_mode else "经验 XP", true)
	for sq_res in result.squad_results:
		if int(sq_res.get("team", 0)) != 0:
			continue
		var ally_tag: String = "[友军] " if bool(sq_res.get("is_allied_ai", false)) else ""
		var res_tag: String = "[预备队] " if bool(sq_res.get("from_reserve", false)) else ""
		var prefix: String = ally_tag + res_tag + ("★ " if bool(sq_res.get("is_commander", false)) else "")
		_add_result_row(
			prefix + String(sq_res.get("name_zh", "")),
			"%d / %d" % [int(sq_res.get("survivors", 0)), int(sq_res.get("initial", 0))],
			str(int(sq_res.get("casualties", 0))),
			str(int(sq_res.get("routed", 0))),
			str(int(sq_res.get("kills", 0))),
			"+%d" % int(sq_res.get("xp", 0)),
			false
		)
	sync_tutorial_overlay()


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
	_build_minimap()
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
	_pre_battle_panel.cancelled.connect(func() -> void:
		sync_tutorial_overlay()
		setup_cancelled.emit()
	)
	_root.add_child(_pre_battle_panel)

	# Tutorial overlay on a higher CanvasLayer so compact guidance stays visible above result modal
	var tut_layer: CanvasLayer = CanvasLayer.new()
	tut_layer.name = "BattleTutorialLayer"
	tut_layer.layer = 15
	add_child(tut_layer)

	tutorial_panel = TutorialGuidePanel.new()
	tutorial_panel.name = "TutorialGuidePanel"
	tutorial_panel.set_top_offset(92.0)
	tutorial_panel.tutorial_closed.connect(func() -> void: sync_tutorial_overlay())
	tutorial_panel.tutorial_expanded.connect(func() -> void: sync_tutorial_overlay())
	tutorial_panel.tutorial_finished.connect(func(tr: String) -> void:
		sync_tutorial_overlay()
		tutorial_finished.emit(tr)
	)
	tut_layer.add_child(tutorial_panel)

	_tut_highlight = TutorialHighlightOverlay.new()
	_tut_highlight.name = "TutorialHighlightOverlay"
	tut_layer.add_child(_tut_highlight)

	# Unified Audio/Video Settings Modal above HUD & Tutorial layers
	var settings_layer: CanvasLayer = CanvasLayer.new()
	settings_layer.name = "BattleSettingsLayer"
	settings_layer.layer = 22
	add_child(settings_layer)

	_settings_modal = GameSettingsModal.new()
	_settings_modal.name = "BattleSettingsModal"
	_settings_modal.closed.connect(func() -> void:
		sync_tutorial_overlay()
		settings_closed.emit()
	)
	_settings_modal.sfx_mute_changed.connect(func(m: bool) -> void:
		sfx_mute_changed.emit(m)
	)
	_settings_modal.npc_ai_difficulty_changed.connect(func(tier: int) -> void:
		npc_ai_difficulty_changed.emit(tier)
	)
	settings_layer.add_child(_settings_modal)


func _build_top_bar() -> void:
	var top_anchor: CenterContainer = CenterContainer.new()
	top_anchor.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_anchor.offset_top = 10.0
	top_anchor.offset_bottom = 86.0
	top_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(top_anchor)

	var bar_panel: PanelContainer = PanelContainer.new()
	bar_panel.custom_minimum_size = Vector2(710.0, 64.0)
	bar_panel.add_theme_stylebox_override("panel", _make_panel_style(COLOR_BG_DARK, COLOR_BORDER_GOLD, 3))
	top_anchor.add_child(bar_panel)

	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)
	bar_panel.add_child(hbox)

	# Team 0 Info
	var t0_box: VBoxContainer = VBoxContainer.new()
	t0_box.custom_minimum_size = Vector2(174.0, 0.0)
	t0_box.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_child(t0_box)

	var t0_top: HBoxContainer = HBoxContainer.new()
	t0_box.add_child(t0_top)
	_lbl_team0_name = _make_label("奥瑞恩王国", 15, COLOR_BORDER_GOLD)
	_lbl_team0_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_team0_name.clip_text = true
	_lbl_team0_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	t0_top.add_child(_lbl_team0_name)
	_lbl_team0_count = _make_label("112 / 112", 13, COLOR_TEXT_MAIN)
	t0_top.add_child(_lbl_team0_count)

	_bar_team0_morale = _make_morale_bar(Color(0.70, 0.55, 0.27))
	t0_box.add_child(_bar_team0_morale)

	# Center Power Balance + Timer + Speed Controls
	var center_box: VBoxContainer = VBoxContainer.new()
	center_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_box.alignment = BoxContainer.ALIGNMENT_CENTER
	center_box.add_theme_constant_override("separation", 5)
	hbox.add_child(center_box)

	var power_frame: PanelContainer = PanelContainer.new()
	power_frame.custom_minimum_size = Vector2(260.0, 12.0)
	var pf_sb: StyleBoxFlat = StyleBoxFlat.new()
	pf_sb.bg_color = Color(0.05, 0.04, 0.03, 0.95)
	pf_sb.border_color = Color(0.46, 0.37, 0.24, 0.92)
	pf_sb.set_border_width_all(1)
	pf_sb.set_content_margin_all(1.0)
	power_frame.add_theme_stylebox_override("panel", pf_sb)
	center_box.add_child(power_frame)

	var power_track: HBoxContainer = HBoxContainer.new()
	power_track.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	power_track.size_flags_vertical = Control.SIZE_EXPAND_FILL
	power_track.add_theme_constant_override("separation", 0)
	power_frame.add_child(power_track)

	_bar_team0_fill = ColorRect.new()
	_bar_team0_fill.color = Color(0.52, 0.17, 0.14)
	_bar_team0_fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar_team0_fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	power_track.add_child(_bar_team0_fill)

	var power_divider: ColorRect = ColorRect.new()
	power_divider.color = Color(0.96, 0.86, 0.56, 0.96)
	power_divider.custom_minimum_size = Vector2(2.0, 10.0)
	power_divider.size_flags_vertical = Control.SIZE_EXPAND_FILL
	power_track.add_child(power_divider)

	_bar_team1_fill = ColorRect.new()
	_bar_team1_fill.color = Color(0.22, 0.34, 0.25)
	_bar_team1_fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar_team1_fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	power_track.add_child(_bar_team1_fill)

	var ctrl_row: HBoxContainer = HBoxContainer.new()
	ctrl_row.alignment = BoxContainer.ALIGNMENT_CENTER
	ctrl_row.add_theme_constant_override("separation", 8)
	center_box.add_child(ctrl_row)

	# Secondary/system commands live in their own small strip at the top-right, keeping the
	# main banner to what matters mid-battle (time, pause, speed, AI).
	var sys_panel: PanelContainer = PanelContainer.new()
	sys_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	sys_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	sys_panel.offset_left = -10.0
	sys_panel.offset_right = -14.0
	sys_panel.offset_top = 12.0
	sys_panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(COLOR_BG_DARK, COLOR_BORDER_MUTED, 1, 3, 4.0, 3.0))
	_root.add_child(sys_panel)
	var sys_row: HBoxContainer = HBoxContainer.new()
	sys_row.add_theme_constant_override("separation", 4)
	sys_panel.add_child(sys_row)

	_lbl_timer = _make_label("00:00", 17, COLOR_TEXT_MAIN)
	_lbl_timer.custom_minimum_size = Vector2(52.0, 0.0)
	_lbl_timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ctrl_row.add_child(_lbl_timer)

	_lbl_fps = _make_label("60 FPS", 11, COLOR_TEXT_DIM)
	_lbl_fps.custom_minimum_size = Vector2(54.0, 0.0)
	_lbl_fps.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# FPS readout sits unobtrusively in the bottom-right corner.
	_lbl_fps.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_lbl_fps.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_lbl_fps.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_lbl_fps.offset_left = -70.0
	_lbl_fps.offset_top = -22.0
	_lbl_fps.offset_right = -8.0
	_lbl_fps.offset_bottom = -4.0
	_lbl_fps.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_lbl_fps.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_lbl_fps)

	_btn_pause = _make_button("暂停", Vector2(84.0, 28.0), 14)
	_btn_pause.pressed.connect(func() -> void: pause_toggled.emit())
	ctrl_row.add_child(_btn_pause)

	_btn_speed = _make_button("1x 速度", Vector2(84.0, 28.0), 14)
	_btn_speed.pressed.connect(func() -> void: speed_toggled.emit())
	ctrl_row.add_child(_btn_speed)

	_btn_ai_takeover = _make_button("AI接管 (G)", Vector2(132.0, 28.0), 13)
	_btn_ai_takeover.tooltip_text = "快捷键 G：交由战术 AI 接管我方全军，或收回指挥权"
	_btn_ai_takeover.pressed.connect(func() -> void: ai_takeover_toggled.emit())
	ctrl_row.add_child(_btn_ai_takeover)

	_btn_end_pursuit = _make_button("结束追击", Vector2(126.0, 28.0), 13)
	_btn_end_pursuit.visible = false
	_btn_end_pursuit.add_theme_color_override("font_color", COLOR_BORDER_GOLD)
	_btn_end_pursuit.tooltip_text = "敌军已全线彻底溃散（无法再重整），可继续追击或点击立即结算胜利"
	_btn_end_pursuit.pressed.connect(func() -> void: conclude_pursuit_requested.emit())
	ctrl_row.add_child(_btn_end_pursuit)

	_btn_restart = _make_button("重开", Vector2(50.0, 26.0), 13)
	_btn_restart.pressed.connect(func() -> void: restart_requested.emit())
	sys_row.add_child(_btn_restart)

	_btn_setup = _make_button("整军 (B)", Vector2(70.0, 26.0), 13)
	_btn_setup.add_theme_color_override("font_color", COLOR_BORDER_GOLD)
	_btn_setup.pressed.connect(func() -> void: setup_requested.emit())
	sys_row.add_child(_btn_setup)

	_btn_main_menu = _make_button("主菜单", Vector2(60.0, 26.0), 13)
	_btn_main_menu.pressed.connect(func() -> void: main_menu_requested.emit())
	sys_row.add_child(_btn_main_menu)

	_btn_campaign_retreat = _make_button("撤退回大地图", Vector2(104.0, 26.0), 13)
	_btn_campaign_retreat.visible = false
	_btn_campaign_retreat.add_theme_color_override("font_color", Color(0.98, 0.72, 0.36))
	_btn_campaign_retreat.pressed.connect(func() -> void:
		if not _withdraw_block_reason.is_empty():
			return
		if _retreat_confirm_timer <= 0.0:
			_retreat_confirm_timer = 3.5
			_btn_campaign_retreat.text = "确认撤退？"
			_btn_campaign_retreat.add_theme_color_override("font_color", Color(0.98, 0.42, 0.36))
			show_callout("再次点击「确认撤退？」脱离战场返回大地图。", Color(0.98, 0.72, 0.36), 3.0)
			return
		_retreat_confirm_timer = 0.0
		_btn_campaign_retreat.text = "撤退回大地图"
		retreat_to_campaign_requested.emit()
	)
	sys_row.add_child(_btn_campaign_retreat)

	_btn_help = _make_button("帮助", Vector2(50.0, 26.0), 13)
	_btn_help.pressed.connect(toggle_help)
	sys_row.add_child(_btn_help)

	_btn_tutorial = _make_button("教程", Vector2(50.0, 26.0), 13)
	_btn_tutorial.tooltip_text = "开启或关闭战场教程"
	_btn_tutorial.pressed.connect(func() -> void: tutorial_toggle_requested.emit())
	sys_row.add_child(_btn_tutorial)

	_btn_mute = _make_button("音效", Vector2(50.0, 26.0), 13)
	_btn_mute.tooltip_text = "切换音效开关 (M)"
	_btn_mute.pressed.connect(func() -> void: mute_toggled.emit())
	sys_row.add_child(_btn_mute)

	_btn_settings = _make_button("设置", Vector2(50.0, 26.0), 13)
	_btn_settings.tooltip_text = "打开游戏设置 (Esc)"
	_btn_settings.pressed.connect(func() -> void: settings_requested.emit())
	sys_row.add_child(_btn_settings)

	# Team 1 Info
	var t1_box: VBoxContainer = VBoxContainer.new()
	t1_box.custom_minimum_size = Vector2(174.0, 0.0)
	t1_box.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_child(t1_box)

	var t1_top: HBoxContainer = HBoxContainer.new()
	t1_box.add_child(t1_top)
	_lbl_team1_count = _make_label("112 / 112", 13, COLOR_TEXT_MAIN)
	t1_top.add_child(_lbl_team1_count)
	_lbl_team1_name = _make_label("格雷石共和国", 15, Color(0.66, 0.76, 0.62))
	_lbl_team1_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_team1_name.clip_text = true
	_lbl_team1_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_lbl_team1_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	t1_top.add_child(_lbl_team1_name)

	_bar_team1_morale = _make_morale_bar(Color(0.40, 0.55, 0.40))
	t1_box.add_child(_bar_team1_morale)


func _build_minimap() -> void:
	_minimap = BattleMinimap.new()
	_minimap.name = "BattleMinimap"
	_minimap.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_minimap.offset_left = 14.0
	_minimap.offset_top = 90.0
	_minimap.camera_focus_requested.connect(func(world_xz: Vector2) -> void: minimap_camera_requested.emit(world_xz))
	_minimap.tactical_order_requested.connect(func(world_xz: Vector2, shift_held: bool) -> void: minimap_order_requested.emit(world_xz, shift_held))
	_root.add_child(_minimap)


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
	var title: Label = _make_label("战场快捷键 (H 收起)", 14, COLOR_BORDER_GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close_btn: Button = _make_button("×", Vector2(24.0, 22.0), 12)
	close_btn.pressed.connect(toggle_help)
	head.add_child(close_btn)

	_help_lines_vbox = VBoxContainer.new()
	_help_lines_vbox.add_theme_constant_override("separation", 4)
	vb.add_child(_help_lines_vbox)
	_rebuild_help_lines()


func _rebuild_help_lines() -> void:
	if _help_lines_vbox == null:
		return
	for ch in _help_lines_vbox.get_children():
		_help_lines_vbox.remove_child(ch)
		ch.queue_free()
	var lines: PackedStringArray = PackedStringArray([
		"• 左键点击 / 拖拽框选：选中部队 (Shift 多选)",
		"• 右键地面：移动 | 右键敌军：进攻/冲锋（可追击溃逃敌军）",
		"• Shift+右键 / Shift+拖拽：追加行军路径点",
		"• 右键按住拖拽：拉出战线宽度与朝向",
		"• 1-9：选中编队 | F1-F4：横列/盾墙/散兵/楔形",
		"• G 或顶部按钮：切换 AI 接管 / 手动指挥",
		"• 云梯攻城：步兵右键云梯可架设攀登，夺下城墙后可攻入内城。",
	])
	if _is_campaign_mode:
		lines.append("• 脱离接战后，可点右上角「撤退回大地图」撤出战场。")
	else:
		lines.append("• B 战前整军：调整阵营、编队与地形参数。")
	lines.append("• WASD/方向键 平移 | 滚轮 缩放 | Q/E 或中键 旋转 | F 聚焦选中部队")
	lines.append("• 小地图：左键移镜 | 右键下令 | N 折叠")
	if _is_campaign_mode:
		lines.append("• 0 全选我军 | 1-9 单选队伍 | Space 暂停 | Tab 1x/2x 加速 | X 原地坚守 | M 音效 | Esc 设置/取消选中")
	else:
		lines.append("• 0 全选我军 | 1-9 单选队伍 | Space 暂停 | Tab 1x/2x 加速 | X 原地坚守 | M 音效 | R 重开 | Esc 设置/取消选中")
	lines.append("• 地形：密林遮挡箭矢并阻碍骑兵；雪地与浅滩降速且消耗体力。")
	for line in lines:
		var lbl: Label = _make_label(line, 12, COLOR_TEXT_MAIN)
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_help_lines_vbox.add_child(lbl)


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

	_lbl_ladders_count = _make_label("已架云梯", 13, COLOR_TEXT_MAIN)
	hb.add_child(_lbl_ladders_count)

	var sep: VSeparator = VSeparator.new()
	hb.add_child(sep)

	_lbl_keep_cap = _make_label("主堡占领: 0%", 13, COLOR_BORDER_GOLD)
	_lbl_keep_cap.custom_minimum_size = Vector2(124.0, 0.0)
	hb.add_child(_lbl_keep_cap)

	_bar_keep_cap = _make_morale_bar(Color(0.84, 0.26, 0.24))
	_bar_keep_cap.custom_minimum_size = Vector2(110.0, 10.0)
	_bar_keep_cap.value = 0.0
	hb.add_child(_bar_keep_cap)
	_lbl_gate = _make_label("", 13, COLOR_BORDER_GOLD)
	_lbl_gate.visible = false
	hb.add_child(_lbl_gate)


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
	bottom_vbox.grow_vertical = Control.GROW_DIRECTION_BEGIN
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
	tex: Texture2D,
	card_width: float = 150.0
) -> Dictionary:
	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(card_width, 164.0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	panel.add_theme_stylebox_override("panel", _style_card_normal)
	_cards_hbox.add_child(panel)

	var sq_id: int = sq.id
	panel.mouse_entered.connect(func() -> void:
		if _card_widgets.has(sq_id):
			var cw_d: Dictionary = _card_widgets[sq_id] as Dictionary
			cw_d["hovered"] = true
			if int(cw_d.get("last_state", 0)) == 0:
				cw_d["last_state"] = 4
				panel.add_theme_stylebox_override("panel", _style_card_hover)
	)
	panel.mouse_exited.connect(func() -> void:
		if _card_widgets.has(sq_id):
			var cw_d: Dictionary = _card_widgets[sq_id] as Dictionary
			cw_d["hovered"] = false
			if int(cw_d.get("last_state", 0)) == 4:
				cw_d["last_state"] = 0
				panel.add_theme_stylebox_override("panel", _style_card_normal)
	)
	panel.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton:
			var mb: InputEventMouseButton = ev as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				var now: float = Time.get_ticks_msec() * 0.001
				var is_double: bool = (not mb.shift_pressed) and (_last_card_click_id == sq_id and (now - _last_card_click_time) < 0.35)
				if is_double:
					_last_card_click_id = -1
					_last_card_click_time = 0.0
				else:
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

	var hk_lbl: Label = _make_label(("%d" % hotkey) if hotkey <= 9 else ("#%d" % hotkey), 13, trim_color if hotkey <= 9 else COLOR_TEXT_DIM)
	hk_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ribbon.add_child(hk_lbl)

	var unit_name: String = sq.get_display_name_zh()
	var comp_tooltip: String = sq.get_composition_tooltip_zh()
	panel.tooltip_text = comp_tooltip
	var name_lbl: Label = _make_label(unit_name, 13, COLOR_BORDER_GOLD if sq.is_hero_squad else COLOR_TEXT_MAIN)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.clip_text = true
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_lbl.tooltip_text = comp_tooltip
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ribbon.add_child(name_lbl)
	# Rank mark kept separate so long unit names can never truncate it.
	var rank_text: String = "帅" if sq.is_commander_squad else ("英" if sq.is_hero_squad else ("混" if sq.is_mixed else ""))
	if not rank_text.is_empty():
		var rank_lbl: Label = _make_label(rank_text, 12, Color(0.12, 0.08, 0.05))
		rank_lbl.add_theme_constant_override("outline_size", 0)
		rank_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rank_lbl.custom_minimum_size = Vector2(18.0, 18.0)
		var seal: PanelContainer = PanelContainer.new()
		var seal_col: Color = Color(0.62, 0.48, 0.22, 1.0) if sq.is_commander_squad else (Color(0.55, 0.52, 0.46, 1.0) if sq.is_hero_squad else Color(0.42, 0.62, 0.52, 1.0))
		var seal_sb: StyleBox = UITheme.make_panel_style(seal_col, Color(0, 0, 0, 0), 0, 2, 0.0, 0.0)
		seal.add_theme_stylebox_override("panel", seal_sb)
		seal.mouse_filter = Control.MOUSE_FILTER_IGNORE
		seal.tooltip_text = "主帅" if (sq.is_hero_squad and sq.is_commander_squad) else ("英雄" if sq.is_hero_squad else ("统帅" if sq.is_commander_squad else comp_tooltip))
		seal.add_child(rank_lbl)
		ribbon.add_child(seal)

	# Sprite thumbnail
	var thumb_wrap: CenterContainer = CenterContainer.new()
	thumb_wrap.custom_minimum_size = Vector2(0.0, 58.0)
	thumb_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(thumb_wrap)

	var thumb: TextureRect = TextureRect.new()
	thumb.custom_minimum_size = Vector2(66.0, 58.0)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	thumb.texture = tex
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	thumb_wrap.add_child(thumb)

	# Compact order / fatigue status label
	var order_lbl: Label = _make_label("驻守", 12, COLOR_TEXT_DIM)
	order_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	order_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(order_lbl)

	# Unified labeled stat bars: 血/兵(Red strength) + 士(Gold morale) + 体(Stamina) + 箭(Ammo, ranged only)
	var str_label: String = "血" if sq.is_hero_squad else "兵"
	var init_str_txt: String = ("%.0f/%.0f" % [sq.get_hero_hp(), sq.get_hero_max_hp()]) if sq.is_hero_squad else ("%d/%d" % [sq.initial_count, sq.initial_count])
	var hp_row: Dictionary = _add_card_stat_bar(vb, str_label, BAR_STRENGTH, 7.0, 100.0, init_str_txt)
	var m_row: Dictionary = _add_card_stat_bar(vb, "士", BAR_MORALE, 6.0, 85.0)
	var s_row: Dictionary = _add_card_stat_bar(vb, "体", BAR_STAMINA, 6.0, 100.0)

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
		var a_row: Dictionary = _add_card_stat_bar(vb, "箭", BAR_AMMO, 6.0, 100.0, init_txt)
		a_bar = a_row["bar"] as ProgressBar
		a_lbl = a_row["val"] as Label
	elif sq.has_thrown_weapon():
		ammo_is_thrown = true
		var max_t: int = sq.get_max_thrown_ammo()
		var tag_t: String = "斧" if sq.get_thrown_weapon_kind() == "throwing_axe" else "标"
		var a_row: Dictionary = _add_card_stat_bar(vb, tag_t, BAR_THROWN, 6.0, 100.0, "%d/%d" % [max_t, max_t])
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

	var tag: Label = _make_label(tag_text, 11, fill_color.lightened(0.35))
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
		val_lbl = _make_label(right_text, 11, fill_color.lightened(0.45))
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

	_btn_result_again = _make_button("再来一局 (R)", Vector2(185.0, 42.0), 15)
	_btn_result_again.add_theme_color_override("font_color", COLOR_BORDER_GOLD)
	_btn_result_again.pressed.connect(func() -> void: restart_requested.emit())
	btn_row.add_child(_btn_result_again)

	_btn_result_reconfig = _make_button("重新配置 (B)", Vector2(215.0, 42.0), 15)
	_btn_result_reconfig.pressed.connect(func() -> void: setup_requested.emit())
	btn_row.add_child(_btn_result_reconfig)

	_btn_result_campaign = _make_button("返回大地图", Vector2(300.0, 46.0), 16)
	_btn_result_campaign.visible = false
	_btn_result_campaign.add_theme_color_override("font_color", COLOR_BORDER_GOLD)
	_btn_result_campaign.pressed.connect(func() -> void: return_to_campaign_requested.emit())
	btn_row.add_child(_btn_result_campaign)

	_btn_result_menu = _make_button("返回主菜单", Vector2(150.0, 42.0), 15)
	_btn_result_menu.pressed.connect(func() -> void: main_menu_requested.emit())
	btn_row.add_child(_btn_result_menu)


func set_campaign_withdraw_block(reason: String) -> void:
	## Greys out "撤退回大地图" while the player's troops are in contact with the enemy.
	_withdraw_block_reason = reason
	if _btn_campaign_retreat == null:
		return
	_btn_campaign_retreat.disabled = not reason.is_empty()
	var info: String = "回到大地图后敌军仍会追击，需再战或留下断后部队"
	if not GameSession.pending_siege_id.is_empty():
		var campaign: CampaignWorld = GameSession.active_campaign as CampaignWorld
		var siege: Dictionary = campaign.sieges.get_by_id(GameSession.pending_siege_id) if campaign != null else {}
		if campaign != null and not siege.is_empty():
			var attackers: Array = siege.get("attacker_party_ids", []) as Array
			if not attackers.is_empty():
				info = "回到围城营地后需重新准备云梯" if attackers[0] == campaign.player.id else "友军将结束这次围城"
	_btn_campaign_retreat.tooltip_text = reason if not reason.is_empty() else "撤出战场：已有伤亡保留；" + info
	if not reason.is_empty() and _retreat_confirm_timer > 0.0:
		_retreat_confirm_timer = 0.0
		_btn_campaign_retreat.text = "撤退回大地图"


func set_campaign_battle_mode(enabled: bool) -> void:
	_is_campaign_mode = enabled
	if _btn_restart != null:
		_btn_restart.visible = not enabled
	if _btn_setup != null:
		_btn_setup.visible = not enabled
	if _btn_main_menu != null:
		_btn_main_menu.visible = not enabled
	if _btn_campaign_retreat != null:
		_btn_campaign_retreat.visible = enabled
	if _btn_result_again != null:
		_btn_result_again.visible = not enabled
	if _btn_result_reconfig != null:
		_btn_result_reconfig.visible = not enabled
	if _btn_result_campaign != null:
		_btn_result_campaign.visible = enabled
	if _btn_result_menu != null:
		_btn_result_menu.visible = not enabled
	_rebuild_help_lines()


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
	return UITheme.make_label(text, font_size, color)


func _make_button(text: String, min_size: Vector2, font_size: int) -> Button:
	return UITheme.make_button(text, min_size, font_size)


func _make_morale_bar(fill_color: Color) -> ProgressBar:
	var pb: ProgressBar = ProgressBar.new()
	pb.min_value = 0.0
	pb.max_value = 100.0
	pb.value = 85.0
	pb.show_percentage = false
	pb.custom_minimum_size = Vector2(0.0, 9.0)

	pb.add_theme_stylebox_override("background", UITheme.make_bar_bg())
	pb.add_theme_stylebox_override("fill", _make_bar_fill_style(fill_color))
	return pb


func _make_bar_fill_style(fill_color: Color) -> StyleBox:
	return UITheme.make_bar_fill(fill_color)


func _make_panel_style(bg_color: Color, border_color: Color, border_w: int) -> StyleBox:
	return UITheme.make_panel_style(bg_color, border_color, border_w)


## Uniform-padding PaintedPanelStyle so toggling selected/active state never shifts inner layout or text.
func _make_uniform_box_style(
	bg_color: Color,
	border_color: Color,
	border_w: int,
	pad_x: float,
	pad_y: float,
	top_trim: Color = Color(0.0, 0.0, 0.0, 0.0)
) -> PaintedPanelStyle:
	var sb: PaintedPanelStyle = PaintedPanelStyle.new()
	sb.bg_color = bg_color
	sb.border_color = border_color
	sb.border_width = border_w
	sb.chamfer = 3.0
	sb.rivets = false
	sb.framed = true
	sb.top_trim_color = top_trim
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb
