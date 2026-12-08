class_name TutorialState
extends RefCounted
## Pure headless-safe interactive tutorial state machine for Calardia.
## Covers both Overworld Campaign controls/loop and 3D Tactical Battlefield controls,
## supporting a seamless Campaign -> Battle -> Campaign return guided flow as well as standalone practice.

const PREFS_PATH: String = "user://empty_crown_tutorial_prefs.json"

## Flow mode: "none" | "full" | "campaign_only" | "battle_only"
var flow_mode: String = "none"
## Active track: "campaign" | "battle"
var track: String = "campaign"
var active: bool = false
var step_index: int = 0
var collapsed: bool = false
var awaiting_campaign_debrief: bool = false
var current_sub_hint: String = ""

var completed_steps: Dictionary = {} # step_id -> true
var campaign_tutorial_done: bool = false
var battle_tutorial_done: bool = false
var _prefs_loaded: bool = false


static func get_campaign_steps() -> Array[Dictionary]:
	return [
		{
			"id": "camp_camera",
			"track": "campaign",
			"title": "1. 旋转与缩放 3D 六国沙盘",
			"body": "• WASD / 方向键：平移地图视角\n• 鼠标左键按住拖拽 或 Q / E：360° 旋转沙盘\n• 鼠标滚轮：缩放视距（近赏城堡，远览六国）\n• 按 F 键：镜头一键回到我方佣兵团",
			"objective": "拖动左键旋转地图、滚轮缩放或按 WASD 移动视角",
			"helper_id": "",
			"helper_label": "",
		},
		{
			"id": "camp_march",
			"track": "campaign",
			"title": "2. 沙盘行军与骑砍时间流",
			"body": "• 鼠标右键点击陆地：命令佣兵团行军（动则时间流逝）\n• 短按鼠标左键：原地停步（停则时间自动暂停）\n• 按住 Space 或点底部时间盘「扎营」：原地推进时间恢复伤兵\n• 底部时间盘可随时切换 1x / 2.5x 加速或手动暂停",
			"objective": "鼠标右键点击附近陆地，命令佣兵团迈出第一步",
			"helper_id": "",
			"helper_label": "",
		},
		{
			"id": "camp_settlement",
			"track": "campaign",
			"title": "3. 进村入城：补给、招募与接悬赏",
			"body": "• 鼠标右键点击城镇或村庄微缩模型即可造访：\n  - 村庄：低价招募各国 T1 志愿兵\n  - 大城镇：市场购置多样军粮、倒卖六国特产与坐骑驮畜，酒馆赎卖俘虏与招募演义英雄、旅店休养、接佣兵悬赏！",
			"objective": "右键点击附近的城镇或村庄模型并进入界面",
			"helper_id": "focus_nearest_settlement",
			"helper_label": "定位附近城镇",
		},
		{
			"id": "camp_party",
			"track": "campaign",
			"title": "4. 战团管理、英雄加点与兵种进阶",
			"body": "• 按 P 键打开战团管理与行囊，按 C 键打开六属性十二技能树与战团职务：\n  - 英雄通过实战与日常自动习得技能，升级后分配属性点/专注点并挑选专精\n  - 士兵积累经验后可沿分支树进阶（点击+1 / Shift+5 / Ctrl全升）\n  - 留意右下角口粮天数，展开后勤抽屉可查看负重与每周发薪日，避免欠饷或超重减速",
			"objective": "按 P 键或点击左下角「部队 P」打开部队管理界面",
			"helper_id": "open_party_modal",
			"helper_label": "打开部队界面 (P)",
		},
		{
			"id": "camp_intercept",
			"track": "campaign",
			"title": "5. 追击拦截游荡盗匪",
			"body": "• 地图上绿/黄铭牌敌军实力较弱，红色铭牌代表强敌慎战\n• 鼠标右键点击敌军即可自动追击拦截，接触后进入战前编组\n• 已在附近为你安排了一支「河畔流寇（新手演练）」练手！",
			"objective": "右键追击并截停一支附近盗匪（建议先打演练流寇）",
			"helper_id": "focus_nearest_bandit",
			"helper_label": "定位附近演练盗匪",
		},
		{
			"id": "camp_prebattle_group",
			"track": "campaign",
			"title": "6. 战前自由编组并亲自上阵",
			"body": "• 在战前编组界面可自由配置初始最多 6 支战术小队（高阶战术可扩展至 8 支）：\n  - 上方勾选出战演义英雄（最多 3 人）并指定主帅\n  - 右侧可拆分/合并小队并预设初始阵型（方阵/盾墙/散阵/楔形）\n• 点击底部「亲自指挥 · 进入 3D 战场！」开启实战引导！",
			"objective": "在遭遇界面点击「亲自指挥 · 进入 3D 战场！」进入 3D 战场",
			"helper_id": "launch_battle_tutorial",
			"helper_label": "重新打开战前编组",
		},
		{
			"id": "camp_debrief",
			"track": "campaign",
			"title": "7. 战后结算与佣兵成长闭环",
			"body": "• 恭喜完成首战！现在你已掌握《空冕》完整战役循环：\n  1) 战斗胜利直接缴获金币，查看战报中的击杀、经验与俘虏\n  2) 按 C 为英雄分配属性/专注点与专精，按 P 为士兵进阶与管理行囊\n  3) 回城镇赎卖俘虏、低买高卖特产坐骑、补充多样军粮接悬赏，按 F5 随时存档！",
			"objective": "点击下方「完成教程」即可自由驰骋六国沙盘！",
			"helper_id": "",
			"helper_label": "",
		},
	]


static func get_battle_steps() -> Array[Dictionary]:
	return [
		{
			"id": "battle_camera_pause",
			"track": "battle",
			"title": "1. 战场镜头与战术暂停",
			"body": "• 战术暂停中，可以从容观察与下令\n• WASD 平移 · 滚轮缩放 · Q/E 旋转\n• Space 暂停/继续 · Tab 切换倍速",
			"objective": "移动/缩放/旋转战场镜头，或按 Space 切换战术暂停",
			"helper_id": "",
			"helper_label": "",
		},
		{
			"id": "battle_select",
			"track": "battle",
			"title": "2. 选中与编组部队",
			"body": "• 左键点部队或底部兵牌即可选中，拖框可多选\n• 数字键 1-3 快速切换 · Shift 增减选",
			"objective": "左键点击/拖拽框选部队，或按数字键 1-3 切换选中队伍",
			"helper_id": "",
			"helper_label": "",
		},
		{
			"id": "battle_drag_formation",
			"track": "battle",
			"title": "3. 核心精髓：右键拖拽布阵",
			"body": "• 右键点地面：整队行军\n• 右键按住拖拽：拉出战线的宽度和朝向，松开即执行\n• Shift + 右键：追加路径点",
			"objective": "选中部队后，按住鼠标右键在地面拖拽拉出一条战线并松开",
			"helper_id": "",
			"helper_label": "",
		},
		{
			"id": "battle_formation",
			"track": "battle",
			"title": "4. 战术变阵（F1 - F4）",
			"body": "• F1 横列：常规战线\n• F2 盾墙：正面硬抗冲锋和箭雨\n• F3 散兵：减少远程伤亡\n• F4 楔形：骑兵冲锋凿阵",
			"objective": "按 F1 - F4 或点击底部阵型按钮，为选中部队变换一次阵型",
			"helper_id": "",
			"helper_label": "",
		},
		{
			"id": "battle_attack",
			"track": "battle",
			"title": "5. 发起进攻与兵种克制",
			"body": "• 右键点敌军：进攻 / 冲锋\n• 骑兵打侧背最伤士气；长枪克骑兵；弓弩占高地更强\n• 敌军溃逃后可右键追击",
			"objective": "选中我方部队，右键点击一支敌军发起进攻或冲锋",
			"helper_id": "",
			"helper_label": "",
		},
		{
			"id": "battle_minimap_ai",
			"track": "battle",
			"title": "6. 战术小地图与 AI 托管辅助",
			"body": "• 小地图：左键移镜，右键隔空下令（N 折叠）\n• G 或顶部「AI接管」：交给战术 AI，再按 G 收回\n• H 查看全部快捷键",
			"objective": "点击一次左上角小地图，或按 G 体验一次 AI 托管切换",
			"helper_id": "",
			"helper_label": "",
		},
		{
			"id": "battle_victory",
			"track": "battle",
			"title": "7. 决胜战场 · 赢得首胜",
			"body": "• 盯紧兵牌四条状态：兵 / 士 / 体 / 箭，士气归零会溃逃\n• 击溃全部敌军即获胜\n• 结束后：独立演练点右上角「主菜单」；战役中点「返回大地图」",
			"objective": "击溃敌军赢得战斗，或点击下方「完成教程」自由游玩",
			"helper_id": "",
			"helper_label": "",
		},
	]


func ensure_prefs_loaded(path: String = PREFS_PATH) -> void:
	if _prefs_loaded:
		return
	_prefs_loaded = true
	if not FileAccess.file_exists(path):
		return
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		var d: Dictionary = parsed as Dictionary
		campaign_tutorial_done = bool(d.get("campaign_tutorial_done", false))
		battle_tutorial_done = bool(d.get("battle_tutorial_done", false))


func save_prefs(path: String = PREFS_PATH) -> bool:
	if GameSession.showcase_mode:
		push_warning("TutorialState: save_prefs skipped in showcase mode (no user:// writes).")
		return false
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	var payload: Dictionary = {
		"campaign_tutorial_done": campaign_tutorial_done,
		"battle_tutorial_done": battle_tutorial_done,
	}
	f.store_string(JSON.stringify(payload, "\t"))
	f.close()
	return true


func start_full_tutorial() -> void:
	ensure_prefs_loaded()
	flow_mode = "full"
	track = "campaign"
	active = true
	step_index = 0
	collapsed = false
	awaiting_campaign_debrief = false
	current_sub_hint = ""
	completed_steps.clear()


func start_campaign_tutorial() -> void:
	ensure_prefs_loaded()
	flow_mode = "campaign_only"
	track = "campaign"
	active = true
	step_index = 0
	collapsed = false
	awaiting_campaign_debrief = false
	current_sub_hint = ""
	completed_steps.clear()


func start_battle_tutorial(preserve_campaign_debrief: bool = false) -> void:
	ensure_prefs_loaded()
	var keep_debrief: bool = preserve_campaign_debrief and awaiting_campaign_debrief
	flow_mode = "full" if keep_debrief else "battle_only"
	track = "battle"
	active = true
	step_index = 0
	collapsed = false
	awaiting_campaign_debrief = keep_debrief
	current_sub_hint = ""
	completed_steps.clear()


func stop_tutorial(mark_current_track_done: bool = false) -> void:
	if mark_current_track_done and active:
		if track == "campaign":
			campaign_tutorial_done = true
		elif track == "battle":
			battle_tutorial_done = true
		save_prefs()
	active = false
	flow_mode = "none"
	awaiting_campaign_debrief = false
	current_sub_hint = ""


func get_steps_for_track(p_track: String = "") -> Array[Dictionary]:
	var t: String = track if p_track.is_empty() else p_track
	return get_battle_steps() if t == "battle" else get_campaign_steps()


func get_step_count() -> int:
	return get_steps_for_track().size()


func get_current_step() -> Dictionary:
	var steps: Array[Dictionary] = get_steps_for_track()
	if steps.is_empty():
		return {}
	var idx: int = clampi(step_index, 0, steps.size() - 1)
	return steps[idx]


func get_current_step_id() -> String:
	var st: Dictionary = get_current_step()
	return String(st.get("id", ""))


func is_last_step() -> bool:
	return step_index >= get_step_count() - 1


func is_current_step_completed() -> bool:
	var sid: String = get_current_step_id()
	return not sid.is_empty() and bool(completed_steps.get(sid, false))


func next_step() -> bool:
	if not active:
		return false
	current_sub_hint = ""
	var total: int = get_step_count()
	if step_index < total - 1:
		step_index += 1
		return true
	# Finishing the last step of current track
	if track == "campaign":
		campaign_tutorial_done = true
		save_prefs()
		active = false
		flow_mode = "none"
		awaiting_campaign_debrief = false
		return false
	else:
		battle_tutorial_done = true
		save_prefs()
		active = false
		if not awaiting_campaign_debrief:
			flow_mode = "none"
		return false


func prev_step() -> bool:
	if not active or step_index <= 0:
		return false
	current_sub_hint = ""
	step_index -= 1
	return true


func on_enter_battle_from_campaign() -> void:
	if not active:
		return
	if track == "campaign" and (flow_mode == "full" or flow_mode == "campaign_only"):
		completed_steps["camp_prebattle_group"] = true
		awaiting_campaign_debrief = true
		track = "battle"
		step_index = 0
		collapsed = false
		current_sub_hint = ""


func on_return_to_campaign_from_battle(battle_won: bool = true, retreated: bool = false) -> void:
	if awaiting_campaign_debrief:
		if battle_won:
			battle_tutorial_done = true
			save_prefs()
		active = true
		track = "campaign"
		step_index = get_campaign_steps().size() - 1 # camp_debrief
		collapsed = false
		awaiting_campaign_debrief = false
		if retreated:
			current_sub_hint = "已安全撤回大地图！可先回城休整招兵，或随时点右上角「教程」重温。"
		elif not battle_won:
			current_sub_hint = "首战失利没关系！残部已在附近重整，可进城休养，或去主菜单单独练习 3D 战场。"
		else:
			current_sub_hint = ""
	elif active and track == "battle":
		# Standalone battle tutorial returned to campaign
		active = false
		flow_mode = "none"
		current_sub_hint = ""


func report_action(action_id: String) -> Dictionary:
	## Evaluates a player action against the current tutorial step.
	## Returns {"matched": bool, "completed_step": bool, "step_id": String, "hint": String, "auto_advance": bool}.
	var out: Dictionary = {
		"matched": false,
		"completed_step": false,
		"step_id": "",
		"hint": "",
		"auto_advance": false,
	}
	if not active:
		return out

	var cur_id: String = get_current_step_id()
	if cur_id.is_empty():
		return out
	out["step_id"] = cur_id

	# Special progressive sub-hint: right-click move during drag-formation step teaches drag specifically
	if cur_id == "battle_drag_formation" and action_id == "battle_move_click":
		if not is_current_step_completed():
			current_sub_hint = "已移动！再试一次：按住鼠标右键不放并拖动，拉出战线宽度与朝向！"
			out["matched"] = true
			out["hint"] = current_sub_hint
		return out

	# Special case: if player enters encounter early during campaign steps 1-5, fast-forward cleanly to Step 6
	if track == "campaign" and action_id == "camp_intercept" and cur_id in ["camp_camera", "camp_march", "camp_settlement", "camp_party", "camp_intercept"]:
		completed_steps[cur_id] = true
		completed_steps["camp_intercept"] = true
		current_sub_hint = ""
		step_index = 5 # camp_prebattle_group
		out["matched"] = true
		out["completed_step"] = true
		out["step_id"] = "camp_intercept"
		out["auto_advance"] = false # already positioned cleanly on Step 6
		return out

	# Special case: auto-resolving an encounter on Step 5/6 moves cleanly to Step 7 debrief
	if track == "campaign" and action_id == "camp_auto_resolved" and cur_id in ["camp_intercept", "camp_prebattle_group"]:
		completed_steps["camp_prebattle_group"] = true
		step_index = get_campaign_steps().size() - 1 # camp_debrief
		current_sub_hint = "你选择了坐镇自动结算！下次遭遇战选「亲自指挥 · 进入 3D 战场！」或从主菜单入口均可体验 3D 战场引导。"
		out["matched"] = true
		out["completed_step"] = true
		out["step_id"] = "camp_prebattle_group"
		out["hint"] = current_sub_hint
		out["auto_advance"] = false
		return out

	# Special case: winning a battle while on ANY battle step fast-forwards cleanly to Step 7 & marks done
	if track == "battle" and action_id == "battle_victory":
		step_index = get_battle_steps().size() - 1 # battle_victory
		if not bool(completed_steps.get("battle_victory", false)):
			completed_steps["battle_victory"] = true
			current_sub_hint = "教程完成！战役中点「返回大地图」结算战果。" if awaiting_campaign_debrief else "教程完成！点击右上角「主菜单」（或结算窗口的「返回主菜单」）回到主界面。"
			battle_tutorial_done = true
			save_prefs()
			out["matched"] = true
			out["completed_step"] = true
			out["step_id"] = "battle_victory"
			out["auto_advance"] = false
		return out

	# Special case: losing a battle does NOT falsely claim victory; shows supportive retry hint
	if track == "battle" and action_id == "battle_defeat":
		step_index = get_battle_steps().size() - 1
		current_sub_hint = "本场战斗惜败，没关系！点击「返回大地图」结算战果后休整重来。" if awaiting_campaign_debrief else "本场战斗惜败，没关系！可点「再来一局」继续演练，或返回主菜单。"
		out["matched"] = true
		out["completed_step"] = false
		out["step_id"] = "battle_victory"
		out["hint"] = current_sub_hint
		out["auto_advance"] = false
		return out

	if action_id == cur_id:
		if not bool(completed_steps.get(cur_id, false)):
			completed_steps[cur_id] = true
			current_sub_hint = ""
			out["matched"] = true
			out["completed_step"] = true
			# Never auto-skip after a single keypress; let players read and test all controls
			# in the current step and click "下一步" when ready.
			out["auto_advance"] = false
		return out

	return out
