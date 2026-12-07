class_name PreBattlePanel
extends Control
## Modular Pre-Battle Custom Army & Faction Setup modal for Calardia.
## Allows choosing both teams' factions (all 6 Warband-inspired kingdoms), custom squad rosters
## (up to 6 squads per side, troop tier/type, headcount, commander bodyguard), and battle mode/terrain.

signal battle_configured(
	params: BattleSceneParams,
	team0_faction: String,
	team0_roster: Array[Dictionary],
	team1_faction: String,
	team1_roster: Array[Dictionary]
)
signal cancelled()

const MAX_SQUADS_PER_TEAM: int = 6
const MIN_SQUAD_COUNT: int = 4
const MAX_SQUAD_COUNT: int = 36

const COLOR_BG: Color = UITheme.BG_DARK
const COLOR_PANEL: Color = UITheme.BG_PANEL
const COLOR_ROW: Color = UITheme.BG_ROW
const COLOR_GOLD: Color = UITheme.GOLD
const COLOR_BORDER_MUTED: Color = UITheme.BORDER_MUTED
const COLOR_TEXT: Color = UITheme.TEXT_MAIN
const COLOR_DIM: Color = UITheme.TEXT_DIM

var _registry: DataRegistry
var _params: BattleSceneParams = BattleSceneParams.create_field_default()
var _faction_ids: Array[String] = []

var _team_faction: Dictionary = {0: "aurelia", 1: "greystone"}
var _team_roster: Dictionary = {0: [], 1: []}

# Top scene & terrain generator widgets (unified Pre-Battle + Scene Generator)
var _btn_mode_field: Button
var _btn_mode_siege: Button
var _opt_biome: OptionButton
var _chk_river: CheckBox
var _slider_rugged: HSlider
var _lbl_rugged_val: Label
var _slider_forest: HSlider
var _lbl_forest_val: Label
var _opt_battle_size: OptionButton
var _input_seed: LineEdit
var _lbl_siege_hint: Label
var _btn_cancel: Button

# Per-team column widget refs
var _team_ui: Dictionary = {} # team -> Dictionary

# Reusable styles
var _style_btn_normal: StyleBox
var _style_btn_hover: StyleBox
var _style_btn_active: StyleBox
var _style_row: StyleBox


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_style_btn_normal = _make_box(COLOR_PANEL, COLOR_BORDER_MUTED, 1)
	_style_btn_hover = _make_box(COLOR_PANEL.lightened(0.08), COLOR_GOLD.darkened(0.15), 1)
	_style_btn_active = _make_box(Color(0.32, 0.25, 0.14, 0.96), COLOR_GOLD, 2)
	var row_sb: PaintedPanelStyle = _make_box(COLOR_ROW, Color(0.32, 0.28, 0.22, 0.80), 1) as PaintedPanelStyle
	row_sb.framed = false
	_style_row = row_sb
	_build_ui()


func initialize(p_registry: DataRegistry) -> void:
	_registry = p_registry
	_faction_ids = _registry.get_all_faction_ids()
	var ai_profs: Array[Dictionary] = _registry.get_all_ai_profiles_sorted()
	for team in [0, 1]:
		var ui: Dictionary = _team_ui[team] as Dictionary
		var opt_fac: OptionButton = ui["opt_faction"] as OptionButton
		opt_fac.clear()
		for fid in _faction_ids:
			var fdef: Dictionary = _registry.get_faction(fid)
			opt_fac.add_item(String(fdef.get("name_zh", fid)))
		var opt_ai: OptionButton = ui["opt_ai"] as OptionButton
		opt_ai.clear()
		if team == 0:
			opt_ai.add_item("玩家指挥", 0)
		for ap in ai_profs:
			var t_val: int = int(ap.get("tier", 3))
			var label_str: String = String(ap.get("name_zh", "%d档" % t_val))
			opt_ai.add_item(("AI托管 · " + label_str) if team == 0 else label_str, t_val)
	_reset_team_roster(0)
	_reset_team_roster(1)


func open_panel(
	p_params: BattleSceneParams,
	team0_faction: String,
	team0_roster: Array[Dictionary],
	team1_faction: String,
	team1_roster: Array[Dictionary],
	allow_cancel: bool = true
) -> void:
	if p_params != null:
		_params = p_params.duplicate_params()
	_team_faction[0] = team0_faction if _faction_ids.has(team0_faction) else "aurelia"
	_team_faction[1] = team1_faction if _faction_ids.has(team1_faction) else "greystone"
	_team_roster[0] = _duplicate_roster(team0_roster)
	_team_roster[1] = _duplicate_roster(team1_roster)
	if (_team_roster[0] as Array).is_empty():
		_reset_team_roster(0)
	if (_team_roster[1] as Array).is_empty():
		_reset_team_roster(1)
	_btn_cancel.visible = allow_cancel
	_sync_all_ui()
	visible = true


func close_panel() -> void:
	visible = false


func _build_ui() -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.04, 0.03, 0.03, 0.68)
	add_child(backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var modal: PanelContainer = PanelContainer.new()
	modal.custom_minimum_size = Vector2(1140.0, 690.0)
	modal.add_theme_stylebox_override("panel", _make_box(COLOR_BG, COLOR_GOLD, 3))
	center.add_child(modal)

	var main_vb: VBoxContainer = VBoxContainer.new()
	main_vb.add_theme_constant_override("separation", 10)
	modal.add_child(main_vb)

	# 1. Title & compact scene/mode strip
	var title: Label = _make_label("空冕 · The Empty Crown — 战前整军与阵营配置", 22, COLOR_GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	main_vb.add_child(title)

	main_vb.add_child(_build_scene_strip())
	main_vb.add_child(HSeparator.new())

	# 2. Two symmetric faction & roster columns
	var cols: HBoxContainer = HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 14)
	main_vb.add_child(cols)

	cols.add_child(_build_team_column(0, "我方阵营（玩家指挥）", Color(0.95, 0.80, 0.36)))
	cols.add_child(VSeparator.new())
	cols.add_child(_build_team_column(1, "敌方阵营（AI 统帅）", Color(0.68, 0.86, 0.72)))

	main_vb.add_child(HSeparator.new())

	# 3. Footer buttons
	var footer: HBoxContainer = HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 16)
	main_vb.add_child(footer)

	_btn_cancel = _make_button("返回当前战场", Vector2(150.0, 42.0), 14)
	_btn_cancel.pressed.connect(func() -> void:
		close_panel()
		cancelled.emit()
	)
	footer.add_child(_btn_cancel)

	var btn_start: Button = _make_button("吹响号角 · 开始战斗！", Vector2(260.0, 44.0), 16)
	btn_start.add_theme_color_override("font_color", COLOR_GOLD)
	UITheme.apply_button_plaque(btn_start, Color(1.22, 1.02, 0.74, 1.0), COLOR_GOLD, 14.0, 6.0)
	btn_start.pressed.connect(_on_start_pressed)
	footer.add_child(btn_start)


func _build_scene_strip() -> VBoxContainer:
	var strip_vb: VBoxContainer = VBoxContainer.new()
	strip_vb.add_theme_constant_override("separation", 6)

	# Row 1: Battle mode, biome, river toggle, seed
	var hb: HBoxContainer = HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 10)
	strip_vb.add_child(hb)

	_btn_mode_field = _make_button("野外遭遇战", Vector2(118.0, 30.0), 12)
	_btn_mode_field.pressed.connect(func() -> void: _on_mode_changed("field"))
	hb.add_child(_btn_mode_field)

	_btn_mode_siege = _make_button("云梯攻城战", Vector2(118.0, 30.0), 12)
	_btn_mode_siege.pressed.connect(func() -> void: _on_mode_changed("siege"))
	hb.add_child(_btn_mode_siege)

	hb.add_child(VSeparator.new())
	hb.add_child(_make_label("地貌：", 12, COLOR_DIM))

	_opt_biome = OptionButton.new()
	_opt_biome.custom_minimum_size = Vector2(118.0, 30.0)
	_opt_biome.focus_mode = Control.FOCUS_NONE
	for bs in UITheme.BIOME_SPECS:
		_opt_biome.add_item(String(bs[1]))
	_opt_biome.item_selected.connect(func(idx: int) -> void:
		if idx >= 0 and idx < UITheme.BIOME_SPECS.size():
			_params.biome = String(UITheme.BIOME_SPECS[idx][0])
	)
	hb.add_child(_opt_biome)

	_chk_river = CheckBox.new()
	_chk_river.text = "河谷浅滩"
	_chk_river.focus_mode = Control.FOCUS_NONE
	_chk_river.add_theme_font_size_override("font_size", 12)
	_chk_river.add_theme_color_override("font_color", COLOR_TEXT)
	_chk_river.toggled.connect(func(v: bool) -> void: _params.has_river = v)
	hb.add_child(_chk_river)

	hb.add_child(VSeparator.new())
	hb.add_child(_make_label("种子：", 12, COLOR_DIM))

	_input_seed = LineEdit.new()
	_input_seed.custom_minimum_size = Vector2(96.0, 28.0)
	_input_seed.text = "104729"
	_input_seed.add_theme_font_size_override("font_size", 12)
	hb.add_child(_input_seed)

	var btn_rand: Button = _make_button("随机", Vector2(68.0, 28.0), 12)
	btn_rand.pressed.connect(func() -> void:
		_params.seed = randi_range(10000, 999999)
		_input_seed.text = str(_params.seed)
	)
	hb.add_child(btn_rand)

	# Row 2: Terrain ruggedness & forest density sliders + siege hint
	var hb2: HBoxContainer = HBoxContainer.new()
	hb2.alignment = BoxContainer.ALIGNMENT_CENTER
	hb2.add_theme_constant_override("separation", 12)
	strip_vb.add_child(hb2)

	hb2.add_child(_make_label("地势崎岖度：", 12, COLOR_DIM))
	_slider_rugged = HSlider.new()
	_slider_rugged.custom_minimum_size = Vector2(150.0, 20.0)
	_slider_rugged.min_value = 0.0
	_slider_rugged.max_value = 1.0
	_slider_rugged.step = 0.05
	_slider_rugged.value = 0.65
	_slider_rugged.value_changed.connect(func(v: float) -> void:
		_params.ruggedness = v
		_update_terrain_slider_labels()
	)
	hb2.add_child(_slider_rugged)
	_lbl_rugged_val = _make_label("丘陵 65%", 12, COLOR_GOLD)
	_lbl_rugged_val.custom_minimum_size = Vector2(82.0, 0.0)
	hb2.add_child(_lbl_rugged_val)

	hb2.add_child(VSeparator.new())
	hb2.add_child(_make_label("林木密度：", 12, COLOR_DIM))
	_slider_forest = HSlider.new()
	_slider_forest.custom_minimum_size = Vector2(150.0, 20.0)
	_slider_forest.min_value = 0.0
	_slider_forest.max_value = 1.0
	_slider_forest.step = 0.05
	_slider_forest.value = 0.45
	_slider_forest.value_changed.connect(func(v: float) -> void:
		_params.forest_density = v
		_update_terrain_slider_labels()
	)
	hb2.add_child(_slider_forest)
	_lbl_forest_val = _make_label("45%", 12, COLOR_GOLD)
	_lbl_forest_val.custom_minimum_size = Vector2(40.0, 0.0)
	hb2.add_child(_lbl_forest_val)

	hb2.add_child(VSeparator.new())
	hb2.add_child(_make_label("同屏规模：", 12, COLOR_DIM))
	_opt_battle_size = OptionButton.new()
	_opt_battle_size.custom_minimum_size = Vector2(96.0, 26.0)
	_opt_battle_size.focus_mode = Control.FOCUS_NONE
	_opt_battle_size.add_theme_font_size_override("font_size", 12)
	_opt_battle_size.tooltip_text = "同屏最大参战人数；超出规模的部队将作为援军分批增援入场"
	for preset: int in GameSession.BATTLE_SIZE_PRESETS:
		_opt_battle_size.add_item("%d 人" % preset, preset)
	_opt_battle_size.item_selected.connect(func(idx: int) -> void:
		if idx >= 0:
			GameSettings.set_battle_size_limit(_opt_battle_size.get_item_id(idx), get_tree())
	)
	hb2.add_child(_opt_battle_size)

	_lbl_siege_hint = _make_label("（云梯攻城仅步兵可登城）", 11, Color(0.95, 0.72, 0.34))
	_lbl_siege_hint.visible = false
	hb2.add_child(_lbl_siege_hint)

	return strip_vb


func _update_terrain_slider_labels() -> void:
	if _lbl_rugged_val != null:
		var r: float = _params.ruggedness
		var desc: String = "险峻山岭" if r >= 0.72 else ("丘陵" if r >= 0.32 else "平坦")
		_lbl_rugged_val.text = "%s %d%%" % [desc, int(round(r * 100.0))]
	if _lbl_forest_val != null:
		_lbl_forest_val.text = "%d%%" % int(round(_params.forest_density * 100.0))


func _build_team_column(team: int, header_text: String, accent: Color) -> VBoxContainer:
	var vb: VBoxContainer = VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 7)

	# Column header + Faction selector
	var head_hb: HBoxContainer = HBoxContainer.new()
	head_hb.add_theme_constant_override("separation", 8)
	vb.add_child(head_hb)

	var lbl_head: Label = _make_label(header_text, 15, accent)
	lbl_head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_hb.add_child(lbl_head)

	var opt_fac: OptionButton = OptionButton.new()
	opt_fac.custom_minimum_size = Vector2(168.0, 30.0)
	opt_fac.focus_mode = Control.FOCUS_NONE
	opt_fac.item_selected.connect(func(idx: int) -> void: _on_faction_selected(team, idx))
	head_hb.add_child(opt_fac)

	# Tactical AI Difficulty / Controller row
	var ai_hb: HBoxContainer = HBoxContainer.new()
	ai_hb.add_theme_constant_override("separation", 8)
	vb.add_child(ai_hb)

	var lbl_ai_tag: Label = _make_label("控制：" if team == 0 else "战术AI：", 12, COLOR_GOLD if team == 1 else COLOR_DIM)
	ai_hb.add_child(lbl_ai_tag)

	var opt_ai: OptionButton = OptionButton.new()
	opt_ai.custom_minimum_size = Vector2(150.0, 26.0)
	opt_ai.focus_mode = Control.FOCUS_NONE
	opt_ai.add_theme_font_size_override("font_size", 12)
	opt_ai.item_selected.connect(func(idx: int) -> void: _on_ai_tier_selected(team, idx))
	ai_hb.add_child(opt_ai)

	var lbl_ai_desc: Label = _make_label("", 11, COLOR_DIM)
	lbl_ai_desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl_ai_desc.clip_text = true
	lbl_ai_desc.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ai_hb.add_child(lbl_ai_desc)

	var lbl_desc: Label = _make_label("", 11, COLOR_DIM)
	lbl_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(lbl_desc)

	# Army summary + preset buttons
	var sum_hb: HBoxContainer = HBoxContainer.new()
	sum_hb.add_theme_constant_override("separation", 6)
	vb.add_child(sum_hb)

	var lbl_summary: Label = _make_label("编队 0/6 · 0 人", 12, COLOR_TEXT)
	lbl_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sum_hb.add_child(lbl_summary)

	var btn_preset: Button = _make_button("推荐编队", Vector2(78.0, 24.0), 11)
	btn_preset.pressed.connect(func() -> void:
		_reset_team_roster(team)
		_refresh_team_column(team)
	)
	sum_hb.add_child(btn_preset)

	var btn_clear: Button = _make_button("清空", Vector2(50.0, 24.0), 11)
	btn_clear.pressed.connect(func() -> void:
		(_team_roster[team] as Array).clear()
		_refresh_team_column(team)
	)
	sum_hb.add_child(btn_clear)

	# Scrollable active squad list
	var list_panel: PanelContainer = PanelContainer.new()
	list_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_panel.add_theme_stylebox_override("panel", _make_box(Color(0.13, 0.12, 0.10, 0.90), COLOR_BORDER_MUTED, 1))
	vb.add_child(list_panel)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list_panel.add_child(scroll)

	var rows_vb: VBoxContainer = VBoxContainer.new()
	rows_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows_vb.add_theme_constant_override("separation", 5)
	scroll.add_child(rows_vb)

	# Bottom Add-Troop picker
	var add_hb: HBoxContainer = HBoxContainer.new()
	add_hb.add_theme_constant_override("separation", 6)
	vb.add_child(add_hb)

	var opt_unit: OptionButton = OptionButton.new()
	opt_unit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt_unit.custom_minimum_size = Vector2(0.0, 30.0)
	opt_unit.focus_mode = Control.FOCUS_NONE
	add_hb.add_child(opt_unit)

	var btn_add: Button = _make_button("+ 添加编队", Vector2(96.0, 30.0), 12)
	btn_add.add_theme_color_override("font_color", COLOR_GOLD)
	btn_add.pressed.connect(func() -> void: _on_add_unit_pressed(team))
	add_hb.add_child(btn_add)

	_team_ui[team] = {
		"opt_faction": opt_fac,
		"opt_ai": opt_ai,
		"lbl_ai_desc": lbl_ai_desc,
		"lbl_desc": lbl_desc,
		"lbl_summary": lbl_summary,
		"rows_vb": rows_vb,
		"opt_unit": opt_unit,
		"btn_add": btn_add,
		"unit_ids": [] as Array[String],
	}
	return vb


func _on_ai_tier_selected(team: int, idx: int) -> void:
	var ui: Dictionary = _team_ui[team] as Dictionary
	var opt_ai: OptionButton = ui["opt_ai"] as OptionButton
	var tier_id: int = opt_ai.get_item_id(idx)
	if team == 0:
		_params.team0_ai_tier = clampi(tier_id, 0, 5)
	else:
		_params.team1_ai_tier = clampi(tier_id, 1, 5)
	_sync_team_ai_ui(team)


func _sync_team_ai_ui(team: int) -> void:
	if _registry == null or not _team_ui.has(team):
		return
	var ui: Dictionary = _team_ui[team] as Dictionary
	var opt_ai: OptionButton = ui["opt_ai"] as OptionButton
	var lbl_ai_desc: Label = ui["lbl_ai_desc"] as Label
	var desired_tier: int = _params.team0_ai_tier if team == 0 else _params.team1_ai_tier
	var sel_idx: int = opt_ai.get_item_index(desired_tier)
	if sel_idx >= 0 and opt_ai.selected != sel_idx:
		opt_ai.select(sel_idx)
	if desired_tier <= 0:
		lbl_ai_desc.text = "手动实时指挥部队与阵型"
		lbl_ai_desc.tooltip_text = lbl_ai_desc.text
	else:
		var prof: Dictionary = _registry.get_ai_profile_by_tier(desired_tier)
		var desc: String = String(prof.get("desc_zh", ""))
		lbl_ai_desc.text = desc
		lbl_ai_desc.tooltip_text = desc


func _on_mode_changed(new_mode: String) -> void:
	if _params.battle_mode == new_mode:
		return
	_params.battle_mode = new_mode
	if _params.is_siege():
		_params.has_river = false
	_reset_team_roster(0)
	_reset_team_roster(1)
	_sync_all_ui()


func _on_faction_selected(team: int, idx: int) -> void:
	if idx < 0 or idx >= _faction_ids.size():
		return
	var fid: String = _faction_ids[idx]
	if String(_team_faction[team]) == fid:
		return
	_team_faction[team] = fid
	_reset_team_roster(team)
	_refresh_team_column(team)


func _on_add_unit_pressed(team: int) -> void:
	var roster: Array[Dictionary] = _team_roster[team] as Array[Dictionary]
	if roster.size() >= MAX_SQUADS_PER_TEAM:
		return
	var ui: Dictionary = _team_ui[team] as Dictionary
	var opt_unit: OptionButton = ui["opt_unit"] as OptionButton
	var unit_ids: Array[String] = ui["unit_ids"] as Array[String]
	var idx: int = opt_unit.selected
	if idx < 0 or idx >= unit_ids.size():
		return
	var uid: String = unit_ids[idx]
	var udef: Dictionary = _registry.get_unit(uid)
	if udef.is_empty():
		return
	roster.append({
		"unit_id": uid,
		"count": int(udef.get("default_squad_size", 18)),
		"is_commander": roster.is_empty(),
	})
	_refresh_team_column(team)


func _reset_team_roster(team: int) -> void:
	if _registry == null:
		return
	var fid: String = String(_team_faction[team])
	_team_roster[team] = BattleSetup.create_default_faction_roster(_registry, fid, _params.is_siege())


func _sync_all_ui() -> void:
	var is_siege: bool = _params.is_siege()
	if is_siege:
		UITheme.apply_button_tint(_btn_mode_field, COLOR_PANEL, COLOR_BORDER_MUTED, 1, 8.0, 4.0)
		UITheme.apply_button_tint(_btn_mode_siege, Color(0.32, 0.25, 0.14, 0.96), COLOR_GOLD, 2, 8.0, 4.0)
	else:
		UITheme.apply_button_tint(_btn_mode_field, Color(0.32, 0.25, 0.14, 0.96), COLOR_GOLD, 2, 8.0, 4.0)
		UITheme.apply_button_tint(_btn_mode_siege, COLOR_PANEL, COLOR_BORDER_MUTED, 1, 8.0, 4.0)
	_chk_river.set_pressed_no_signal(_params.has_river)
	_chk_river.disabled = is_siege
	_slider_rugged.set_value_no_signal(clampf(_params.ruggedness, 0.0, 1.0))
	_slider_forest.set_value_no_signal(clampf(_params.forest_density, 0.0, 1.0))
	_update_terrain_slider_labels()
	_input_seed.text = str(_params.seed)
	_lbl_siege_hint.visible = is_siege
	if _opt_battle_size != null:
		var bs_idx: int = _opt_battle_size.get_item_index(GameSession.get_battle_size_limit())
		if bs_idx >= 0 and _opt_battle_size.selected != bs_idx:
			_opt_battle_size.select(bs_idx)

	for i in range(UITheme.BIOME_SPECS.size()):
		if String(UITheme.BIOME_SPECS[i][0]) == _params.biome:
			_opt_biome.select(i)
			break

	_refresh_team_column(0)
	_refresh_team_column(1)


func _refresh_team_column(team: int) -> void:
	if _registry == null:
		return
	var ui: Dictionary = _team_ui[team] as Dictionary
	var fid: String = String(_team_faction[team])
	var fdef: Dictionary = _registry.get_faction(fid)
	var opt_fac: OptionButton = ui["opt_faction"] as OptionButton
	var f_idx: int = _faction_ids.find(fid)
	if f_idx >= 0 and opt_fac.selected != f_idx:
		opt_fac.select(f_idx)

	var lbl_desc: Label = ui["lbl_desc"] as Label
	lbl_desc.text = String(fdef.get("description_zh", ""))
	_sync_team_ai_ui(team)

	# Populate faction troop dropdown
	var opt_unit: OptionButton = ui["opt_unit"] as OptionButton
	var prev_sel_uid: String = ""
	var old_ids: Array[String] = ui["unit_ids"] as Array[String]
	if opt_unit.selected >= 0 and opt_unit.selected < old_ids.size():
		prev_sel_uid = old_ids[opt_unit.selected]

	opt_unit.clear()
	var new_ids: Array[String] = []
	var fac_units: Array[Dictionary] = _registry.get_units_by_faction(fid)
	for u in fac_units:
		var uid: String = String(u.get("id", ""))
		var tier: int = int(u.get("tier", 1))
		var role_zh: String = String(UITheme.ROLE_LABELS_ZH.get(String(u.get("role", "")), "兵"))
		var thrown_w: String = String(u.get("thrown_weapon", ""))
		if thrown_w == "throwing_axe":
			role_zh += "·投斧"
		elif thrown_w == "javelin":
			role_zh += "·标枪"
		var wage: int = int(u.get("wage", 0))
		opt_unit.add_item("T%d [%s] %s  (薪%d)" % [tier, role_zh, String(u.get("name_zh", uid)), wage])
		new_ids.append(uid)
	ui["unit_ids"] = new_ids
	if not new_ids.is_empty():
		var restore_idx: int = new_ids.find(prev_sel_uid)
		opt_unit.select(restore_idx if restore_idx >= 0 else new_ids.size() - 1)

	# Rebuild selected squad rows
	var rows_vb: VBoxContainer = ui["rows_vb"] as VBoxContainer
	for ch in rows_vb.get_children():
		ch.queue_free()

	var roster: Array[Dictionary] = _team_roster[team] as Array[Dictionary]
	var total_men: int = 0
	var total_wage: int = 0
	for idx in range(roster.size()):
		var entry: Dictionary = roster[idx]
		var uid: String = String(entry.get("unit_id", ""))
		var udef: Dictionary = _registry.get_unit(uid)
		var members: Array[Dictionary] = _get_roster_members(entry)
		for m in members:
			var m_cnt: int = int(m["count"])
			var m_def: Dictionary = _registry.get_unit(String(m["unit_id"]))
			total_men += m_cnt
			total_wage += m_cnt * int(m_def.get("wage", 0))
		rows_vb.add_child(_create_roster_row(team, idx, entry, udef))

	if roster.is_empty():
		var empty_lbl: Label = _make_label("尚未编入部队，请从下方选择兵种添加", 12, COLOR_DIM)
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rows_vb.add_child(empty_lbl)

	var lbl_summary: Label = ui["lbl_summary"] as Label
	lbl_summary.text = "编队 %d/%d · 总兵力 %d 人 · 周薪 %d" % [roster.size(), MAX_SQUADS_PER_TEAM, total_men, total_wage]
	var btn_add: Button = ui["btn_add"] as Button
	btn_add.disabled = roster.size() >= MAX_SQUADS_PER_TEAM


func _create_roster_row(team: int, idx: int, entry: Dictionary, udef: Dictionary) -> PanelContainer:
	var row_panel: PanelContainer = PanelContainer.new()
	row_panel.add_theme_stylebox_override("panel", _style_row)

	var members: Array[Dictionary] = _get_roster_members(entry)
	var is_mixed: bool = members.size() >= 2

	var outer_vb: VBoxContainer = VBoxContainer.new()
	outer_vb.add_theme_constant_override("separation", 4)
	row_panel.add_child(outer_vb)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	outer_vb.add_child(hb)

	var is_cmd: bool = bool(entry.get("is_commander", false))
	var btn_cmd: Button = _make_button("★" if is_cmd else "☆", Vector2(28.0, 26.0), 13)
	btn_cmd.tooltip_text = "设为统帅亲卫队"
	btn_cmd.add_theme_color_override("font_color", COLOR_GOLD if is_cmd else COLOR_DIM)
	btn_cmd.pressed.connect(func() -> void:
		var roster: Array[Dictionary] = _team_roster[team] as Array[Dictionary]
		for i in range(roster.size()):
			roster[i]["is_commander"] = (i == idx)
		_refresh_team_column(team)
	)
	hb.add_child(btn_cmd)

	var tier: int = int(udef.get("tier", 1))
	var role_zh: String = String(UITheme.ROLE_LABELS_ZH.get(String(udef.get("role", "")), "兵"))
	var thrown_w: String = String(udef.get("thrown_weapon", ""))
	if thrown_w == "throwing_axe":
		role_zh += "·投斧"
	elif thrown_w == "javelin":
		role_zh += "·标枪"
	var cnt: int = int(entry.get("count", 16))
	var name_txt: String = ("%s 等混编 (%d种·%d人)" % [String(udef.get("name_zh", "")), members.size(), cnt]) if is_mixed else ("T%d %s [%s]" % [tier, String(udef.get("name_zh", "")), role_zh])
	var lbl_name: Label = _make_label(name_txt, 12, COLOR_GOLD if is_cmd else (Color(0.86, 0.94, 0.78) if is_mixed else COLOR_TEXT))
	lbl_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl_name.clip_text = true
	hb.add_child(lbl_name)

	if not is_mixed:
		var btn_minus: Button = _make_button("-", Vector2(26.0, 26.0), 13)
		btn_minus.pressed.connect(func() -> void:
			var roster: Array[Dictionary] = _team_roster[team] as Array[Dictionary]
			roster[idx]["count"] = maxi(MIN_SQUAD_COUNT, int(roster[idx]["count"]) - 4)
			_refresh_team_column(team)
		)
		hb.add_child(btn_minus)

		var lbl_cnt: Label = _make_label("%d人" % cnt, 12, COLOR_TEXT)
		lbl_cnt.custom_minimum_size = Vector2(40.0, 0.0)
		lbl_cnt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hb.add_child(lbl_cnt)

		var btn_plus: Button = _make_button("+", Vector2(26.0, 26.0), 13)
		btn_plus.pressed.connect(func() -> void:
			var roster: Array[Dictionary] = _team_roster[team] as Array[Dictionary]
			roster[idx]["count"] = mini(MAX_SQUAD_COUNT, int(roster[idx]["count"]) + 4)
			_refresh_team_column(team)
		)
		hb.add_child(btn_plus)

	if idx > 0:
		var btn_merge_up: Button = _make_button("并↑", Vector2(34.0, 26.0), 11)
		btn_merge_up.tooltip_text = "并入上一组组成多兵种混编方阵"
		btn_merge_up.add_theme_color_override("font_color", Color(0.76, 0.92, 0.72))
		btn_merge_up.pressed.connect(func() -> void: _merge_roster_into(team, idx - 1, idx))
		hb.add_child(btn_merge_up)

	var btn_del: Button = _make_button("×", Vector2(26.0, 26.0), 13)
	btn_del.add_theme_color_override("font_color", Color(0.94, 0.45, 0.42))
	btn_del.pressed.connect(func() -> void:
		var roster: Array[Dictionary] = _team_roster[team] as Array[Dictionary]
		if idx >= 0 and idx < roster.size():
			var was_cmd: bool = bool(roster[idx].get("is_commander", false))
			roster.remove_at(idx)
			if was_cmd and not roster.is_empty():
				roster[0]["is_commander"] = true
		_refresh_team_column(team)
	)
	hb.add_child(btn_del)

	if is_mixed:
		for m in members:
			var m_uid: String = String(m["unit_id"])
			var m_cnt: int = int(m["count"])
			var m_def: Dictionary = _registry.get_unit(m_uid)
			var sub_hb: HBoxContainer = HBoxContainer.new()
			sub_hb.add_theme_constant_override("separation", 5)
			outer_vb.add_child(sub_hb)
			var ind: Control = Control.new()
			ind.custom_minimum_size = Vector2(26.0, 0.0)
			sub_hb.add_child(ind)
			var mlbl: Label = _make_label("T%d %s" % [int(m_def.get("tier", 1)), String(m_def.get("name_zh", m_uid))], 11, COLOR_DIM.lerp(COLOR_TEXT, 0.65))
			mlbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			mlbl.clip_text = true
			sub_hb.add_child(mlbl)
			var bm: Button = _make_button("-", Vector2(24.0, 22.0), 11)
			bm.pressed.connect(func() -> void: _adjust_roster_member(team, idx, m_uid, -4))
			sub_hb.add_child(bm)
			var mcl: Label = _make_label("%d人" % m_cnt, 11, COLOR_TEXT)
			mcl.custom_minimum_size = Vector2(36.0, 0.0)
			mcl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			sub_hb.add_child(mcl)
			var bp: Button = _make_button("+", Vector2(24.0, 22.0), 11)
			bp.pressed.connect(func() -> void: _adjust_roster_member(team, idx, m_uid, 4))
			sub_hb.add_child(bp)
			var bx: Button = _make_button("×", Vector2(24.0, 22.0), 11)
			bx.pressed.connect(func() -> void: _remove_roster_member(team, idx, m_uid))
			sub_hb.add_child(bx)

	return row_panel


func _get_roster_members(entry: Dictionary) -> Array[Dictionary]:
	return CampaignParty.get_group_members(entry)


func _write_roster_members(entry: Dictionary, members: Array[Dictionary]) -> void:
	var total_c: int = 0
	var dom_uid: String = ""
	var dom_cnt: int = -1
	var dom_tier: int = -1
	for m in members:
		var mu: String = String(m["unit_id"])
		var mc: int = int(m["count"])
		total_c += mc
		var mt: int = int(_registry.get_unit(mu).get("tier", 1)) if _registry != null else 1
		if mc > dom_cnt or (mc == dom_cnt and mt > dom_tier):
			dom_cnt = mc
			dom_tier = mt
			dom_uid = mu
	entry["unit_id"] = dom_uid
	entry["count"] = total_c
	if members.size() >= 2:
		entry["composition"] = members
	else:
		entry.erase("composition")


func _merge_roster_into(team: int, dst_idx: int, src_idx: int) -> void:
	var roster: Array[Dictionary] = _team_roster[team] as Array[Dictionary]
	if dst_idx < 0 or dst_idx >= roster.size() or src_idx < 0 or src_idx >= roster.size() or dst_idx == src_idx:
		return
	var dst_e: Dictionary = roster[dst_idx]
	var src_e: Dictionary = roster[src_idx]
	var members: Array[Dictionary] = _get_roster_members(dst_e)
	for sm in _get_roster_members(src_e):
		var s_uid: String = String(sm["unit_id"])
		var s_cnt: int = int(sm["count"])
		var found: bool = false
		for mi in range(members.size()):
			if String(members[mi]["unit_id"]) == s_uid:
				members[mi]["count"] = mini(MAX_SQUAD_COUNT, int(members[mi]["count"]) + s_cnt)
				found = true
				break
		if not found:
			members.append({"unit_id": s_uid, "count": s_cnt})
	if bool(src_e.get("is_commander", false)):
		dst_e["is_commander"] = true
	_write_roster_members(dst_e, members)
	roster[dst_idx] = dst_e
	roster.remove_at(src_idx)
	_refresh_team_column(team)


func _adjust_roster_member(team: int, idx: int, m_uid: String, delta: int) -> void:
	var roster: Array[Dictionary] = _team_roster[team] as Array[Dictionary]
	if idx < 0 or idx >= roster.size():
		return
	var entry: Dictionary = roster[idx]
	var members: Array[Dictionary] = _get_roster_members(entry)
	for mi in range(members.size()):
		if String(members[mi]["unit_id"]) == m_uid:
			members[mi]["count"] = clampi(int(members[mi]["count"]) + delta, MIN_SQUAD_COUNT, MAX_SQUAD_COUNT)
			break
	_write_roster_members(entry, members)
	roster[idx] = entry
	_refresh_team_column(team)


func _remove_roster_member(team: int, idx: int, m_uid: String) -> void:
	var roster: Array[Dictionary] = _team_roster[team] as Array[Dictionary]
	if idx < 0 or idx >= roster.size():
		return
	var entry: Dictionary = roster[idx]
	var members: Array[Dictionary] = _get_roster_members(entry)
	var next_m: Array[Dictionary] = []
	for m in members:
		if String(m["unit_id"]) != m_uid:
			next_m.append(m)
	if next_m.is_empty():
		var was_cmd: bool = bool(entry.get("is_commander", false))
		roster.remove_at(idx)
		if was_cmd and not roster.is_empty():
			roster[0]["is_commander"] = true
	else:
		_write_roster_members(entry, next_m)
		roster[idx] = entry
	_refresh_team_column(team)


func _on_start_pressed() -> void:
	if _params.is_siege():
		_params.has_river = false
	var txt: String = _input_seed.text.strip_edges()
	if txt.is_valid_int():
		_params.seed = maxi(1, int(txt))
	if _opt_battle_size != null and _opt_battle_size.selected >= 0:
		GameSettings.set_battle_size_limit(_opt_battle_size.get_item_id(_opt_battle_size.selected), get_tree())
	if (_team_roster[0] as Array).is_empty():
		_reset_team_roster(0)
	if (_team_roster[1] as Array).is_empty():
		_reset_team_roster(1)
	close_panel()
	battle_configured.emit(
		_params.duplicate_params(),
		String(_team_faction[0]),
		_duplicate_roster(_team_roster[0] as Array[Dictionary]),
		String(_team_faction[1]),
		_duplicate_roster(_team_roster[1] as Array[Dictionary])
	)


func _duplicate_roster(src: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for item in src:
		out.append(item.duplicate(true))
	return out


func _make_label(text: String, font_size: int, color: Color) -> Label:
	return UITheme.make_label(text, font_size, color)


func _make_button(text: String, min_size: Vector2, font_size: int) -> Button:
	var btn: Button = UITheme.make_button(text, min_size, font_size)
	btn.add_theme_stylebox_override("normal", _style_btn_normal)
	btn.add_theme_stylebox_override("hover", _style_btn_hover)
	btn.add_theme_stylebox_override("pressed", _style_btn_active)
	return btn


func _make_box(bg: Color, border: Color, border_w: int) -> StyleBox:
	return UITheme.make_panel_style(bg, border, border_w, 4, 8.0, 5.0)
