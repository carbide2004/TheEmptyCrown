class_name CampaignPauseMenuModal
extends Control
## Gritty hand-painted medieval Overworld Pause / System Menu (Esc).
## Consolidates Continue, Quick Save, Save/Load Manager, Audio Settings, Video Settings,
## and Return to Main Menu into one cohesive modal without cluttering the overworld HUD.

signal closed()
signal quick_save_requested()
signal save_load_requested()
signal main_menu_requested()
signal force_main_menu_requested()
signal battle_size_changed(limit: int)
signal hints_prefs_changed()
signal npc_ai_difficulty_changed(tier: int)

const VIEW_MAIN: String = "main"
const VIEW_AUDIO: String = "audio"
const VIEW_VIDEO: String = "video"
const VIEW_DIFFICULTY: String = "difficulty"
const VIEW_GAMEPLAY: String = "gameplay"

var _campaign: CampaignWorld = null
var _current_view: String = VIEW_MAIN
var _main_menu_armed: bool = false
var _main_menu_force_armed: bool = false
var _hints_reset_armed: bool = false
var _syncing_controls: bool = false

var _panel: PanelContainer
var _lbl_title: Label
var _lbl_subtitle: Label
var _lbl_status: Label

var _main_box: VBoxContainer
var _audio_box: VBoxContainer
var _video_box: VBoxContainer
var _difficulty_box: VBoxContainer
var _gameplay_box: VBoxContainer

var _btn_main_menu: Button

# Audio controls
var _sl_master: HSlider
var _lbl_master_val: Label
var _sl_bgm: HSlider
var _lbl_bgm_val: Label
var _chk_bgm_mute: CheckBox
var _sl_sfx: HSlider
var _lbl_sfx_val: Label
var _chk_sfx_mute: CheckBox

# Video controls
var _opt_window_mode: OptionButton
var _opt_resolution: OptionButton
var _chk_vsync: CheckBox
var _opt_fps: OptionButton
var _opt_battle_size: OptionButton

# Difficulty controls
var _opt_npc_ai_difficulty: OptionButton
var _lbl_ai_diff_desc: Label

# Gameplay / Hints controls
var _chk_hints_enabled: CheckBox
var _btn_hints_reset: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_ui()


func open_modal(campaign: CampaignWorld) -> void:
	_campaign = campaign
	_main_menu_armed = false
	_main_menu_force_armed = false
	GameSettings.ensure_loaded(get_tree())
	GameSettings.battle_size_limit = GameSession.get_battle_size_limit()
	GameSettings.npc_ai_difficulty = GameSession.get_npc_ai_difficulty()
	if _campaign != null:
		_campaign.set_battle_size_limit(GameSettings.battle_size_limit)
	_refresh_header()
	_set_status("")
	_switch_view(VIEW_MAIN)
	visible = true


func close_modal() -> void:
	_main_menu_armed = false
	_main_menu_force_armed = false
	_hints_reset_armed = false
	_update_main_menu_button_label()
	_update_hints_reset_button_label()
	visible = false
	closed.emit()


func handle_escape() -> void:
	if not visible:
		return
	if _current_view != VIEW_MAIN:
		_switch_view(VIEW_MAIN)
	else:
		close_modal()


func get_current_view() -> String:
	return _current_view


func set_status_message(text: String, is_error: bool = false) -> void:
	_set_status(text, is_error)


func arm_force_main_menu(error_detail: String = "") -> void:
	if _current_view != VIEW_MAIN:
		_switch_view(VIEW_MAIN)
	_main_menu_armed = false
	_main_menu_force_armed = true
	_update_main_menu_button_label()
	var suffix: String = ("（%s）" % error_detail) if not error_detail.is_empty() else ""
	_set_status("⚠ 自动存档失败%s！为防进度丢失已中止退出；可先尝试手动存档，或再次点击下方按钮强行退出。" % suffix, true)
	visible = true


func is_force_main_menu_armed() -> bool:
	return _main_menu_force_armed


func _set_status(text: String, is_error: bool = false) -> void:
	if _lbl_status == null:
		return
	_lbl_status.text = text
	_lbl_status.visible = not text.is_empty()
	_lbl_status.add_theme_color_override("font_color", Color(0.96, 0.50, 0.42) if is_error else Color(0.76, 0.94, 0.72))


func _refresh_header() -> void:
	if _lbl_subtitle == null:
		return
	if _campaign == null or _campaign.player == null:
		_lbl_subtitle.text = "战役暂停"
		return
	var p: CampaignParty = _campaign.player
	var day_n: int = _campaign.get_current_day()
	_lbl_subtitle.text = "%s · 第 %d 天 · %d 人 · %d 第纳尔" % [
		p.name_zh, day_n, p.get_total_troops(), p.gold
	]


func _switch_view(view_id: String) -> void:
	_current_view = view_id
	_main_menu_armed = false
	_main_menu_force_armed = false
	_hints_reset_armed = false
	_update_main_menu_button_label()
	_update_hints_reset_button_label()
	if _main_box != null:
		_main_box.visible = (view_id == VIEW_MAIN)
	if _audio_box != null:
		_audio_box.visible = (view_id == VIEW_AUDIO)
	if _video_box != null:
		_video_box.visible = (view_id == VIEW_VIDEO)
	if _difficulty_box != null:
		_difficulty_box.visible = (view_id == VIEW_DIFFICULTY)
	if _gameplay_box != null:
		_gameplay_box.visible = (view_id == VIEW_GAMEPLAY)
	match view_id:
		VIEW_MAIN:
			_lbl_title.text = "战役菜单"
			_panel.custom_minimum_size = Vector2(430.0, 0.0)
		VIEW_AUDIO:
			_lbl_title.text = "音量设置"
			_panel.custom_minimum_size = Vector2(520.0, 0.0)
			_sync_audio_controls()
		VIEW_VIDEO:
			_lbl_title.text = "视频与画质设置"
			_panel.custom_minimum_size = Vector2(540.0, 0.0)
			_sync_video_controls()
		VIEW_DIFFICULTY:
			_lbl_title.text = "游戏难度设置"
			_panel.custom_minimum_size = Vector2(540.0, 0.0)
			_sync_difficulty_controls()
		VIEW_GAMEPLAY:
			_lbl_title.text = "游戏与提示设置"
			_panel.custom_minimum_size = Vector2(500.0, 0.0)
			_sync_gameplay_controls()


func _build_ui() -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.03, 0.024, 0.018, 0.76)
	add_child(backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(430.0, 0.0)
	var sb: PaintedPanelStyle = UITheme.make_panel_style(UITheme.BG_DARK, UITheme.GOLD, 3, 4, 24.0, 20.0) as PaintedPanelStyle
	sb.top_trim_color = UITheme.GOLD
	_panel.add_theme_stylebox_override("panel", sb)
	center.add_child(_panel)

	var root_vb: VBoxContainer = VBoxContainer.new()
	root_vb.add_theme_constant_override("separation", 10)
	_panel.add_child(root_vb)

	# Ceremonial Header
	var hdr_hb: HBoxContainer = HBoxContainer.new()
	hdr_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hdr_hb.add_theme_constant_override("separation", 10)
	root_vb.add_child(hdr_hb)

	var emblem: TextureRect = UITheme.make_crown_emblem(Vector2(38.0, 34.0))
	hdr_hb.add_child(emblem)

	var title_vb: VBoxContainer = VBoxContainer.new()
	title_vb.add_theme_constant_override("separation", 2)
	hdr_hb.add_child(title_vb)

	_lbl_title = UITheme.make_label("战役菜单", 22, UITheme.GOLD)
	title_vb.add_child(_lbl_title)
	_lbl_subtitle = UITheme.make_label("", 12, UITheme.TEXT_DIM)
	title_vb.add_child(_lbl_subtitle)

	root_vb.add_child(UITheme.make_divider(380.0, 14.0))

	_lbl_status = UITheme.make_label("", 12, Color(0.76, 0.94, 0.72))
	_lbl_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lbl_status.visible = false
	root_vb.add_child(_lbl_status)

	_build_main_view(root_vb)
	_build_audio_view(root_vb)
	_build_video_view(root_vb)
	_build_difficulty_view(root_vb)
	_build_gameplay_view(root_vb)


func _build_main_view(parent: VBoxContainer) -> void:
	_main_box = VBoxContainer.new()
	_main_box.add_theme_constant_override("separation", 8)
	parent.add_child(_main_box)

	var btn_resume: Button = UITheme.make_menu_nav_button("继续战役", "返回大地图并恢复当前沙盘 (Esc)", Vector2(376.0, 50.0))
	var res_title: Label = btn_resume.get_meta("nav_title", null) as Label
	if res_title != null:
		res_title.add_theme_color_override("font_color", UITheme.GOLD.lightened(0.12))
	btn_resume.pressed.connect(close_modal)
	_main_box.add_child(btn_resume)

	var btn_qsave: Button = UITheme.make_menu_nav_button("快速存档", "立即写入自动存档槽 (快捷键 F5)", Vector2(376.0, 50.0))
	btn_qsave.pressed.connect(func() -> void:
		_main_menu_armed = false
		_main_menu_force_armed = false
		_update_main_menu_button_label()
		quick_save_requested.emit()
	)
	_main_box.add_child(btn_qsave)

	var btn_saveload: Button = UITheme.make_menu_nav_button("存档 / 读档", "管理 6 个战役存档槽、备注与读档", Vector2(376.0, 50.0))
	btn_saveload.pressed.connect(func() -> void:
		_main_menu_armed = false
		_main_menu_force_armed = false
		_update_main_menu_button_label()
		save_load_requested.emit()
	)
	_main_box.add_child(btn_saveload)

	var btn_audio: Button = UITheme.make_menu_nav_button("音量设置", "主音量、背景音乐与战场/界面音效", Vector2(376.0, 50.0))
	btn_audio.pressed.connect(func() -> void: _switch_view(VIEW_AUDIO))
	_main_box.add_child(btn_audio)

	var btn_video: Button = UITheme.make_menu_nav_button("视频设置", "显示模式、分辨率、垂直同步、帧率与同屏规模", Vector2(376.0, 50.0))
	btn_video.pressed.connect(func() -> void: _switch_view(VIEW_VIDEO))
	_main_box.add_child(btn_video)

	var btn_difficulty: Button = UITheme.make_menu_nav_button("游戏难度设置", "调整 NPC 战场战术 AI 难度（动态匹配或锁定 1–5 档）", Vector2(376.0, 50.0))
	btn_difficulty.pressed.connect(func() -> void: _switch_view(VIEW_DIFFICULTY))
	_main_box.add_child(btn_difficulty)

	var btn_gameplay: Button = UITheme.make_menu_nav_button("游戏设置", "新手情境提示开关与已读提示记录管理", Vector2(376.0, 50.0))
	btn_gameplay.pressed.connect(func() -> void: _switch_view(VIEW_GAMEPLAY))
	_main_box.add_child(btn_gameplay)

	_main_box.add_child(UITheme.make_divider(340.0, 12.0))

	_btn_main_menu = UITheme.make_menu_nav_button("返回主菜单", "自动保存正式战役进度并回到标题界面", Vector2(376.0, 50.0))
	_btn_main_menu.pressed.connect(_on_main_menu_pressed)
	_main_box.add_child(_btn_main_menu)


func _on_main_menu_pressed() -> void:
	if _main_menu_force_armed:
		_main_menu_force_armed = false
		_main_menu_armed = false
		close_modal()
		force_main_menu_requested.emit()
		return
	if not _main_menu_armed:
		_main_menu_armed = true
		_update_main_menu_button_label()
		_set_status("再次点击「确认返回主菜单」即可退出当前战役。")
		return
	_main_menu_armed = false
	_update_main_menu_button_label()
	main_menu_requested.emit()


func _update_main_menu_button_label() -> void:
	if _btn_main_menu == null:
		return
	var title_lbl: Label = _btn_main_menu.get_meta("nav_title", null) as Label
	var sub_lbl: Label = _btn_main_menu.get_meta("nav_subtitle", null) as Label
	if _main_menu_force_armed:
		if title_lbl != null:
			title_lbl.text = "自动存档失败，仍然退出至主菜单"
			title_lbl.add_theme_color_override("font_color", Color(1.0, 0.44, 0.36))
		if sub_lbl != null:
			sub_lbl.text = "警告：未保存的战役进度将会丢失！点击确认强制退出"
	elif _main_menu_armed:
		if title_lbl != null:
			title_lbl.text = "确认返回主菜单？"
			title_lbl.add_theme_color_override("font_color", Color(1.0, 0.66, 0.50))
		if sub_lbl != null:
			sub_lbl.text = "点击确认：正式战役会自动存档后回到主菜单"
	else:
		if title_lbl != null:
			title_lbl.text = "返回主菜单"
			title_lbl.add_theme_color_override("font_color", UITheme.TEXT_MAIN)
		if sub_lbl != null:
			sub_lbl.text = "自动保存正式战役进度并回到标题界面"


func _build_audio_view(parent: VBoxContainer) -> void:
	_audio_box = VBoxContainer.new()
	_audio_box.add_theme_constant_override("separation", 12)
	_audio_box.visible = false
	parent.add_child(_audio_box)

	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 2, 16.0, 14.0))
	_audio_box.add_child(card)

	var cvb: VBoxContainer = VBoxContainer.new()
	cvb.add_theme_constant_override("separation", 12)
	card.add_child(cvb)

	var master_row: Dictionary = _add_slider_row(cvb, "主音量", "控制游戏全部声音输出总音量")
	_sl_master = master_row["slider"] as HSlider
	_lbl_master_val = master_row["val"] as Label
	_sl_master.value_changed.connect(func(v: float) -> void:
		_lbl_master_val.text = "%d%%" % int(round(v))
		if not _syncing_controls:
			GameSettings.set_master_volume(v / 100.0, get_tree())
	)

	var bgm_row: Dictionary = _add_slider_row(cvb, "背景音乐", "大地图、酒馆与战场的管弦背景配乐音量")
	_sl_bgm = bgm_row["slider"] as HSlider
	_lbl_bgm_val = bgm_row["val"] as Label
	_sl_bgm.value_changed.connect(func(v: float) -> void:
		_lbl_bgm_val.text = "%d%%" % int(round(v))
		if not _syncing_controls:
			GameSettings.set_bgm_volume(v / 100.0, get_tree())
	)

	_chk_bgm_mute = CheckBox.new()
	_chk_bgm_mute.text = "静音背景音乐（保留音效）"
	_chk_bgm_mute.focus_mode = Control.FOCUS_NONE
	_chk_bgm_mute.toggled.connect(func(on: bool) -> void:
		if not _syncing_controls:
			GameSettings.set_bgm_muted(on, get_tree())
	)
	cvb.add_child(_chk_bgm_mute)

	var sfx_row: Dictionary = _add_slider_row(cvb, "战场与界面音效", "兵刃碰撞、弓弩号角与按钮点击音效音量")
	_sl_sfx = sfx_row["slider"] as HSlider
	_lbl_sfx_val = sfx_row["val"] as Label
	_sl_sfx.value_changed.connect(func(v: float) -> void:
		_lbl_sfx_val.text = "%d%%" % int(round(v))
		if not _syncing_controls:
			GameSettings.set_sfx_volume(v / 100.0, get_tree())
	)

	_chk_sfx_mute = CheckBox.new()
	_chk_sfx_mute.text = "静音战场与界面音效（保留背景音乐）"
	_chk_sfx_mute.focus_mode = Control.FOCUS_NONE
	_chk_sfx_mute.toggled.connect(func(on: bool) -> void:
		if not _syncing_controls:
			GameSettings.set_sfx_muted(on, get_tree())
	)
	cvb.add_child(_chk_sfx_mute)

	var test_hb: HBoxContainer = HBoxContainer.new()
	test_hb.alignment = BoxContainer.ALIGNMENT_END
	cvb.add_child(test_hb)
	var btn_test_sfx: Button = UITheme.make_button("试听点击音效", Vector2(124.0, 28.0), 12)
	btn_test_sfx.pressed.connect(func() -> void:
		var ua: Node = get_tree().root.get_node_or_null("UIAudio") if get_tree() != null else null
		if ua != null and ua.has_method("play_click"):
			ua.call("play_click")
	)
	test_hb.add_child(btn_test_sfx)

	var foot: HBoxContainer = HBoxContainer.new()
	foot.add_theme_constant_override("separation", 10)
	_audio_box.add_child(foot)

	var btn_reset: Button = UITheme.make_button("恢复默认音量", Vector2(130.0, 34.0), 13)
	btn_reset.pressed.connect(func() -> void:
		GameSettings.reset_audio_defaults(get_tree())
		_sync_audio_controls()
		_set_status("已恢复默认音量设置。")
	)
	foot.add_child(btn_reset)

	var sp: Control = Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp)

	var btn_back: Button = UITheme.make_button("返回菜单 (Esc)", Vector2(138.0, 34.0), 13)
	UITheme.apply_button_plaque(btn_back, Color(1.06, 0.94, 0.72, 0.98), UITheme.GOLD, 12.0, 4.0)
	btn_back.add_theme_color_override("font_color", Color(1.0, 0.94, 0.78))
	btn_back.pressed.connect(func() -> void: _switch_view(VIEW_MAIN))
	foot.add_child(btn_back)


func _build_video_view(parent: VBoxContainer) -> void:
	_video_box = VBoxContainer.new()
	_video_box.add_theme_constant_override("separation", 12)
	_video_box.visible = false
	parent.add_child(_video_box)

	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 2, 16.0, 14.0))
	_video_box.add_child(card)

	var cvb: VBoxContainer = VBoxContainer.new()
	cvb.add_theme_constant_override("separation", 10)
	card.add_child(cvb)

	_opt_window_mode = _add_option_row(cvb, "显示模式", "切换窗口化、无边框全屏或独占全屏")
	_opt_window_mode.add_item("窗口化")
	_opt_window_mode.add_item("无边框全屏")
	_opt_window_mode.add_item("独占全屏")
	_opt_window_mode.item_selected.connect(func(idx: int) -> void:
		if not _syncing_controls and idx >= 0 and idx < GameSettings.WINDOW_MODES.size():
			GameSettings.set_window_mode(GameSettings.WINDOW_MODES[idx], get_tree())
			_opt_resolution.disabled = (GameSettings.window_mode != "windowed")
			_set_status("显示模式已更新。")
	)

	_opt_resolution = _add_option_row(cvb, "窗口分辨率", "仅窗口化模式下生效，自动适配当前显示器")
	for res_s: String in GameSettings.RESOLUTIONS:
		_opt_resolution.add_item(res_s.replace("x", " × "))
	_opt_resolution.item_selected.connect(func(idx: int) -> void:
		if not _syncing_controls and idx >= 0 and idx < GameSettings.RESOLUTIONS.size():
			GameSettings.set_resolution(GameSettings.RESOLUTIONS[idx], get_tree())
			_set_status("窗口分辨率已调整为 %s。" % GameSettings.RESOLUTIONS[idx])
	)

	_chk_vsync = CheckBox.new()
	_chk_vsync.text = "开启垂直同步 (V-Sync · 防止画面撕裂)"
	_chk_vsync.focus_mode = Control.FOCUS_NONE
	_chk_vsync.toggled.connect(func(on: bool) -> void:
		if not _syncing_controls:
			GameSettings.set_vsync(on, get_tree())
			_set_status("垂直同步已%s。" % ("开启" if on else "关闭"))
	)
	cvb.add_child(_chk_vsync)

	_opt_fps = _add_option_row(cvb, "帧率上限", "限制最高渲染帧率以降低显卡负载与发热")
	_opt_fps.add_item("无限制")
	_opt_fps.add_item("60 FPS")
	_opt_fps.add_item("120 FPS")
	_opt_fps.add_item("144 FPS")
	_opt_fps.item_selected.connect(func(idx: int) -> void:
		if not _syncing_controls and idx >= 0 and idx < GameSettings.FPS_LIMITS.size():
			GameSettings.set_max_fps(GameSettings.FPS_LIMITS[idx], get_tree())
			_set_status("帧率上限已更新。")
	)

	_opt_battle_size = _add_option_row(cvb, "战场同屏规模", "3D 战场最大同屏士兵数，超额兵力分批增援")
	for preset: int in GameSession.BATTLE_SIZE_PRESETS:
		_opt_battle_size.add_item("%d 人" % preset)
	_opt_battle_size.item_selected.connect(func(idx: int) -> void:
		if not _syncing_controls and idx >= 0 and idx < GameSession.BATTLE_SIZE_PRESETS.size():
			var lim: int = GameSession.BATTLE_SIZE_PRESETS[idx]
			GameSettings.set_battle_size_limit(lim, get_tree())
			battle_size_changed.emit(lim)
			_set_status("战场同屏人数上限已设为 %d 人（下场战斗生效）。" % lim)
	)

	var foot: HBoxContainer = HBoxContainer.new()
	foot.add_theme_constant_override("separation", 10)
	_video_box.add_child(foot)

	var btn_reset: Button = UITheme.make_button("恢复默认视频", Vector2(130.0, 34.0), 13)
	btn_reset.pressed.connect(func() -> void:
		GameSettings.reset_video_defaults(get_tree())
		battle_size_changed.emit(GameSettings.battle_size_limit)
		_sync_video_controls()
		_set_status("已恢复默认视频设置。")
	)
	foot.add_child(btn_reset)

	var sp: Control = Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp)

	var btn_back: Button = UITheme.make_button("返回菜单 (Esc)", Vector2(138.0, 34.0), 13)
	UITheme.apply_button_plaque(btn_back, Color(1.06, 0.94, 0.72, 0.98), UITheme.GOLD, 12.0, 4.0)
	btn_back.add_theme_color_override("font_color", Color(1.0, 0.94, 0.78))
	btn_back.pressed.connect(func() -> void: _switch_view(VIEW_MAIN))
	foot.add_child(btn_back)


func _add_slider_row(parent: VBoxContainer, title: String, hint: String) -> Dictionary:
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	parent.add_child(vb)

	var top: HBoxContainer = HBoxContainer.new()
	vb.add_child(top)
	var lbl: Label = UITheme.make_label(title, 14, UITheme.GOLD)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.tooltip_text = hint
	top.add_child(lbl)

	var val_lbl: Label = UITheme.make_label("100%", 13, UITheme.TEXT_MAIN)
	val_lbl.custom_minimum_size = Vector2(52.0, 0.0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	top.add_child(val_lbl)

	var sl: HSlider = HSlider.new()
	sl.min_value = 0.0
	sl.max_value = 100.0
	sl.step = 1.0
	sl.custom_minimum_size = Vector2(0.0, 24.0)
	sl.tooltip_text = hint
	vb.add_child(sl)

	return {"slider": sl, "val": val_lbl}


func _add_option_row(parent: VBoxContainer, title: String, hint: String) -> OptionButton:
	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	parent.add_child(hb)

	var lbl: Label = UITheme.make_label(title, 14, UITheme.GOLD)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.tooltip_text = hint
	hb.add_child(lbl)

	var opt: OptionButton = OptionButton.new()
	opt.custom_minimum_size = Vector2(180.0, 30.0)
	opt.focus_mode = Control.FOCUS_NONE
	opt.tooltip_text = hint
	hb.add_child(opt)
	return opt


func _sync_audio_controls() -> void:
	_syncing_controls = true
	_sl_master.value = round(GameSettings.master_volume * 100.0)
	_lbl_master_val.text = "%d%%" % int(round(_sl_master.value))
	_sl_bgm.value = round(GameSettings.bgm_volume * 100.0)
	_lbl_bgm_val.text = "%d%%" % int(round(_sl_bgm.value))
	_chk_bgm_mute.button_pressed = GameSettings.bgm_muted
	_sl_sfx.value = round(GameSettings.sfx_volume * 100.0)
	_lbl_sfx_val.text = "%d%%" % int(round(_sl_sfx.value))
	if _chk_sfx_mute != null:
		_chk_sfx_mute.button_pressed = GameSettings.sfx_muted
	_syncing_controls = false


func _sync_video_controls() -> void:
	_syncing_controls = true
	var wm_idx: int = GameSettings.WINDOW_MODES.find(GameSettings.window_mode)
	_opt_window_mode.selected = maxi(0, wm_idx)
	var res_idx: int = GameSettings.RESOLUTIONS.find(GameSettings.resolution)
	_opt_resolution.selected = maxi(0, res_idx)
	_opt_resolution.disabled = (GameSettings.window_mode != "windowed")
	_chk_vsync.button_pressed = GameSettings.vsync_enabled
	var fps_idx: int = GameSettings.FPS_LIMITS.find(GameSettings.max_fps)
	_opt_fps.selected = maxi(0, fps_idx)
	var bsz_idx: int = GameSession.BATTLE_SIZE_PRESETS.find(GameSettings.battle_size_limit)
	_opt_battle_size.selected = maxi(0, bsz_idx)
	_syncing_controls = false


func _build_difficulty_view(parent: VBoxContainer) -> void:
	_difficulty_box = VBoxContainer.new()
	_difficulty_box.add_theme_constant_override("separation", 12)
	_difficulty_box.visible = false
	parent.add_child(_difficulty_box)

	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 2, 16.0, 14.0))
	_difficulty_box.add_child(card)

	var cvb: VBoxContainer = VBoxContainer.new()
	cvb.add_theme_constant_override("separation", 10)
	card.add_child(cvb)

	_opt_npc_ai_difficulty = _add_option_row(cvb, "NPC 战术 AI 难度", "调整敌方战场指挥官的战术智能档位（纯战术决策，无属性作弊）")
	for opt_val: int in GameSession.NPC_AI_DIFFICULTY_OPTIONS:
		_opt_npc_ai_difficulty.add_item(GameSettings.get_npc_ai_difficulty_label(opt_val), opt_val)
	_opt_npc_ai_difficulty.item_selected.connect(func(idx: int) -> void:
		if not _syncing_controls and idx >= 0 and idx < GameSession.NPC_AI_DIFFICULTY_OPTIONS.size():
			var tier_val: int = GameSession.NPC_AI_DIFFICULTY_OPTIONS[idx]
			GameSettings.set_npc_ai_difficulty(tier_val, get_tree())
			npc_ai_difficulty_changed.emit(tier_val)
			_sync_difficulty_desc()
			_set_status("NPC 战术 AI 难度已设为：%s（下场战斗生效）。" % GameSettings.get_npc_ai_difficulty_label(tier_val))
	)

	var desc_card: PanelContainer = PanelContainer.new()
	desc_card.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.BG_ROW, UITheme.BORDER_MUTED, 1, 12.0, 10.0))
	cvb.add_child(desc_card)

	var desc_vb: VBoxContainer = VBoxContainer.new()
	desc_vb.add_theme_constant_override("separation", 6)
	desc_card.add_child(desc_vb)

	_lbl_ai_diff_desc = UITheme.make_label("", 12, UITheme.TEXT_MAIN)
	_lbl_ai_diff_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_vb.add_child(_lbl_ai_diff_desc)

	var note_lbl: Label = UITheme.make_label(
		"说明：仅影响敌军战场反应速度、阵型协同、绕侧包抄、骑兵拉冲与远程集火策略，绝不作弊修改士兵属性。教学战斗维持固定演练难度。",
		11, UITheme.TEXT_DIM
	)
	note_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_vb.add_child(note_lbl)

	var foot: HBoxContainer = HBoxContainer.new()
	foot.add_theme_constant_override("separation", 10)
	_difficulty_box.add_child(foot)

	var btn_reset: Button = UITheme.make_button("恢复默认难度", Vector2(130.0, 34.0), 13)
	btn_reset.pressed.connect(func() -> void:
		GameSettings.reset_difficulty_defaults(get_tree())
		npc_ai_difficulty_changed.emit(GameSettings.npc_ai_difficulty)
		_sync_difficulty_controls()
		_set_status("已恢复默认游戏难度设置。")
	)
	foot.add_child(btn_reset)

	var sp: Control = Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp)

	var btn_back: Button = UITheme.make_button("返回菜单 (Esc)", Vector2(138.0, 34.0), 13)
	UITheme.apply_button_plaque(btn_back, Color(1.06, 0.94, 0.72, 0.98), UITheme.GOLD, 12.0, 4.0)
	btn_back.add_theme_color_override("font_color", Color(1.0, 0.94, 0.78))
	btn_back.pressed.connect(func() -> void: _switch_view(VIEW_MAIN))
	foot.add_child(btn_back)


func _sync_difficulty_controls() -> void:
	_syncing_controls = true
	if _opt_npc_ai_difficulty != null:
		var ai_idx: int = GameSession.NPC_AI_DIFFICULTY_OPTIONS.find(GameSettings.npc_ai_difficulty)
		_opt_npc_ai_difficulty.selected = maxi(0, ai_idx)
	_sync_difficulty_desc()
	_syncing_controls = false


func _sync_difficulty_desc() -> void:
	if _lbl_ai_diff_desc != null:
		_lbl_ai_diff_desc.text = GameSettings.get_npc_ai_difficulty_desc(GameSettings.npc_ai_difficulty)


func _build_gameplay_view(parent: VBoxContainer) -> void:
	_gameplay_box = VBoxContainer.new()
	_gameplay_box.add_theme_constant_override("separation", 12)
	_gameplay_box.visible = false
	parent.add_child(_gameplay_box)

	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 2, 16.0, 14.0))
	_gameplay_box.add_child(card)

	var cvb: VBoxContainer = VBoxContainer.new()
	cvb.add_theme_constant_override("separation", 12)
	card.add_child(cvb)

	_chk_hints_enabled = CheckBox.new()
	_chk_hints_enabled.name = "HintsEnabledCheckBox"
	_chk_hints_enabled.text = "新手提示"
	_chk_hints_enabled.focus_mode = Control.FOCUS_NONE
	_chk_hints_enabled.tooltip_text = "在大地图与城镇中首次遇到关键机制时弹出简短情境提示"
	_chk_hints_enabled.toggled.connect(func(on: bool) -> void:
		if _syncing_controls or _campaign == null:
			return
		_campaign.hints.enabled = on
		HintPrefsStore.save_prefs(_campaign.hints.export_prefs())
		hints_prefs_changed.emit()
		_set_status("新手提示已%s。" % ("开启" if on else "关闭"))
	)
	cvb.add_child(_chk_hints_enabled)

	var desc: Label = UITheme.make_label(
		"首次遇到俘虏、超重、断粮、兵种进阶等机制时，右侧将弹出简短情境提示卡，可一键查阅对应百科或定位城镇。",
		11, UITheme.TEXT_DIM
	)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cvb.add_child(desc)

	var reset_hb: HBoxContainer = HBoxContainer.new()
	reset_hb.add_theme_constant_override("separation", 10)
	cvb.add_child(reset_hb)

	_btn_hints_reset = UITheme.make_button("重置已读提示", Vector2(180.0, 34.0), 13)
	_btn_hints_reset.name = "HintsResetButton"
	_btn_hints_reset.pressed.connect(_on_hints_reset_pressed)
	reset_hb.add_child(_btn_hints_reset)

	var foot: HBoxContainer = HBoxContainer.new()
	foot.add_theme_constant_override("separation", 10)
	_gameplay_box.add_child(foot)

	var sp: Control = Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp)

	var btn_back: Button = UITheme.make_button("返回菜单 (Esc)", Vector2(138.0, 34.0), 13)
	UITheme.apply_button_plaque(btn_back, Color(1.06, 0.94, 0.72, 0.98), UITheme.GOLD, 12.0, 4.0)
	btn_back.add_theme_color_override("font_color", Color(1.0, 0.94, 0.78))
	btn_back.pressed.connect(func() -> void: _switch_view(VIEW_MAIN))
	foot.add_child(btn_back)


func _on_hints_reset_pressed() -> void:
	if _campaign == null:
		return
	if not _hints_reset_armed:
		_hints_reset_armed = true
		_update_hints_reset_button_label()
		var conf: String = _campaign.hints.get_micro_hint("settings_hints_reset_confirm", {})
		_set_status(conf if not conf.is_empty() else "确认清空所有已读与屏蔽的提示记录？")
		return
	_hints_reset_armed = false
	_campaign.hints.reset_all()
	HintPrefsStore.save_prefs(_campaign.hints.export_prefs())
	_update_hints_reset_button_label()
	hints_prefs_changed.emit()
	_set_status("已清空所有已读与屏蔽的提示记录。")


func _update_hints_reset_button_label() -> void:
	if _btn_hints_reset == null:
		return
	var base_lbl: String = _campaign.hints.get_micro_hint("settings_hints_reset", {}) if _campaign != null else ""
	if base_lbl.is_empty():
		base_lbl = "重置已读提示"
	if _hints_reset_armed:
		_btn_hints_reset.text = "确认%s？" % base_lbl
		_btn_hints_reset.add_theme_color_override("font_color", Color(1.0, 0.66, 0.50))
	else:
		_btn_hints_reset.text = base_lbl
		_btn_hints_reset.add_theme_color_override("font_color", UITheme.TEXT_MAIN)


func _sync_gameplay_controls() -> void:
	_syncing_controls = true
	if _chk_hints_enabled != null and _campaign != null:
		var tog_lbl: String = _campaign.hints.get_micro_hint("settings_hints_toggle", {})
		_chk_hints_enabled.text = tog_lbl if not tog_lbl.is_empty() else "新手提示"
		_chk_hints_enabled.button_pressed = _campaign.hints.enabled
	_update_hints_reset_button_label()
	_syncing_controls = false
