class_name GameSettingsModal
extends Control
## Unified hand-painted medieval Audio & Video Settings modal for Main Menu (and reusable standalone).
## Persists live changes through GameSettings (user://empty_crown_settings.json).

signal closed()
signal battle_size_changed(limit: int)
signal sfx_mute_changed(muted: bool)
signal npc_ai_difficulty_changed(tier: int)

const TAB_AUDIO: String = "audio"
const TAB_VIDEO: String = "video"
const TAB_DIFFICULTY: String = "difficulty"

var _active_tab: String = TAB_AUDIO
var _syncing: bool = false

var _btn_tab_audio: Button
var _btn_tab_video: Button
var _btn_tab_difficulty: Button
var _btn_close: Button
var _audio_box: VBoxContainer
var _video_box: VBoxContainer
var _difficulty_box: VBoxContainer
var _lbl_status: Label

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


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_ui()


func open_modal(initial_tab: String = TAB_AUDIO, close_label: String = "返回主菜单 (Esc)") -> void:
	GameSettings.ensure_loaded(get_tree())
	GameSettings.battle_size_limit = GameSession.get_battle_size_limit()
	GameSettings.npc_ai_difficulty = GameSession.get_npc_ai_difficulty()
	if _btn_close != null:
		_btn_close.text = close_label
	_set_status("")
	switch_tab(initial_tab)
	visible = true


func close_modal() -> void:
	visible = false
	closed.emit()


func get_active_tab() -> String:
	return _active_tab


func switch_tab(tab_id: String) -> void:
	if tab_id == TAB_VIDEO:
		_active_tab = TAB_VIDEO
	elif tab_id == TAB_DIFFICULTY:
		_active_tab = TAB_DIFFICULTY
	else:
		_active_tab = TAB_AUDIO
	if _audio_box != null:
		_audio_box.visible = (_active_tab == TAB_AUDIO)
	if _video_box != null:
		_video_box.visible = (_active_tab == TAB_VIDEO)
	if _difficulty_box != null:
		_difficulty_box.visible = (_active_tab == TAB_DIFFICULTY)
	if _btn_tab_audio != null:
		UITheme.apply_tab_style(_btn_tab_audio, _active_tab == TAB_AUDIO)
	if _btn_tab_video != null:
		UITheme.apply_tab_style(_btn_tab_video, _active_tab == TAB_VIDEO)
	if _btn_tab_difficulty != null:
		UITheme.apply_tab_style(_btn_tab_difficulty, _active_tab == TAB_DIFFICULTY)
	if _active_tab == TAB_AUDIO:
		_sync_audio_controls()
	elif _active_tab == TAB_VIDEO:
		_sync_video_controls()
	else:
		_sync_difficulty_controls()


func _set_status(text: String) -> void:
	if _lbl_status == null:
		return
	_lbl_status.text = text
	_lbl_status.visible = not text.is_empty()


func _build_ui() -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.035, 0.028, 0.022, 0.68)
	add_child(backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(580.0, 0.0)
	var sb: PaintedPanelStyle = UITheme.make_panel_style(Color(0.105, 0.088, 0.072, 0.97), UITheme.GOLD, 3, 4, 24.0, 20.0) as PaintedPanelStyle
	sb.top_trim_color = UITheme.GOLD
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)

	var root_vb: VBoxContainer = VBoxContainer.new()
	root_vb.add_theme_constant_override("separation", 10)
	panel.add_child(root_vb)

	# Ceremonial Header
	var hdr: HBoxContainer = HBoxContainer.new()
	hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	hdr.add_theme_constant_override("separation", 10)
	root_vb.add_child(hdr)
	hdr.add_child(UITheme.make_crown_emblem(Vector2(36.0, 32.0)))

	var title_vb: VBoxContainer = VBoxContainer.new()
	title_vb.add_theme_constant_override("separation", 2)
	hdr.add_child(title_vb)
	title_vb.add_child(UITheme.make_label("游戏设置", 22, UITheme.GOLD))
	title_vb.add_child(UITheme.make_label("音量、显示画面与游戏难度设置 · 自动保存", 12, UITheme.TEXT_DIM))

	root_vb.add_child(UITheme.make_divider(460.0, 14.0))

	# Tab Row (Audio | Video | Difficulty)
	var tab_hb: HBoxContainer = HBoxContainer.new()
	tab_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	tab_hb.add_theme_constant_override("separation", 10)
	root_vb.add_child(tab_hb)

	_btn_tab_audio = Button.new()
	_btn_tab_audio.text = "音量设置"
	_btn_tab_audio.custom_minimum_size = Vector2(154.0, 34.0)
	_btn_tab_audio.focus_mode = Control.FOCUS_NONE
	_btn_tab_audio.add_theme_font_override("font", UITheme.font_bold())
	_btn_tab_audio.add_theme_font_size_override("font_size", 14)
	_btn_tab_audio.pressed.connect(func() -> void: switch_tab(TAB_AUDIO))
	tab_hb.add_child(_btn_tab_audio)

	_btn_tab_video = Button.new()
	_btn_tab_video.text = "视频与画质"
	_btn_tab_video.custom_minimum_size = Vector2(154.0, 34.0)
	_btn_tab_video.focus_mode = Control.FOCUS_NONE
	_btn_tab_video.add_theme_font_override("font", UITheme.font_bold())
	_btn_tab_video.add_theme_font_size_override("font_size", 14)
	_btn_tab_video.pressed.connect(func() -> void: switch_tab(TAB_VIDEO))
	tab_hb.add_child(_btn_tab_video)

	_btn_tab_difficulty = Button.new()
	_btn_tab_difficulty.text = "游戏难度"
	_btn_tab_difficulty.custom_minimum_size = Vector2(154.0, 34.0)
	_btn_tab_difficulty.focus_mode = Control.FOCUS_NONE
	_btn_tab_difficulty.add_theme_font_override("font", UITheme.font_bold())
	_btn_tab_difficulty.add_theme_font_size_override("font_size", 14)
	_btn_tab_difficulty.pressed.connect(func() -> void: switch_tab(TAB_DIFFICULTY))
	tab_hb.add_child(_btn_tab_difficulty)

	_lbl_status = UITheme.make_label("", 12, Color(0.76, 0.94, 0.72))
	_lbl_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_status.visible = false
	root_vb.add_child(_lbl_status)

	_build_audio_box(root_vb)
	_build_video_box(root_vb)
	_build_difficulty_box(root_vb)

	# Unified Footer
	var foot: HBoxContainer = HBoxContainer.new()
	foot.add_theme_constant_override("separation", 10)
	root_vb.add_child(foot)

	var btn_reset: Button = UITheme.make_button("恢复当前页默认", Vector2(146.0, 36.0), 13)
	btn_reset.pressed.connect(_on_reset_current_tab)
	foot.add_child(btn_reset)

	var sp: Control = Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp)

	_btn_close = UITheme.make_button("返回主菜单 (Esc)", Vector2(154.0, 36.0), 13)
	UITheme.apply_button_plaque(_btn_close, Color(1.06, 0.94, 0.72, 0.98), UITheme.GOLD, 12.0, 4.0)
	_btn_close.add_theme_color_override("font_color", Color(1.0, 0.94, 0.78))
	_btn_close.pressed.connect(close_modal)
	foot.add_child(_btn_close)


func _on_reset_current_tab() -> void:
	if _active_tab == TAB_AUDIO:
		GameSettings.reset_audio_defaults(get_tree())
		sfx_mute_changed.emit(GameSettings.sfx_muted)
		_sync_audio_controls()
		_set_status("已恢复默认音量设置。")
	elif _active_tab == TAB_VIDEO:
		GameSettings.reset_video_defaults(get_tree())
		battle_size_changed.emit(GameSettings.battle_size_limit)
		_sync_video_controls()
		_set_status("已恢复默认视频设置。")
	else:
		GameSettings.reset_difficulty_defaults(get_tree())
		npc_ai_difficulty_changed.emit(GameSettings.npc_ai_difficulty)
		_sync_difficulty_controls()
		_set_status("已恢复默认游戏难度设置。")


func _build_audio_box(parent: VBoxContainer) -> void:
	_audio_box = VBoxContainer.new()
	_audio_box.add_theme_constant_override("separation", 10)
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
		if not _syncing:
			GameSettings.set_master_volume(v / 100.0, get_tree())
	)

	var bgm_row: Dictionary = _add_slider_row(cvb, "背景音乐", "主菜单、大地图、酒馆与战场的背景配乐音量")
	_sl_bgm = bgm_row["slider"] as HSlider
	_lbl_bgm_val = bgm_row["val"] as Label
	_sl_bgm.value_changed.connect(func(v: float) -> void:
		_lbl_bgm_val.text = "%d%%" % int(round(v))
		if not _syncing:
			GameSettings.set_bgm_volume(v / 100.0, get_tree())
	)

	_chk_bgm_mute = CheckBox.new()
	_chk_bgm_mute.text = "静音背景音乐（保留音效）"
	_chk_bgm_mute.focus_mode = Control.FOCUS_NONE
	_chk_bgm_mute.toggled.connect(func(on: bool) -> void:
		if not _syncing:
			GameSettings.set_bgm_muted(on, get_tree())
	)
	cvb.add_child(_chk_bgm_mute)

	var sfx_row: Dictionary = _add_slider_row(cvb, "战场与界面音效", "兵刃碰撞、弓弩号角与按钮点击音效音量")
	_sl_sfx = sfx_row["slider"] as HSlider
	_lbl_sfx_val = sfx_row["val"] as Label
	_sl_sfx.value_changed.connect(func(v: float) -> void:
		_lbl_sfx_val.text = "%d%%" % int(round(v))
		if not _syncing:
			GameSettings.set_sfx_volume(v / 100.0, get_tree())
	)

	_chk_sfx_mute = CheckBox.new()
	_chk_sfx_mute.text = "静音战场与界面音效（保留背景音乐）"
	_chk_sfx_mute.focus_mode = Control.FOCUS_NONE
	_chk_sfx_mute.toggled.connect(func(on: bool) -> void:
		if not _syncing:
			GameSettings.set_sfx_muted(on, get_tree())
			sfx_mute_changed.emit(on)
	)
	cvb.add_child(_chk_sfx_mute)

	var test_hb: HBoxContainer = HBoxContainer.new()
	test_hb.alignment = BoxContainer.ALIGNMENT_END
	cvb.add_child(test_hb)
	var btn_test: Button = UITheme.make_button("试听点击音效", Vector2(124.0, 28.0), 12)
	btn_test.pressed.connect(func() -> void:
		var ua: Node = get_tree().root.get_node_or_null("UIAudio") if get_tree() != null else null
		if ua != null and ua.has_method("play_click"):
			ua.call("play_click")
	)
	test_hb.add_child(btn_test)


func _build_video_box(parent: VBoxContainer) -> void:
	_video_box = VBoxContainer.new()
	_video_box.add_theme_constant_override("separation", 10)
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
		if not _syncing and idx >= 0 and idx < GameSettings.WINDOW_MODES.size():
			GameSettings.set_window_mode(GameSettings.WINDOW_MODES[idx], get_tree())
			_opt_resolution.disabled = (GameSettings.window_mode != "windowed")
			_set_status("显示模式已更新。")
	)

	_opt_resolution = _add_option_row(cvb, "窗口分辨率", "仅窗口化模式下生效，自动适配当前显示器")
	for res_s: String in GameSettings.RESOLUTIONS:
		_opt_resolution.add_item(res_s.replace("x", " × "))
	_opt_resolution.item_selected.connect(func(idx: int) -> void:
		if not _syncing and idx >= 0 and idx < GameSettings.RESOLUTIONS.size():
			GameSettings.set_resolution(GameSettings.RESOLUTIONS[idx], get_tree())
			_set_status("窗口分辨率已调整为 %s。" % GameSettings.RESOLUTIONS[idx])
	)

	_chk_vsync = CheckBox.new()
	_chk_vsync.text = "开启垂直同步 (V-Sync · 防止画面撕裂)"
	_chk_vsync.focus_mode = Control.FOCUS_NONE
	_chk_vsync.toggled.connect(func(on: bool) -> void:
		if not _syncing:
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
		if not _syncing and idx >= 0 and idx < GameSettings.FPS_LIMITS.size():
			GameSettings.set_max_fps(GameSettings.FPS_LIMITS[idx], get_tree())
			_set_status("帧率上限已更新。")
	)

	_opt_battle_size = _add_option_row(cvb, "战场同屏规模", "3D 战场最大同屏士兵数，超额兵力分批增援")
	for preset: int in GameSession.BATTLE_SIZE_PRESETS:
		_opt_battle_size.add_item("%d 人" % preset)
	_opt_battle_size.item_selected.connect(func(idx: int) -> void:
		if not _syncing and idx >= 0 and idx < GameSession.BATTLE_SIZE_PRESETS.size():
			var lim: int = GameSession.BATTLE_SIZE_PRESETS[idx]
			GameSettings.set_battle_size_limit(lim, get_tree())
			battle_size_changed.emit(lim)
			_set_status("战场同屏人数上限已设为 %d 人。" % lim)
	)


func _build_difficulty_box(parent: VBoxContainer) -> void:
	_difficulty_box = VBoxContainer.new()
	_difficulty_box.add_theme_constant_override("separation", 10)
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
		if not _syncing and idx >= 0 and idx < GameSession.NPC_AI_DIFFICULTY_OPTIONS.size():
			var tier_val: int = GameSession.NPC_AI_DIFFICULTY_OPTIONS[idx]
			GameSettings.set_npc_ai_difficulty(tier_val, get_tree())
			npc_ai_difficulty_changed.emit(tier_val)
			_sync_difficulty_desc()
			_set_status("NPC 战术 AI 难度已设为：%s。" % GameSettings.get_npc_ai_difficulty_label(tier_val))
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
	_syncing = true
	_sl_master.value = round(GameSettings.master_volume * 100.0)
	_lbl_master_val.text = "%d%%" % int(round(_sl_master.value))
	_sl_bgm.value = round(GameSettings.bgm_volume * 100.0)
	_lbl_bgm_val.text = "%d%%" % int(round(_sl_bgm.value))
	_chk_bgm_mute.button_pressed = GameSettings.bgm_muted
	_sl_sfx.value = round(GameSettings.sfx_volume * 100.0)
	_lbl_sfx_val.text = "%d%%" % int(round(_sl_sfx.value))
	if _chk_sfx_mute != null:
		_chk_sfx_mute.button_pressed = GameSettings.sfx_muted
	_syncing = false


func _sync_video_controls() -> void:
	_syncing = true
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
	_syncing = false


func _sync_difficulty_controls() -> void:
	_syncing = true
	if _opt_npc_ai_difficulty != null:
		var ai_idx: int = GameSession.NPC_AI_DIFFICULTY_OPTIONS.find(GameSettings.npc_ai_difficulty)
		_opt_npc_ai_difficulty.selected = maxi(0, ai_idx)
	_sync_difficulty_desc()
	_syncing = false


func _sync_difficulty_desc() -> void:
	if _lbl_ai_diff_desc != null:
		_lbl_ai_diff_desc.text = GameSettings.get_npc_ai_difficulty_desc(GameSettings.npc_ai_difficulty)
