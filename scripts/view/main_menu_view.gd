class_name MainMenuView
extends Node3D
## Calardia Main Menu with a live slowly-orbiting 3D 6-kingdom continental tabletop diorama backdrop.
## Routes cleanly into:
## 1. New 6-Kingdom Mercenary Overworld Campaign (choose starting kingdom & company name)
## 2. Continue Saved Campaign (JSON save)
## 3. Custom Field Skirmish / Ladder Siege Assault (existing BattleView)

const CAMPAIGN_SCENE_PATH: String = "res://scenes/campaign.tscn"
const BATTLE_SCENE_PATH: String = "res://scenes/battle.tscn"

var _preview_campaign: CampaignWorld
var _map_mesh: CampaignMapMesh
var _orbit_cam: Camera3D
var _orbit_angle: float = 0.25

var _registry: DataRegistry
var _selected_faction: String = "aurelia"
var _faction_buttons: Dictionary = {}
var _input_company_name: LineEdit
var _lbl_faction_desc: Label
var _menu_card: PanelContainer
var _new_campaign_card: PanelContainer
var _btn_continue: Button
var _lbl_feedback: Label


func _ready() -> void:
	_registry = DataRegistry.new()
	_registry.load_all()

	_setup_live_diorama_backdrop()
	_build_menu_ui()


func _process(delta: float) -> void:
	_orbit_angle += delta * 0.085
	if _orbit_cam != null:
		var r: float = 128.0
		var cam_pos: Vector3 = Vector3(sin(_orbit_angle) * r, 76.0, cos(_orbit_angle) * r)
		_orbit_cam.global_position = cam_pos
		_orbit_cam.look_at(Vector3(0.0, 2.0, 4.0), Vector3.UP)


func _setup_live_diorama_backdrop() -> void:
	var env: Environment = Environment.new()
	var sky: Sky = Sky.new()
	var sky_mat: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.28, 0.42, 0.58)
	sky_mat.sky_horizon_color = Color(0.84, 0.74, 0.58)
	sky_mat.ground_horizon_color = Color(0.24, 0.28, 0.32)
	sky_mat.ground_bottom_color = Color(0.10, 0.13, 0.16)
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.76
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.fog_enabled = true
	env.fog_light_color = Color(0.76, 0.70, 0.58)
	env.fog_density = 0.0012

	var we: WorldEnvironment = WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.89, 0.72)
	sun.light_energy = 1.55
	sun.rotation_degrees = Vector3(-34.0, -40.0, 0.0)
	add_child(sun)

	_orbit_cam = Camera3D.new()
	_orbit_cam.fov = 42.0
	_orbit_cam.near = 0.8
	_orbit_cam.far = 650.0
	_orbit_cam.current = true
	add_child(_orbit_cam)

	# Build the live 6-kingdom 3D continental sandbox behind the title UI
	_preview_campaign = CampaignWorld.new()
	if _preview_campaign.start_new_campaign("aurelia", "预览", 420619, _registry):
		_map_mesh = CampaignMapMesh.new()
		add_child(_map_mesh)
		_map_mesh.build_world_map(_preview_campaign)


func _build_menu_ui() -> void:
	var canvas: CanvasLayer = CanvasLayer.new()
	canvas.layer = 10
	add_child(canvas)

	var root: Control = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.add_child(root)

	# Subtle dark vignette left strip for contrast over the live 3D map
	var dim: ColorRect = ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.05, 0.04, 0.03, 0.36)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(dim)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)

	# 1. Main Title Card
	_menu_card = PanelContainer.new()
	_menu_card.custom_minimum_size = Vector2(540.0, 480.0)
	_menu_card.add_theme_stylebox_override("panel", UITheme.make_panel_style(Color(0.10, 0.09, 0.08, 0.90), UITheme.GOLD, 3, 8, 28.0, 24.0))
	center.add_child(_menu_card)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 14)
	_menu_card.add_child(vb)

	var title: Label = UITheme.make_label("⚔  C A L A R D I A  ⚔", 34, UITheme.GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)

	var sub: Label = UITheme.make_label("卡拉迪亚 · 2.5D 中世纪大世界佣兵战役与即时军团会战", 14, UITheme.TEXT_MAIN)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(sub)

	vb.add_child(HSeparator.new())

	var btn_new: Button = UITheme.make_button("🗺 开始新大世界战役（六国佣兵模式）", Vector2(420.0, 52.0), 17)
	btn_new.add_theme_color_override("font_color", UITheme.GOLD)
	btn_new.add_theme_stylebox_override("normal", UITheme.make_panel_style(Color(0.28, 0.21, 0.11, 0.96), UITheme.GOLD, 2, 5, 12.0, 8.0))
	btn_new.pressed.connect(_open_new_campaign_panel)
	vb.add_child(btn_new)

	_btn_continue = UITheme.make_button("📜 继续上次战役", Vector2(420.0, 48.0), 16)
	var can_cont: bool = CampaignWorld.has_save_file() or (GameSession.active_campaign is CampaignWorld)
	_btn_continue.disabled = not can_cont
	_btn_continue.pressed.connect(_on_continue_campaign)
	vb.add_child(_btn_continue)

	var btn_skirmish: Button = UITheme.make_button("⚔ 自定义会战 / 云梯攻城战", Vector2(420.0, 48.0), 16)
	btn_skirmish.pressed.connect(_on_custom_skirmish)
	vb.add_child(btn_skirmish)

	var btn_quit: Button = UITheme.make_button("退出游戏", Vector2(420.0, 40.0), 14)
	btn_quit.pressed.connect(func() -> void: get_tree().quit())
	vb.add_child(btn_quit)

	_lbl_feedback = UITheme.make_label("", 12, Color(0.96, 0.74, 0.36))
	_lbl_feedback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_lbl_feedback)

	var ver: Label = UITheme.make_label("v0.9 佣兵闭环 · 可旋转六国3D沙盘 · 战前自由编组(上限6队) · 六国56兵种分支树", 11, UITheme.TEXT_DIM)
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(ver)

	# 2. New Campaign Setup Card (hidden initially)
	_build_new_campaign_card(center)


func _build_new_campaign_card(parent: Control) -> void:
	_new_campaign_card = PanelContainer.new()
	_new_campaign_card.custom_minimum_size = Vector2(780.0, 540.0)
	_new_campaign_card.visible = false
	_new_campaign_card.add_theme_stylebox_override("panel", UITheme.make_panel_style(Color(0.10, 0.09, 0.08, 0.94), UITheme.GOLD, 3, 8, 24.0, 20.0))
	parent.add_child(_new_campaign_card)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	_new_campaign_card.add_child(vb)

	var t: Label = UITheme.make_label("🗺 创建六国佣兵战役", 24, UITheme.GOLD)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)

	var name_row: HBoxContainer = HBoxContainer.new()
	name_row.alignment = BoxContainer.ALIGNMENT_CENTER
	name_row.add_theme_constant_override("separation", 10)
	vb.add_child(name_row)
	name_row.add_child(UITheme.make_label("佣兵团名称：", 14, UITheme.TEXT_MAIN))
	_input_company_name = LineEdit.new()
	_input_company_name.text = "卡拉迪亚自由佣兵团"
	_input_company_name.custom_minimum_size = Vector2(280.0, 34.0)
	_input_company_name.add_theme_font_size_override("font_size", 14)
	name_row.add_child(_input_company_name)

	vb.add_child(UITheme.make_label("选择启程王国（将携该国 20 名初始部曲与 650 第纳尔在王都外启程）：", 13, UITheme.TEXT_DIM))

	var grid: GridContainer = GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	vb.add_child(grid)

	_faction_buttons.clear()
	for fid in _registry.get_all_faction_ids():
		var fdef: Dictionary = _registry.get_faction(fid)
		var btn: Button = UITheme.make_button(String(fdef.get("name_zh", fid)), Vector2(226.0, 48.0), 15)
		var fid_cap: String = fid
		btn.pressed.connect(func() -> void: _select_faction(fid_cap))
		grid.add_child(btn)
		_faction_buttons[fid] = btn

	var desc_panel: PanelContainer = PanelContainer.new()
	desc_panel.custom_minimum_size = Vector2(0.0, 120.0)
	desc_panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 1, 5, 14.0, 10.0))
	vb.add_child(desc_panel)

	_lbl_faction_desc = UITheme.make_label("", 13, UITheme.TEXT_MAIN)
	_lbl_faction_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_panel.add_child(_lbl_faction_desc)

	var footer: HBoxContainer = HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 16)
	vb.add_child(footer)

	var btn_back: Button = UITheme.make_button("返回", Vector2(140.0, 44.0), 15)
	btn_back.pressed.connect(func() -> void:
		_new_campaign_card.visible = false
		_menu_card.visible = true
	)
	footer.add_child(btn_back)

	var btn_launch: Button = UITheme.make_button("⚔ 扬旗启程 · 进入六国沙盘！", Vector2(290.0, 46.0), 16)
	btn_launch.add_theme_color_override("font_color", UITheme.GOLD)
	btn_launch.add_theme_stylebox_override("normal", UITheme.make_panel_style(Color(0.32, 0.24, 0.12, 0.96), UITheme.GOLD, 2, 5, 12.0, 8.0))
	btn_launch.pressed.connect(_on_launch_new_campaign)
	footer.add_child(btn_launch)

	_select_faction("aurelia")


func _open_new_campaign_panel() -> void:
	_menu_card.visible = false
	_new_campaign_card.visible = true


func _select_faction(fid: String) -> void:
	_selected_faction = fid
	for k in _faction_buttons.keys():
		var btn: Button = _faction_buttons[k] as Button
		var fdef: Dictionary = _registry.get_faction(String(k))
		var pri: Color = Color.from_string(String(fdef.get("primary_color", "#9E2A2B")), UITheme.GOLD)
		if String(k) == fid:
			btn.add_theme_stylebox_override("normal", UITheme.make_panel_style(pri.darkened(0.35), UITheme.GOLD, 2, 5, 8.0, 6.0))
			btn.add_theme_color_override("font_color", UITheme.GOLD)
		else:
			btn.add_theme_stylebox_override("normal", UITheme.make_panel_style(UITheme.BG_ROW, UITheme.BORDER_MUTED, 1, 5, 8.0, 6.0))
			btn.add_theme_color_override("font_color", UITheme.TEXT_MAIN)

	var sel_def: Dictionary = _registry.get_faction(fid)
	_lbl_faction_desc.text = "【%s · %s】\n\n%s" % [
		String(sel_def.get("name_zh", fid)),
		String(sel_def.get("name_en", "")),
		String(sel_def.get("description_zh", "")),
	]


func _on_launch_new_campaign() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	var cname: String = _input_company_name.text.strip_edges()
	if cname.is_empty():
		cname = "卡拉迪亚自由佣兵团"
	var seed_val: int = int(Time.get_unix_time_from_system()) % 899999 + 100000
	if not cw.start_new_campaign(_selected_faction, cname, seed_val, _registry):
		_lbl_feedback.text = "战役初始化失败！"
		return
	cw.save_to_file()
	GameSession.start_campaign_mode(cw)
	get_tree().change_scene_to_file(CAMPAIGN_SCENE_PATH)


func _on_continue_campaign() -> void:
	if CampaignWorld.has_save_file():
		var cw: CampaignWorld = CampaignWorld.new()
		if cw.load_from_file(GameSession.DEFAULT_SAVE_PATH, _registry):
			GameSession.start_campaign_mode(cw)
			get_tree().change_scene_to_file(CAMPAIGN_SCENE_PATH)
			return
	if GameSession.active_campaign is CampaignWorld:
		GameSession.mode = "campaign"
		get_tree().change_scene_to_file(CAMPAIGN_SCENE_PATH)
		return
	_lbl_feedback.text = "未找到可用战役存档。"


func _on_custom_skirmish() -> void:
	GameSession.start_skirmish_mode()
	get_tree().change_scene_to_file(BATTLE_SCENE_PATH)
