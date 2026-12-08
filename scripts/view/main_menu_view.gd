class_name MainMenuView
extends Node3D
## Calardia Main Menu with hand-painted medieval key-art backdrop and Bannerlord left navigation curtain.
## Routes cleanly into:
## 1. New 6-Kingdom Mercenary Overworld Campaign (choose starting kingdom & company name)
## 2. Continue Saved Campaign (JSON save)
## 3. Custom Field Skirmish / Ladder Siege Assault (existing BattleView)

const CAMPAIGN_SCENE_PATH: String = "res://scenes/campaign.tscn"
const BATTLE_SCENE_PATH: String = "res://scenes/battle.tscn"
const INTRO_SCENE_PATH: String = "res://scenes/campaign_intro_2d.tscn"
const MENU_BG_PATH: String = "res://assets/ui/main_menu_bg.jpg"
const MENU_BG_CLEAN_PATH: String = "res://assets/ui/main_menu_bg_clean.jpg"
const MENU_BG_CLOTH_PATH: String = "res://assets/ui/main_menu_bg_cloth_layer.png"
const MENU_BG_MASK_PATH: String = "res://assets/ui/main_menu_bg_motion_mask.png"
const MENU_BG_SHADER_PATH: String = "res://assets/shaders/main_menu_living_bg.gdshader"
const PRELOAD_PATHS: Array[String] = [
	INTRO_SCENE_PATH,
	CAMPAIGN_SCENE_PATH,
	CampaignIntro2DView.PLATE_SHADER_PATH,
]
const TRANSITION_FADE_SEC: float = 0.22

var _registry: DataRegistry
var _selected_faction: String = "aurelia"
var _selected_color_hex: String = "#2E6899"
var _user_picked_color: bool = false
var _faction_buttons: Dictionary = {}
var _color_buttons: Dictionary = {}
var _lbl_color_name: Label
var _input_company_name: LineEdit
var _faction_desc_panel: PanelContainer
var _lbl_faction_desc: Label
var _lbl_new_campaign_feedback: Label
var _menu_card: Control
var _modal_dim: ColorRect
var _new_campaign_card: PanelContainer
var _overwrite_confirm_card: PanelContainer
var _tutorial_card: PanelContainer
var _chk_new_campaign_tutorial: CheckBox
var _chk_new_campaign_intro: CheckBox
var _btn_continue: Button
var _btn_load_save: Button
var _btn_continue_tutorial: Button
var _save_load_modal: CampaignSaveLoadModal
var _settings_modal: GameSettingsModal
var _bg_shader_mat: ShaderMaterial = null
var _bg_anim_time: float = 0.0
var _bg_parallax: Vector2 = Vector2.ZERO
var _atmosphere_overlay: MainMenuAtmosphere = null
var _lbl_feedback: Label
var _launching: bool = false
var _preloads_started: bool = false
var _transition_layer: CanvasLayer
var _transition_curtain: ColorRect
var _transition_label: Label
var _transition_active: bool = false
var _transition_elapsed: float = 0.0
var _pending_scene_path: String = ""
var _pending_new_campaign_save_path: String = ""
var _pending_new_campaign_play_intro: bool = false
var _pending_new_campaign_cw: CampaignWorld = null
var _pending_new_campaign_ok: bool = false
var _campaign_build_thread: Thread = null
var _pending_continue_path: String = ""


func _ready() -> void:
	_registry = DataRegistry.new()
	_registry.load_all()
	GameSession.tutorial.ensure_prefs_loaded()
	GameSettings.ensure_loaded_and_applied(get_tree())

	_build_menu_ui()
	_build_transition_curtain()
	var bgm: Node = _get_bgm()
	if bgm != null and not _launching:
		bgm.call("play_context", "main_menu", 1.2)
	if _is_interactive_gui():
		call_deferred("_start_background_preloads")


func _exit_tree() -> void:
	if _campaign_build_thread != null:
		if _campaign_build_thread.is_started():
			_campaign_build_thread.wait_to_finish()
		_campaign_build_thread = null


static func _is_interactive_gui() -> bool:
	return DisplayServer.get_name() != "headless"


func _start_background_preloads() -> void:
	if _preloads_started or not _is_interactive_gui():
		return
	_preloads_started = true
	for p: String in PRELOAD_PATHS:
		var st: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(p)
		if st == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE or st == ResourceLoader.THREAD_LOAD_FAILED:
			ResourceLoader.load_threaded_request(p)


func _build_transition_curtain() -> void:
	_transition_layer = CanvasLayer.new()
	_transition_layer.name = "TransitionCurtainLayer"
	_transition_layer.layer = 120
	add_child(_transition_layer)

	_transition_curtain = ColorRect.new()
	_transition_curtain.set_anchors_preset(Control.PRESET_FULL_RECT)
	_transition_curtain.color = Color(0.025, 0.020, 0.016, 1.0)
	_transition_curtain.modulate.a = 0.0
	_transition_curtain.visible = false
	_transition_curtain.mouse_filter = Control.MOUSE_FILTER_STOP
	_transition_layer.add_child(_transition_curtain)

	var cc: CenterContainer = CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_transition_curtain.add_child(cc)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 10)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cc.add_child(vb)

	var crown: TextureRect = UITheme.make_crown_emblem(Vector2(84.0, 78.0))
	vb.add_child(crown)

	_transition_label = UITheme.make_label("序章启幕 · 《空冕》", 16, UITheme.GOLD)
	_transition_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_transition_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(_transition_label)


func _begin_transition_curtain(scene_path: String, label_text: String) -> void:
	_transition_active = true
	_transition_elapsed = 0.0
	_pending_scene_path = scene_path
	if _transition_label != null:
		_transition_label.text = label_text
	if _transition_curtain != null:
		_transition_curtain.visible = true
		_transition_curtain.modulate.a = 0.0
	var bgm: Node = _get_bgm()
	if bgm != null and scene_path == INTRO_SCENE_PATH:
		bgm.call("stop_bgm", 0.35)
	if not scene_path.is_empty():
		var st: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(scene_path)
		if st == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE or st == ResourceLoader.THREAD_LOAD_FAILED:
			ResourceLoader.load_threaded_request(scene_path)


func _cancel_transition_curtain() -> void:
	_transition_active = false
	_transition_elapsed = 0.0
	_pending_scene_path = ""
	_pending_new_campaign_save_path = ""
	_pending_new_campaign_cw = null
	_pending_continue_path = ""
	_launching = false
	if _transition_curtain != null:
		_transition_curtain.visible = false
		_transition_curtain.modulate.a = 0.0


func _process(delta: float) -> void:
	if _is_interactive_gui() and _bg_shader_mat != null:
		_bg_anim_time += delta
		_bg_shader_mat.set_shader_parameter("anim_time", _bg_anim_time)
		var vp: Viewport = get_viewport()
		if vp != null:
			var vsz: Vector2 = vp.get_visible_rect().size
			if vsz.x > 1.0 and vsz.y > 1.0:
				var mpos: Vector2 = vp.get_mouse_position()
				var target_p: Vector2 = Vector2(
					clampf((mpos.x / vsz.x) - 0.5, -0.5, 0.5) * 0.011,
					clampf((mpos.y / vsz.y) - 0.5, -0.5, 0.5) * 0.008
				)
				_bg_parallax = _bg_parallax.lerp(target_p, clampf(delta * 2.8, 0.0, 1.0))
				_bg_shader_mat.set_shader_parameter("parallax_offset", _bg_parallax)
	if not _transition_active:
		return
	_transition_elapsed += delta
	var t: float = clampf(_transition_elapsed / TRANSITION_FADE_SEC, 0.0, 1.0)
	if _transition_curtain != null:
		_transition_curtain.modulate.a = t * t * (3.0 - 2.0 * t)
	if t < 1.0:
		return

	# 1. Wait for background CampaignWorld build if launching a new campaign
	if _campaign_build_thread != null:
		if _campaign_build_thread.is_alive():
			return
		_campaign_build_thread.wait_to_finish()
		_campaign_build_thread = null
		var cw: CampaignWorld = _pending_new_campaign_cw
		var save_path: String = _pending_new_campaign_save_path
		var play_intro: bool = _pending_new_campaign_play_intro
		_pending_new_campaign_cw = null
		if not _pending_new_campaign_ok or cw == null:
			_cancel_transition_curtain()
			_show_new_campaign_error("战役初始化失败！")
			return
		if not cw.save_to_file(save_path):
			var detail: String = ("（%s）" % cw.last_save_error) if not cw.last_save_error.is_empty() else ""
			_cancel_transition_curtain()
			_show_new_campaign_error("⚠ 初始存档写入失败%s，请检查磁盘空间或权限。" % detail)
			return
		if _chk_new_campaign_tutorial != null and _chk_new_campaign_tutorial.button_pressed:
			GameSession.tutorial.start_full_tutorial()
		else:
			GameSession.tutorial.stop_tutorial(false)
		GameSession.start_campaign_mode(cw)
		GameSession.intro_replay = false
		_pending_scene_path = INTRO_SCENE_PATH if play_intro else CAMPAIGN_SCENE_PATH

	# 2. Load saved campaign after fade-to-black so click SFX never stutters
	if not _pending_continue_path.is_empty():
		var load_path: String = _pending_continue_path
		_pending_continue_path = ""
		var cw_load: CampaignWorld = CampaignWorld.new()
		if not cw_load.load_from_file(load_path, _registry):
			_cancel_transition_curtain()
			_lbl_feedback.text = "正式战役存档及备份均已损坏，无法读取。"
			return
		GameSession.start_campaign_mode(cw_load)
		_pending_scene_path = CAMPAIGN_SCENE_PATH

	if _pending_scene_path.is_empty():
		return

	# 3. Wait for preloaded PackedScene if still loading on worker thread, then swap instantaneously
	var status: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(_pending_scene_path)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return
	var target_path: String = _pending_scene_path
	_transition_active = false
	_pending_scene_path = ""
	if status == ResourceLoader.THREAD_LOAD_LOADED:
		var packed: PackedScene = ResourceLoader.load_threaded_get(target_path) as PackedScene
		if packed != null:
			get_tree().change_scene_to_packed(packed)
			return
	get_tree().change_scene_to_file(target_path)


func _get_bgm() -> Node:
	var tree: SceneTree = get_tree()
	return tree.root.get_node_or_null("BgmManager") if (tree != null and tree.root != null) else null


func _sync_modal_dim() -> void:
	if _modal_dim == null:
		return
	var any_sub: bool = (
		(_new_campaign_card != null and _new_campaign_card.visible)
		or (_tutorial_card != null and _tutorial_card.visible)
		or (_overwrite_confirm_card != null and _overwrite_confirm_card.visible)
	)
	_modal_dim.visible = any_sub
	if _atmosphere_overlay != null:
		var any_overlay: bool = any_sub or (_save_load_modal != null and _save_load_modal.visible) or (_settings_modal != null and _settings_modal.visible)
		_atmosphere_overlay.set_dimmed(any_overlay)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.pressed and not kev.echo and kev.keycode == KEY_ESCAPE:
			if _save_load_modal != null and _save_load_modal.visible:
				_save_load_modal.close_modal()
			elif _settings_modal != null and _settings_modal.visible:
				_settings_modal.close_modal()
			elif _overwrite_confirm_card != null and _overwrite_confirm_card.visible:
				_overwrite_confirm_card.visible = false
				_new_campaign_card.visible = true
				_sync_modal_dim()
			elif _tutorial_card != null and _tutorial_card.visible:
				_tutorial_card.visible = false
				_menu_card.visible = true
				_sync_modal_dim()
			elif _new_campaign_card != null and _new_campaign_card.visible:
				_new_campaign_card.visible = false
				_menu_card.visible = true
				_sync_modal_dim()


func _peek_continue_summary(mem_formal: bool, can_cont: bool) -> String:
	if not can_cont:
		return "暂无正式战役存档"
	var latest: Dictionary = CampaignSaveStore.find_most_recent_slot(_registry)
	if not latest.is_empty():
		return "%s · 第 %d 天 · %d 金" % [
			String(latest.get("warband_name", "自由佣兵团")),
			int(latest.get("day", 1)),
			int(latest.get("gold", 0)),
		]
	if mem_formal:
		var cw: CampaignWorld = GameSession.active_campaign as CampaignWorld
		if cw != null and cw.player != null:
			return "%s · 第 %d 天 · %d 金" % [cw.player.name_zh, cw.get_current_day(), cw.player.gold]
	return "继续上次保存的六国佣兵征程"


func _refresh_save_nav_buttons() -> void:
	var mem_formal: bool = (GameSession.active_campaign is CampaignWorld) and not (GameSession.active_campaign as CampaignWorld).is_tutorial_campaign
	var has_any_disk: bool = CampaignSaveStore.has_any_formal_save()
	var can_cont: bool = has_any_disk or mem_formal
	var save_sub: String = _peek_continue_summary(mem_formal, can_cont)
	if _btn_continue != null:
		_btn_continue.disabled = not can_cont
		if _btn_continue.has_meta("nav_subtitle"):
			(_btn_continue.get_meta("nav_subtitle") as Label).text = save_sub
		if not can_cont and _btn_continue.has_meta("nav_title"):
			(_btn_continue.get_meta("nav_title") as Label).add_theme_color_override("font_color", Color(0.50, 0.45, 0.38, 0.75))
			(_btn_continue.get_meta("nav_subtitle") as Label).add_theme_color_override("font_color", Color(0.44, 0.40, 0.34, 0.65))
		elif _btn_continue.has_meta("nav_title"):
			(_btn_continue.get_meta("nav_title") as Label).add_theme_color_override("font_color", UITheme.GOLD.lightened(0.10))
			(_btn_continue.get_meta("nav_subtitle") as Label).add_theme_color_override("font_color", UITheme.TEXT_DIM)

	var existing_count: int = 0
	for slot: Dictionary in CampaignSaveStore.list_formal_slots(_registry):
		if bool(slot.get("exists", false)):
			existing_count += 1
	if _btn_load_save != null:
		_btn_load_save.disabled = (existing_count == 0)
		var load_sub: String = ("管理全部 6 个存档槽（已有 %d 份）" % existing_count) if existing_count > 0 else "暂无可读取存档"
		if _btn_load_save.has_meta("nav_subtitle"):
			(_btn_load_save.get_meta("nav_subtitle") as Label).text = load_sub
		if existing_count == 0 and _btn_load_save.has_meta("nav_title"):
			(_btn_load_save.get_meta("nav_title") as Label).add_theme_color_override("font_color", Color(0.50, 0.45, 0.38, 0.75))
			(_btn_load_save.get_meta("nav_subtitle") as Label).add_theme_color_override("font_color", Color(0.44, 0.40, 0.34, 0.65))
		elif _btn_load_save.has_meta("nav_title"):
			(_btn_load_save.get_meta("nav_title") as Label).add_theme_color_override("font_color", UITheme.TEXT_MAIN)
			(_btn_load_save.get_meta("nav_subtitle") as Label).add_theme_color_override("font_color", UITheme.TEXT_DIM)


func _build_menu_ui() -> void:
	var canvas: CanvasLayer = CanvasLayer.new()
	canvas.layer = 10
	add_child(canvas)

	var root: Control = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.add_child(root)

	# 0. Full-bleed hand-painted medieval key-art backdrop
	var bg_fallback: ColorRect = ColorRect.new()
	bg_fallback.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg_fallback.color = Color(0.055, 0.048, 0.040, 1.0)
	bg_fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bg_fallback)

	var bg_art: TextureRect = TextureRect.new()
	bg_art.name = "MainMenuBackdrop"
	bg_art.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ResourceLoader.exists(MENU_BG_PATH):
		bg_art.texture = load(MENU_BG_PATH) as Texture2D
	if _is_interactive_gui() and ResourceLoader.exists(MENU_BG_SHADER_PATH) and ResourceLoader.exists(MENU_BG_MASK_PATH) and ResourceLoader.exists(MENU_BG_CLEAN_PATH) and ResourceLoader.exists(MENU_BG_CLOTH_PATH):
		var sh: Shader = load(MENU_BG_SHADER_PATH) as Shader
		var mtex: Texture2D = load(MENU_BG_MASK_PATH) as Texture2D
		var clean_tex: Texture2D = load(MENU_BG_CLEAN_PATH) as Texture2D
		var cloth_tex: Texture2D = load(MENU_BG_CLOTH_PATH) as Texture2D
		if sh != null and mtex != null and clean_tex != null and cloth_tex != null:
			bg_art.texture = clean_tex
			_bg_shader_mat = ShaderMaterial.new()
			_bg_shader_mat.shader = sh
			_bg_shader_mat.set_shader_parameter("cloth_layer", cloth_tex)
			_bg_shader_mat.set_shader_parameter("motion_mask", mtex)
			_bg_shader_mat.set_shader_parameter("anim_time", 0.0)
			_bg_shader_mat.set_shader_parameter("parallax_offset", Vector2.ZERO)
			_bg_shader_mat.set_shader_parameter("wind_strength", 1.0)
			bg_art.material = _bg_shader_mat
	root.add_child(bg_art)

	_atmosphere_overlay = MainMenuAtmosphere.new()
	_atmosphere_overlay.name = "MainMenuAtmosphere"
	root.add_child(_atmosphere_overlay)

	# 1. Bannerlord-style Left Vertical Translucent Gradient Curtain (blends softly into the key art)
	_menu_card = Control.new()
	_menu_card.name = "MainMenuCurtain"
	_menu_card.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_menu_card)

	var grad: Gradient = Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.42, 0.72, 1.0])
	grad.colors = PackedColorArray([
		Color(0.045, 0.038, 0.032, 0.84),
		Color(0.045, 0.038, 0.032, 0.66),
		Color(0.045, 0.038, 0.032, 0.24),
		Color(0.045, 0.038, 0.032, 0.0),
	])
	var grad_tex: GradientTexture2D = GradientTexture2D.new()
	grad_tex.gradient = grad
	grad_tex.width = 256
	grad_tex.height = 4
	grad_tex.fill_from = Vector2(0.0, 0.5)
	grad_tex.fill_to = Vector2(1.0, 0.5)

	var curtain_bg: TextureRect = TextureRect.new()
	curtain_bg.name = "LeftGradientCurtain"
	curtain_bg.texture = grad_tex
	curtain_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	curtain_bg.stretch_mode = TextureRect.STRETCH_SCALE
	curtain_bg.anchor_left = 0.0
	curtain_bg.anchor_top = 0.0
	curtain_bg.anchor_right = 0.46
	curtain_bg.anchor_bottom = 1.0
	curtain_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_card.add_child(curtain_bg)

	# Forged wrought-iron & antique-gold double filigree vertical border along the left curtain
	var edge_ink: ColorRect = ColorRect.new()
	edge_ink.anchor_left = 0.0
	edge_ink.anchor_top = 0.0
	edge_ink.anchor_right = 0.0
	edge_ink.anchor_bottom = 1.0
	edge_ink.offset_left = 17.0
	edge_ink.offset_right = 21.0
	edge_ink.offset_top = 24.0
	edge_ink.offset_bottom = -24.0
	edge_ink.color = Color(0.045, 0.035, 0.025, 0.72)
	edge_ink.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_card.add_child(edge_ink)

	var edge_line: ColorRect = ColorRect.new()
	edge_line.anchor_left = 0.0
	edge_line.anchor_top = 0.0
	edge_line.anchor_right = 0.0
	edge_line.anchor_bottom = 1.0
	edge_line.offset_left = 18.0
	edge_line.offset_right = 20.0
	edge_line.offset_top = 26.0
	edge_line.offset_bottom = -26.0
	edge_line.color = Color(0.80, 0.64, 0.36, 0.50)
	edge_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_card.add_child(edge_line)

	var nav_margin: MarginContainer = MarginContainer.new()
	nav_margin.anchor_left = 0.0
	nav_margin.anchor_top = 0.0
	nav_margin.anchor_right = 0.0
	nav_margin.anchor_bottom = 1.0
	nav_margin.offset_left = 36.0
	nav_margin.offset_right = 408.0
	nav_margin.offset_top = 0.0
	nav_margin.offset_bottom = 0.0
	nav_margin.add_theme_constant_override("margin_left", 8)
	nav_margin.add_theme_constant_override("margin_right", 8)
	nav_margin.add_theme_constant_override("margin_top", 28)
	nav_margin.add_theme_constant_override("margin_bottom", 22)
	nav_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_card.add_child(nav_margin)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nav_margin.add_child(vb)

	# Title Crest Block
	var header_vb: VBoxContainer = VBoxContainer.new()
	header_vb.add_theme_constant_override("separation", 3)
	header_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(header_vb)

	var crown_wrap: HBoxContainer = HBoxContainer.new()
	crown_wrap.alignment = BoxContainer.ALIGNMENT_CENTER
	crown_wrap.custom_minimum_size = Vector2(320.0, 0.0)
	crown_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_vb.add_child(crown_wrap)
	crown_wrap.add_child(UITheme.make_crown_emblem(Vector2(88.0, 82.0)))

	var title: Label = UITheme.make_label("空  冕", 40, UITheme.GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header_vb.add_child(title)

	var en_title: Label = UITheme.make_label("T H E   E M P T Y   C R O W N", 12, Color(0.84, 0.72, 0.46, 0.88))
	en_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header_vb.add_child(en_title)

	header_vb.add_child(UITheme.make_divider(300.0, 18.0))

	var top_gap: Control = Control.new()
	top_gap.custom_minimum_size = Vector2(0.0, 10.0)
	top_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(top_gap)

	# Bannerlord Vertical Navigation Stack
	_btn_continue = UITheme.make_menu_nav_button("继续征程", "暂无正式战役存档", Vector2(320.0, 54.0))
	_btn_continue.pressed.connect(_on_continue_campaign)
	vb.add_child(_btn_continue)

	_btn_load_save = UITheme.make_menu_nav_button("读取存档", "暂无可读取存档", Vector2(320.0, 50.0))
	_btn_load_save.pressed.connect(_open_load_save_modal)
	vb.add_child(_btn_load_save)

	_refresh_save_nav_buttons()

	var btn_new: Button = UITheme.make_menu_nav_button("开始新战役", "六国佣兵沙盘 · 自由建团", Vector2(320.0, 52.0))
	if btn_new.has_meta("nav_title"):
		(btn_new.get_meta("nav_title") as Label).add_theme_color_override("font_color", UITheme.GOLD)
	btn_new.pressed.connect(_open_new_campaign_panel)
	vb.add_child(btn_new)

	var btn_skirmish: Button = UITheme.make_menu_nav_button("自定义会战", "野战对决与云梯攻城演练", Vector2(320.0, 50.0))
	btn_skirmish.pressed.connect(_on_custom_skirmish)
	vb.add_child(btn_skirmish)

	var btn_tutorial: Button = UITheme.make_menu_nav_button("新手教程", "沙盘经营与 3D 战场指挥实操", Vector2(320.0, 50.0))
	if btn_tutorial.has_meta("nav_title"):
		(btn_tutorial.get_meta("nav_title") as Label).add_theme_color_override("font_color", Color(0.84, 0.90, 0.72))
	btn_tutorial.pressed.connect(_open_tutorial_panel)
	vb.add_child(btn_tutorial)

	var btn_intro: Button = UITheme.make_menu_nav_button("观看序章 · 空冕", "", Vector2(320.0, 40.0))
	btn_intro.add_theme_font_size_override("font_size", 15)
	btn_intro.add_theme_color_override("font_color", Color(0.86, 0.78, 0.58))
	btn_intro.pressed.connect(_on_watch_intro)
	vb.add_child(btn_intro)

	var btn_settings: Button = UITheme.make_menu_nav_button("游戏设置", "音量、显示模式、分辨率与同屏规模", Vector2(320.0, 48.0))
	btn_settings.pressed.connect(_open_settings_modal)
	vb.add_child(btn_settings)

	var btn_quit: Button = UITheme.make_menu_nav_button("退出游戏", "", Vector2(320.0, 40.0))
	btn_quit.add_theme_font_size_override("font_size", 15)
	btn_quit.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	btn_quit.pressed.connect(func() -> void: get_tree().quit())
	vb.add_child(btn_quit)

	var bottom_spacer: Control = Control.new()
	bottom_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bottom_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(bottom_spacer)

	_lbl_feedback = UITheme.make_label("", 12, Color(0.96, 0.74, 0.36))
	_lbl_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_lbl_feedback)

	var ver: Label = UITheme.make_label("v0.19.1 游戏难度设置（NPC 战术 AI 档位）· 战场音效平衡与手绘 2D 序章", 11, UITheme.TEXT_DIM)
	vb.add_child(ver)

	# Soft dimmed backdrop shown ONLY when a setup/tutorial/confirm modal card is open
	_modal_dim = ColorRect.new()
	_modal_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal_dim.color = Color(0.04, 0.035, 0.03, 0.56)
	_modal_dim.visible = false
	_modal_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(_modal_dim)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)

	# 2. New Campaign Setup Card (hidden initially)
	_build_new_campaign_card(center)

	# 2b. Overwrite Confirmation Card (hidden initially)
	_build_overwrite_confirm_card(center)

	# 3. Beginner Tutorial Selection Card (hidden initially)
	_build_tutorial_card(center)

	# 4. 6-Slot Save Archive Modal (hidden initially)
	_save_load_modal = CampaignSaveLoadModal.new()
	_save_load_modal.name = "MainMenuSaveLoadModal"
	_save_load_modal.closed.connect(_on_save_load_modal_closed)
	_save_load_modal.load_slot_requested.connect(_on_load_slot_from_menu)
	_save_load_modal.delete_slot_requested.connect(_on_delete_slot_from_menu)
	root.add_child(_save_load_modal)

	# 5. Unified Audio & Video Settings Modal (hidden initially)
	_settings_modal = GameSettingsModal.new()
	_settings_modal.name = "MainMenuSettingsModal"
	_settings_modal.closed.connect(_on_settings_modal_closed)
	root.add_child(_settings_modal)


func _build_new_campaign_card(parent: Control) -> void:
	_new_campaign_card = PanelContainer.new()
	_new_campaign_card.custom_minimum_size = Vector2(760.0, 520.0)
	_new_campaign_card.visible = false
	_new_campaign_card.add_theme_stylebox_override("panel", UITheme.make_panel_style(Color(0.105, 0.088, 0.072, 0.96), UITheme.GOLD, 3, 4, 22.0, 16.0))
	parent.add_child(_new_campaign_card)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	_new_campaign_card.add_child(vb)

	var t: Label = UITheme.make_label("创建六国佣兵战役", 24, UITheme.GOLD)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)

	vb.add_child(UITheme.make_divider(640.0, 12.0))

	var name_row: HBoxContainer = HBoxContainer.new()
	name_row.alignment = BoxContainer.ALIGNMENT_CENTER
	name_row.add_theme_constant_override("separation", 10)
	vb.add_child(name_row)
	name_row.add_child(UITheme.make_label("佣兵团名称：", 14, UITheme.TEXT_MAIN))
	_input_company_name = LineEdit.new()
	_input_company_name.text = "穹下自由佣兵团"
	_input_company_name.custom_minimum_size = Vector2(280.0, 34.0)
	_input_company_name.add_theme_font_size_override("font_size", 14)
	_input_company_name.add_theme_color_override("font_color", UITheme.TEXT_MAIN)
	_input_company_name.add_theme_stylebox_override("normal", UITheme.make_panel_style(Color(0.09, 0.075, 0.06, 0.96), UITheme.BORDER_MUTED, 1, 2, 10.0, 5.0))
	_input_company_name.add_theme_stylebox_override("focus", UITheme.make_panel_style(Color(0.115, 0.094, 0.072, 0.98), UITheme.GOLD, 1, 2, 10.0, 5.0))
	_input_company_name.text_submitted.connect(func(_t: String) -> void: _input_company_name.release_focus())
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

	_faction_desc_panel = PanelContainer.new()
	_faction_desc_panel.custom_minimum_size = Vector2(0.0, 108.0)
	_faction_desc_panel.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 1, 14.0, 10.0, UITheme.GOLD, 4.0))
	vb.add_child(_faction_desc_panel)

	_lbl_faction_desc = UITheme.make_label("", 13, UITheme.TEXT_MAIN)
	_lbl_faction_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_faction_desc_panel.add_child(_lbl_faction_desc)

	var color_row: HBoxContainer = HBoxContainer.new()
	color_row.alignment = BoxContainer.ALIGNMENT_CENTER
	color_row.add_theme_constant_override("separation", 8)
	vb.add_child(color_row)
	color_row.add_child(UITheme.make_label("战团旗帜色：", 14, UITheme.TEXT_MAIN))
	_color_buttons.clear()
	for entry: Dictionary in BattleSetup.HERALDRY_PALETTE:
		var hex_str: String = String(entry["hex"])
		var name_zh: String = String(entry["name_zh"])
		var sw_btn: Button = UITheme.make_button("", Vector2(34.0, 28.0), 13)
		sw_btn.name = "ColorSwatch_" + hex_str.substr(1)
		sw_btn.tooltip_text = "%s (%s)" % [name_zh, hex_str]
		var hex_cap: String = hex_str
		sw_btn.pressed.connect(func() -> void: _select_color(hex_cap, true))
		color_row.add_child(sw_btn)
		_color_buttons[hex_str] = sw_btn
	_lbl_color_name = UITheme.make_label("", 13, UITheme.GOLD)
	_lbl_color_name.custom_minimum_size = Vector2(68.0, 0.0)
	color_row.add_child(_lbl_color_name)

	var opt_row: HBoxContainer = HBoxContainer.new()
	opt_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(opt_row)
	_chk_new_campaign_tutorial = CheckBox.new()
	_chk_new_campaign_tutorial.text = "同时开启新手操作引导（战役沙盘 + 首次 3D 战场，可随时关闭）"
	_chk_new_campaign_tutorial.button_pressed = true
	_chk_new_campaign_tutorial.focus_mode = Control.FOCUS_NONE
	_chk_new_campaign_tutorial.add_theme_font_size_override("font_size", 13)
	_chk_new_campaign_tutorial.add_theme_color_override("font_color", Color(0.78, 0.84, 0.66))
	opt_row.add_child(_chk_new_campaign_tutorial)

	var intro_row: HBoxContainer = HBoxContainer.new()
	intro_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(intro_row)
	_chk_new_campaign_intro = CheckBox.new()
	_chk_new_campaign_intro.text = "启程前播放序章动画《空冕》（约 2 分钟，按住 Esc 可跳过）"
	_chk_new_campaign_intro.button_pressed = true
	_chk_new_campaign_intro.focus_mode = Control.FOCUS_NONE
	_chk_new_campaign_intro.add_theme_font_size_override("font_size", 13)
	_chk_new_campaign_intro.add_theme_color_override("font_color", Color(0.88, 0.78, 0.56))
	intro_row.add_child(_chk_new_campaign_intro)

	var footer: HBoxContainer = HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 16)
	vb.add_child(footer)

	var btn_back: Button = UITheme.make_button("返回", Vector2(140.0, 44.0), 15)
	btn_back.pressed.connect(func() -> void:
		_new_campaign_card.visible = false
		_menu_card.visible = true
		_sync_modal_dim()
	)
	footer.add_child(btn_back)

	var btn_launch: Button = UITheme.make_button("扬旗启程 · 进入六国沙盘！", Vector2(290.0, 46.0), 16)
	btn_launch.add_theme_color_override("font_color", UITheme.GOLD)
	UITheme.apply_button_plaque(btn_launch, Color(1.22, 1.02, 0.74, 1.0), UITheme.GOLD, 14.0, 6.0)
	btn_launch.pressed.connect(_on_launch_new_campaign)
	footer.add_child(btn_launch)

	_lbl_new_campaign_feedback = UITheme.make_label("", 12, Color(0.98, 0.56, 0.42))
	_lbl_new_campaign_feedback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_lbl_new_campaign_feedback)

	_select_faction("aurelia")
	_select_color(_selected_color_hex, false)


func _build_overwrite_confirm_card(parent: Control) -> void:
	_overwrite_confirm_card = PanelContainer.new()
	_overwrite_confirm_card.custom_minimum_size = Vector2(540.0, 240.0)
	_overwrite_confirm_card.visible = false
	_overwrite_confirm_card.add_theme_stylebox_override("panel", UITheme.make_panel_style(Color(0.105, 0.088, 0.072, 0.96), UITheme.GOLD, 3, 4, 26.0, 22.0))
	parent.add_child(_overwrite_confirm_card)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 14)
	_overwrite_confirm_card.add_child(vb)

	var title: Label = UITheme.make_label("覆盖自动 / 快速存档？", 22, UITheme.GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)

	vb.add_child(UITheme.make_divider(420.0, 12.0))

	var desc: Label = UITheme.make_label(
		"检测到「自动 / 快速存档 (F5)」中已有战役进度。\n开启新战役将覆盖该自动存档槽（上一版会留存为 .bak 备份），手动存档槽 1~5 不会受影响。\n确定要开启新战役吗？",
		13, UITheme.TEXT_MAIN
	)
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(desc)

	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	vb.add_child(row)

	var btn_cancel: Button = UITheme.make_button("取消", Vector2(140.0, 42.0), 15)
	btn_cancel.pressed.connect(func() -> void:
		_overwrite_confirm_card.visible = false
		_new_campaign_card.visible = true
		_sync_modal_dim()
	)
	row.add_child(btn_cancel)

	var btn_confirm: Button = UITheme.make_button("确认覆盖并启程", Vector2(210.0, 42.0), 15)
	btn_confirm.add_theme_color_override("font_color", UITheme.GOLD)
	UITheme.apply_button_plaque(btn_confirm, Color(1.24, 0.96, 0.70, 1.0), UITheme.GOLD, 14.0, 6.0)
	btn_confirm.pressed.connect(_on_confirm_overwrite_new_campaign)
	row.add_child(btn_confirm)


func _build_tutorial_card(parent: Control) -> void:
	_tutorial_card = PanelContainer.new()
	_tutorial_card.custom_minimum_size = Vector2(720.0, 490.0)
	_tutorial_card.visible = false
	_tutorial_card.add_theme_stylebox_override("panel", UITheme.make_panel_style(Color(0.105, 0.088, 0.072, 0.96), UITheme.GOLD, 3, 4, 26.0, 22.0))
	parent.add_child(_tutorial_card)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	_tutorial_card.add_child(vb)

	var t: Label = UITheme.make_label("新手教程 · 快速上手《空冕》", 25, UITheme.GOLD)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)

	var intro: Label = UITheme.make_label(
		"通过手把手实操指引，3 分钟轻松掌握大世界佣兵经营与全战式 3D 战场指挥！",
		14, UITheme.TEXT_MAIN
	)
	intro.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(intro)

	vb.add_child(UITheme.make_divider(620.0, 14.0))

	# Option 1: Full Campaign -> Battle Guided Tutorial
	var full_panel: PanelContainer = PanelContainer.new()
	full_panel.add_theme_stylebox_override("panel", UITheme.make_card_style(Color(0.15, 0.18, 0.13, 0.94), UITheme.GOLD, 2, 16.0, 12.0, UITheme.GOLD, 4.0))
	vb.add_child(full_panel)

	var f_vb: VBoxContainer = VBoxContainer.new()
	f_vb.add_theme_constant_override("separation", 6)
	full_panel.add_child(f_vb)

	var full_done_tag: String = "  ✓已完成" if (GameSession.tutorial.campaign_tutorial_done and GameSession.tutorial.battle_tutorial_done) else ""
	var btn_full: Button = UITheme.make_button("完整新手引导（推荐：大世界战役 → 3D 战场实战）%s" % full_done_tag, Vector2(0.0, 46.0), 16)
	btn_full.add_theme_color_override("font_color", UITheme.GOLD)
	UITheme.apply_button_plaque(btn_full, Color(1.22, 1.02, 0.74, 1.0), UITheme.GOLD, 14.0, 6.0)
	btn_full.pressed.connect(_on_launch_full_tutorial)
	f_vb.add_child(btn_full)

	var f_desc: Label = UITheme.make_label(
		"· 大世界沙盘（7步）：360°旋转与缩放、右键行军与骑砍时间流、进城买粮/招兵/接悬赏、战团进阶树、拦截新手盗匪与战前自由编组\n"
		+ "· 随后无缝衔接到 3D 战场指挥教学（7步），战后返回大地图完成战利品结算闭环（默认隔离教程槽，绝不静默覆盖正式存档；按 F5 可存入独立教程槽）",
		12, UITheme.TEXT_DIM
	)
	f_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	f_vb.add_child(f_desc)

	_btn_continue_tutorial = UITheme.make_button("继续上次教程进度（独立教程存档槽）", Vector2(0.0, 38.0), 14)
	_btn_continue_tutorial.add_theme_color_override("font_color", Color(0.76, 0.94, 0.72))
	_btn_continue_tutorial.visible = CampaignWorld.has_save_file(CampaignWorld.TUTORIAL_SAVE_PATH)
	_btn_continue_tutorial.pressed.connect(_on_continue_tutorial_campaign)
	f_vb.add_child(_btn_continue_tutorial)

	# Option 2: Direct Battle Practice Tutorial
	var bat_panel: PanelContainer = PanelContainer.new()
	bat_panel.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 1, 16.0, 12.0, UITheme.BORDER_MUTED, 4.0))
	vb.add_child(bat_panel)

	var b_vb: VBoxContainer = VBoxContainer.new()
	b_vb.add_theme_constant_override("separation", 6)
	bat_panel.add_child(b_vb)

	var bat_done_tag: String = "  ✓已完成" if GameSession.tutorial.battle_tutorial_done else ""
	var btn_bat: Button = UITheme.make_button("单独练习 3D 战场指挥（3 兵种混编演练）%s" % bat_done_tag, Vector2(0.0, 44.0), 15)
	btn_bat.pressed.connect(_on_launch_battle_tutorial)
	b_vb.add_child(btn_bat)

	var b_desc: Label = UITheme.make_label(
		"· 直接率领盾步兵 + 连射弩手 + 重装骑士进入平缓草原演练场（对手为新手级 AI）\n"
		+ "· 实操学习：镜头与 Space 战术暂停、框选与 1-9 编组、右键拖拽拉战线、F1-F4 变阵、骑兵侧袭冲锋、小地图与 G 键 AI 托管",
		12, UITheme.TEXT_DIM
	)
	b_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b_vb.add_child(b_desc)

	var foot: HBoxContainer = HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(foot)

	var btn_back_tut: Button = UITheme.make_button("返回主菜单", Vector2(160.0, 40.0), 14)
	btn_back_tut.pressed.connect(func() -> void:
		_tutorial_card.visible = false
		_menu_card.visible = true
		_sync_modal_dim()
	)
	foot.add_child(btn_back_tut)


func _open_new_campaign_panel() -> void:
	if _save_load_modal != null and _save_load_modal.visible:
		_save_load_modal.close_modal()
	if _settings_modal != null and _settings_modal.visible:
		_settings_modal.visible = false
	_menu_card.visible = false
	_tutorial_card.visible = false
	if _overwrite_confirm_card != null:
		_overwrite_confirm_card.visible = false
	if _lbl_new_campaign_feedback != null:
		_lbl_new_campaign_feedback.text = ""
	_new_campaign_card.visible = true
	_sync_modal_dim()


func _open_tutorial_panel() -> void:
	if _save_load_modal != null and _save_load_modal.visible:
		_save_load_modal.close_modal()
	if _settings_modal != null and _settings_modal.visible:
		_settings_modal.visible = false
	_menu_card.visible = false
	_new_campaign_card.visible = false
	if _overwrite_confirm_card != null:
		_overwrite_confirm_card.visible = false
	if _btn_continue_tutorial != null:
		_btn_continue_tutorial.visible = CampaignWorld.has_save_file(CampaignWorld.TUTORIAL_SAVE_PATH)
	_tutorial_card.visible = true
	_sync_modal_dim()


func _open_load_save_modal() -> void:
	if _save_load_modal == null:
		return
	if _settings_modal != null and _settings_modal.visible:
		_settings_modal.visible = false
	_menu_card.visible = false
	_new_campaign_card.visible = false
	_tutorial_card.visible = false
	if _overwrite_confirm_card != null:
		_overwrite_confirm_card.visible = false
	_sync_modal_dim()
	_save_load_modal.open_modal(CampaignSaveLoadModal.MODE_LOAD_ONLY, _registry)


func _open_settings_modal() -> void:
	if _settings_modal == null:
		return
	if _save_load_modal != null and _save_load_modal.visible:
		_save_load_modal.close_modal()
	_menu_card.visible = false
	_new_campaign_card.visible = false
	_tutorial_card.visible = false
	if _overwrite_confirm_card != null:
		_overwrite_confirm_card.visible = false
	_sync_modal_dim()
	_settings_modal.open_modal(GameSettingsModal.TAB_AUDIO)


func _on_settings_modal_closed() -> void:
	_menu_card.visible = true
	_sync_modal_dim()


func _on_save_load_modal_closed() -> void:
	_menu_card.visible = true
	_sync_modal_dim()
	_refresh_save_nav_buttons()


func _on_load_slot_from_menu(slot_id: String) -> void:
	if _launching:
		return
	var slot_path: String = CampaignSaveStore.get_slot_path(slot_id)
	if slot_path.is_empty():
		return
	if _is_interactive_gui():
		_launching = true
		GameSession.tutorial.stop_tutorial(false)
		_pending_continue_path = slot_path
		_begin_transition_curtain(CAMPAIGN_SCENE_PATH, "正在载入存档……")
		return
	var cw: CampaignWorld = CampaignWorld.new()
	if cw.load_from_file(slot_path, _registry):
		_launching = true
		GameSession.tutorial.stop_tutorial(false)
		GameSession.start_campaign_mode(cw)
		get_tree().change_scene_to_file(CAMPAIGN_SCENE_PATH)
		return
	if _save_load_modal != null:
		_save_load_modal.refresh_slots("⚠ %s 读取失败或存档已损坏。" % CampaignSaveStore.get_slot_title_zh(slot_id), true)


func _on_delete_slot_from_menu(slot_id: String) -> void:
	var title_zh: String = CampaignSaveStore.get_slot_title_zh(slot_id)
	if CampaignSaveStore.delete_slot(slot_id):
		if CampaignSaveStore.find_most_recent_slot(_registry).is_empty():
			GameSession.clear_active_campaign()
		if _save_load_modal != null:
			_save_load_modal.refresh_slots("已删除 %s。" % title_zh)
	else:
		if _save_load_modal != null:
			_save_load_modal.refresh_slots("未能删除 %s（存档可能已不存在）。" % title_zh, true)
	_refresh_save_nav_buttons()


func _on_launch_full_tutorial() -> void:
	if _launching:
		return
	var cw: CampaignWorld = CampaignWorld.new()
	if not cw.start_tutorial_campaign(_registry):
		_lbl_feedback.text = "新手战役初始化失败！"
		_tutorial_card.visible = false
		_menu_card.visible = true
		_sync_modal_dim()
		return
	_launching = true
	GameSession.tutorial.start_full_tutorial()
	GameSession.start_campaign_mode(cw)
	get_tree().change_scene_to_file(CAMPAIGN_SCENE_PATH)


func _on_continue_tutorial_campaign() -> void:
	if _launching:
		return
	var cw: CampaignWorld = CampaignWorld.new()
	if cw.load_from_file(CampaignWorld.TUTORIAL_SAVE_PATH, _registry):
		_launching = true
		GameSession.tutorial.start_full_tutorial()
		GameSession.start_campaign_mode(cw)
		get_tree().change_scene_to_file(CAMPAIGN_SCENE_PATH)
		return
	_lbl_feedback.text = "未找到可用的教程存档或存档已损坏。"
	_tutorial_card.visible = false
	_menu_card.visible = true
	_sync_modal_dim()


func _on_launch_battle_tutorial() -> void:
	if _launching:
		return
	_launching = true
	GameSession.start_tutorial_skirmish_mode()
	get_tree().change_scene_to_file(BATTLE_SCENE_PATH)


func _select_faction(fid: String) -> void:
	_selected_faction = fid
	for k in _faction_buttons.keys():
		var btn: Button = _faction_buttons[k] as Button
		var fdef: Dictionary = _registry.get_faction(String(k))
		var pri: Color = Color.from_string(String(fdef.get("primary_color", "#9E2A2B")), UITheme.GOLD)
		var is_sel: bool = (String(k) == fid)
		var bg_col: Color = pri.darkened(0.38) if is_sel else UITheme.BG_ROW
		var brd_col: Color = UITheme.GOLD if is_sel else UITheme.BORDER_MUTED
		var bw: int = 2 if is_sel else 1
		var n_sb: PaintedPanelStyle = UITheme.make_card_style(bg_col, brd_col, bw, 8.0, 6.0, pri, 4.0 if is_sel else 3.0)
		var h_sb: PaintedPanelStyle = UITheme.make_card_style(bg_col.lightened(0.09), UITheme.GOLD if is_sel else UITheme.GOLD.darkened(0.20), bw, 8.0, 6.0, pri.lightened(0.10), 4.0 if is_sel else 3.5)
		var p_sb: PaintedPanelStyle = UITheme.make_card_style(bg_col.darkened(0.15), brd_col, bw, 8.0, 6.0, pri, 4.0 if is_sel else 3.0)
		p_sb.inset = true
		btn.add_theme_stylebox_override("normal", n_sb)
		btn.add_theme_stylebox_override("hover", h_sb)
		btn.add_theme_stylebox_override("pressed", p_sb)
		btn.add_theme_color_override("font_color", UITheme.GOLD if is_sel else UITheme.TEXT_MAIN)

	var sel_def: Dictionary = _registry.get_faction(fid)
	if _faction_desc_panel != null:
		var sel_pri: Color = Color.from_string(String(sel_def.get("primary_color", "#D4A338")), UITheme.GOLD)
		_faction_desc_panel.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 1, 14.0, 10.0, sel_pri, 4.5))
	_lbl_faction_desc.text = "【%s · %s】\n\n%s" % [
		String(sel_def.get("name_zh", fid)),
		String(sel_def.get("name_en", "")),
		String(sel_def.get("description_zh", "")),
	]


func _select_color(hex: String, user_initiated: bool = true) -> void:
	var norm: String = BattleSetup.normalize_color_hex(hex)
	if norm.is_empty():
		return
	_selected_color_hex = norm
	if user_initiated:
		_user_picked_color = true
	for k in _color_buttons.keys():
		var k_str: String = String(k)
		var btn: Button = _color_buttons[k] as Button
		UITheme.style_color_swatch(btn, k_str, k_str == _selected_color_hex)
	if _lbl_color_name != null:
		_lbl_color_name.text = BattleSetup.get_heraldry_color_name_zh(_selected_color_hex)
		var c: Color = Color.from_string(_selected_color_hex, UITheme.GOLD)
		_lbl_color_name.add_theme_color_override("font_color", c.lightened(0.35))


func _on_launch_new_campaign() -> void:
	if _launching:
		return
	if CampaignWorld.has_save_file(CampaignWorld.DEFAULT_SAVE_PATH):
		_new_campaign_card.visible = false
		_overwrite_confirm_card.visible = true
		_sync_modal_dim()
		return
	if _is_interactive_gui():
		_launch_new_campaign_async(CampaignWorld.DEFAULT_SAVE_PATH)
	else:
		_commit_launch_new_campaign()


func _on_confirm_overwrite_new_campaign() -> void:
	if _overwrite_confirm_card != null:
		_overwrite_confirm_card.visible = false
	if _is_interactive_gui():
		_launch_new_campaign_async(CampaignWorld.DEFAULT_SAVE_PATH)
	else:
		_commit_launch_new_campaign()


func _launch_new_campaign_async(save_path: String = CampaignWorld.DEFAULT_SAVE_PATH) -> void:
	if _launching:
		return
	_launching = true
	var cname: String = _input_company_name.text.strip_edges()
	if cname.is_empty():
		cname = "穹下自由佣兵团"
	var seed_val: int = int(Time.get_unix_time_from_system()) % 899999 + 100000
	var fac_id: String = _selected_faction
	var col_hex: String = _selected_color_hex
	var play_intro: bool = _chk_new_campaign_intro == null or _chk_new_campaign_intro.button_pressed
	var target_scene: String = INTRO_SCENE_PATH if play_intro else CAMPAIGN_SCENE_PATH
	var cw: CampaignWorld = CampaignWorld.new()
	_pending_new_campaign_cw = cw
	_pending_new_campaign_ok = false
	_pending_new_campaign_save_path = save_path
	_pending_new_campaign_play_intro = play_intro
	_begin_transition_curtain(target_scene, "序章启幕 · 《空冕》" if play_intro else "正在展开六国沙盘……")
	var worker: Thread = Thread.new()
	var err: Error = worker.start(func() -> void:
		_pending_new_campaign_ok = cw.start_new_campaign(fac_id, cname, seed_val, _registry, col_hex)
	)
	if err == OK:
		_campaign_build_thread = worker
	else:
		_pending_new_campaign_ok = cw.start_new_campaign(fac_id, cname, seed_val, _registry, col_hex)


func _commit_launch_new_campaign(save_path: String = CampaignWorld.DEFAULT_SAVE_PATH) -> bool:
	if _launching:
		return false
	var cw: CampaignWorld = CampaignWorld.new()
	var cname: String = _input_company_name.text.strip_edges()
	if cname.is_empty():
		cname = "穹下自由佣兵团"
	var seed_val: int = int(Time.get_unix_time_from_system()) % 899999 + 100000
	if not cw.start_new_campaign(_selected_faction, cname, seed_val, _registry, _selected_color_hex):
		_show_new_campaign_error("战役初始化失败！")
		return false
	if not cw.save_to_file(save_path):
		var detail: String = ("（%s）" % cw.last_save_error) if not cw.last_save_error.is_empty() else ""
		_show_new_campaign_error("⚠ 初始存档写入失败%s，请检查磁盘空间或权限。" % detail)
		return false
	_launching = true
	if _chk_new_campaign_tutorial != null and _chk_new_campaign_tutorial.button_pressed:
		GameSession.tutorial.start_full_tutorial()
	else:
		GameSession.tutorial.stop_tutorial(false)
	GameSession.start_campaign_mode(cw)
	var play_intro: bool = _chk_new_campaign_intro == null or _chk_new_campaign_intro.button_pressed
	GameSession.intro_replay = false
	get_tree().change_scene_to_file(INTRO_SCENE_PATH if play_intro else CAMPAIGN_SCENE_PATH)
	return true


func _show_new_campaign_error(msg: String) -> void:
	if _lbl_new_campaign_feedback != null:
		_lbl_new_campaign_feedback.text = msg
	if _lbl_feedback != null:
		_lbl_feedback.text = msg
	if _new_campaign_card != null:
		_new_campaign_card.visible = true
	_sync_modal_dim()


func _on_watch_intro() -> void:
	if _launching:
		return
	_launching = true
	GameSession.intro_replay = true
	if _is_interactive_gui():
		_begin_transition_curtain(INTRO_SCENE_PATH, "序章启幕 · 《空冕》")
	else:
		get_tree().change_scene_to_file(INTRO_SCENE_PATH)


func _on_continue_campaign() -> void:
	if _launching:
		return
	GameSession.tutorial.stop_tutorial(false)
	var latest: Dictionary = CampaignSaveStore.find_most_recent_slot(_registry)
	var has_disk_save: bool = not latest.is_empty() or CampaignSaveStore.has_any_formal_save()
	if not latest.is_empty():
		var latest_path: String = String(latest.get("path", CampaignWorld.DEFAULT_SAVE_PATH))
		if _is_interactive_gui():
			_launching = true
			_pending_continue_path = latest_path
			_begin_transition_curtain(CAMPAIGN_SCENE_PATH, "正在重返六国沙盘……")
			return
		var cw: CampaignWorld = CampaignWorld.new()
		if cw.load_from_file(latest_path, _registry):
			_launching = true
			GameSession.start_campaign_mode(cw)
			get_tree().change_scene_to_file(CAMPAIGN_SCENE_PATH)
			return
	if CampaignWorld.has_save_file(CampaignWorld.DEFAULT_SAVE_PATH):
		if _is_interactive_gui():
			_launching = true
			_pending_continue_path = CampaignWorld.DEFAULT_SAVE_PATH
			_begin_transition_curtain(CAMPAIGN_SCENE_PATH, "正在重返六国沙盘……")
			return
		var cw_def: CampaignWorld = CampaignWorld.new()
		if cw_def.load_from_file(CampaignWorld.DEFAULT_SAVE_PATH, _registry):
			_launching = true
			GameSession.start_campaign_mode(cw_def)
			get_tree().change_scene_to_file(CAMPAIGN_SCENE_PATH)
			return
	if not has_disk_save and GameSession.active_campaign is CampaignWorld and not (GameSession.active_campaign as CampaignWorld).is_tutorial_campaign:
		var mem_cw: CampaignWorld = GameSession.active_campaign as CampaignWorld
		# Sanitize any interrupted battle context left behind by an abrupt exit to Main Menu
		mem_cw.active_battle_context.clear()
		mem_cw.pending_encounter_bandit_id = ""
		mem_cw.pending_join_battle_id = ""
		mem_cw.retreat_failed_bandit_id = ""
		mem_cw.stop_player()
		_launching = true
		GameSession.start_campaign_mode(mem_cw)
		if _is_interactive_gui():
			_begin_transition_curtain(CAMPAIGN_SCENE_PATH, "正在重返六国沙盘……")
		else:
			get_tree().change_scene_to_file(CAMPAIGN_SCENE_PATH)
		return
	if has_disk_save:
		GameSession.clear_active_campaign()
		_refresh_save_nav_buttons()
	_lbl_feedback.text = "正式战役存档及备份均已损坏，无法读取。" if has_disk_save else "未找到可用战役存档。"


func _on_custom_skirmish() -> void:
	if _launching:
		return
	_launching = true
	GameSession.tutorial.stop_tutorial(false)
	GameSession.start_skirmish_mode()
	if _is_interactive_gui():
		_begin_transition_curtain(BATTLE_SCENE_PATH, "正在整备会战沙盘……")
	else:
		get_tree().change_scene_to_file(BATTLE_SCENE_PATH)
