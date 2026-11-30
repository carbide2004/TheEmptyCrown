class_name CampaignView
extends Node3D
## Main 3D Rotatable Overworld Sandbox Map controller for Calardia v0.9 Mercenary Campaign.
## Bridges pure CampaignWorld simulation with 3D tabletop continental diorama, 36 settlement miniatures,
## animated party tokens, Warband time flow, and seamless transitions into/out of 3D BattleView.

const HUD_REFRESH_INTERVAL: float = 0.14
const BATTLE_SCENE_PATH: String = "res://scenes/battle.tscn"
const MAIN_MENU_SCENE_PATH: String = "res://scenes/main_menu.tscn"

var campaign: CampaignWorld
var map_mesh: CampaignMapMesh
var cam_rig: CampaignCamera
var hud: CampaignHUD

var _world_env: WorldEnvironment
var _sky_mat: ProceduralSkyMaterial
var _sun_light: DirectionalLight3D

var _parties_root: Node3D
var _unit_textures: Dictionary = {} # unit_id -> Texture2D
var _player_token: Dictionary = {} # {root, sprite, label, base_disc}
var _bandit_tokens: Dictionary = {} # bandit_id -> Dictionary
var _waypoint_ring: MeshInstance3D
var _path_line_mi: MeshInstance3D
var _path_line_mesh: ImmediateMesh
var _path_mat: StandardMaterial3D

var _hud_timer: float = 0.0
var _anim_clock: float = 0.0
var _space_camp_held: bool = false
var _tut_cam_init_focus: Vector2 = Vector2.ZERO
var _tut_cam_init_yaw: float = 0.0
var _tut_cam_init_dist: float = 54.0


func _ready() -> void:
	_setup_environment()
	_setup_scene_nodes()

	var is_return_from_battle: bool = false
	if GameSession.active_campaign != null and GameSession.active_campaign is CampaignWorld:
		campaign = GameSession.active_campaign as CampaignWorld
		is_return_from_battle = (GameSession.mode == "campaign_return")
	else:
		campaign = CampaignWorld.new()
		if not campaign.start_new_campaign("aurelia", "卡拉迪亚自由佣兵团"):
			push_error("CampaignView: Failed to start default campaign.")
			return
		GameSession.start_campaign_mode(campaign)

	_preload_unit_textures()
	map_mesh.build_world_map(campaign)
	cam_rig.configure_bounds(campaign.terrain)

	if GameSession.has_saved_camera:
		cam_rig.reset_to(
			GameSession.saved_camera_focus,
			GameSession.saved_camera_distance,
			GameSession.saved_camera_yaw,
			GameSession.saved_camera_pitch
		)
	else:
		cam_rig.reset_to(campaign.player.pos, 54.0, 0.0)

	_spawn_player_token()
	_sync_bandit_tokens(0.0)
	_sync_player_token(0.0)
	_reset_tutorial_camera_baseline()

	if is_return_from_battle:
		var battle_return: Dictionary = GameSession.consume_battle_return()
		var battle_result: BattleResult = battle_return.get("result") as BattleResult
		var battle_retreated: bool = bool(battle_return.get("retreated", false))
		var battle_won: bool = (not battle_retreated) and battle_result != null and battle_result.winner_team == 0
		GameSession.tutorial.on_return_to_campaign_from_battle(battle_won, battle_retreated)
		var pos_before: Vector2 = campaign.player.pos
		var debrief: Dictionary = campaign.apply_battle_result(battle_result, battle_retreated)
		if bool(debrief.get("regrouped", false)) or campaign.player.pos.distance_to(pos_before) > 8.0:
			cam_rig.snap_focus_to(campaign.player.pos)
		_sync_bandit_tokens(0.0)
		_sync_player_token(0.0)
		map_mesh.refresh_settlement_badges(campaign)
		if not campaign.is_tutorial_campaign:
			campaign.save_to_file()
		hud.tutorial_panel.bind_state(GameSession.tutorial)
		hud.refresh_hud(campaign, cam_rig.focus_xz)
		if not debrief.is_empty():
			hud.show_post_battle_debrief(debrief)
		hud.sync_tutorial_overlay()
	else:
		hud.tutorial_panel.bind_state(GameSession.tutorial)
		hud.refresh_hud(campaign, cam_rig.focus_xz)
		if GameSession.tutorial.active and GameSession.tutorial.track == "campaign":
			hud.show_callout("新手引导已开启！跟随右上角目标一步步熟悉大世界战役操作。", Color(0.66, 0.96, 0.68), 4.0)
		else:
			hud.show_callout("欢迎来到卡拉迪亚六国沙盘！右键行军/访城/追击，左键拖拽或 Q/E 旋转地图。", UITheme.GOLD, 4.2)


func _setup_environment() -> void:
	var env: Environment = Environment.new()
	var sky: Sky = Sky.new()
	_sky_mat = ProceduralSkyMaterial.new()
	_sky_mat.sky_top_color = Color(0.32, 0.46, 0.62)
	_sky_mat.sky_horizon_color = Color(0.78, 0.75, 0.66)
	_sky_mat.ground_horizon_color = Color(0.28, 0.34, 0.38)
	_sky_mat.ground_bottom_color = Color(0.12, 0.16, 0.20)
	sky.sky_material = _sky_mat

	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.78
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.fog_enabled = true
	env.fog_light_color = Color(0.70, 0.72, 0.68)
	env.fog_density = 0.0014
	env.fog_sky_affect = 0.35

	_world_env = WorldEnvironment.new()
	_world_env.name = "CampaignWorldEnv"
	_world_env.environment = env
	add_child(_world_env)

	_sun_light = DirectionalLight3D.new()
	_sun_light.name = "SunLight"
	_sun_light.light_color = Color(1.0, 0.92, 0.78)
	_sun_light.light_energy = 1.50
	_sun_light.shadow_enabled = true
	_sun_light.shadow_bias = 0.06
	_sun_light.directional_shadow_max_distance = 240.0
	_sun_light.rotation_degrees = Vector3(-42.0, -35.0, 0.0)
	add_child(_sun_light)


func _setup_scene_nodes() -> void:
	map_mesh = CampaignMapMesh.new()
	map_mesh.name = "CampaignMapMesh"
	add_child(map_mesh)

	cam_rig = CampaignCamera.new()
	cam_rig.name = "CampaignCamera"
	add_child(cam_rig)

	_parties_root = Node3D.new()
	_parties_root.name = "PartiesRoot"
	add_child(_parties_root)

	# Glowing waypoint target ring on ground
	_waypoint_ring = MeshInstance3D.new()
	_waypoint_ring.name = "WaypointRing"
	_waypoint_ring.mesh = GroundMarkerKit.flat_ring_mesh()
	_waypoint_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_waypoint_ring.material_override = GroundMarkerKit.make_material(GroundMarkerKit.TEX_STROKE, Color(0.42, 0.26, 0.12, 0.9), 1)
	_waypoint_ring.visible = false
	add_child(_waypoint_ring)

	# Marching route indicator ribbon
	_path_line_mesh = ImmediateMesh.new()
	_path_line_mi = MeshInstance3D.new()
	_path_line_mi.name = "PathLine"
	_path_line_mi.mesh = _path_line_mesh
	_path_line_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Pale snowy/steppe map: route in dark map ink instead of chalk.
	_path_mat = GroundMarkerKit.make_material(GroundMarkerKit.TEX_CHEVRON, Color(0.24, 0.16, 0.10, 0.85), 1)
	add_child(_path_line_mi)

	hud = CampaignHUD.new()
	hud.name = "CampaignHUD"
	add_child(hud)
	hud.pause_toggled.connect(_on_pause_toggled)
	hud.speed_toggled.connect(_on_speed_toggled)
	hud.camp_toggled.connect(_on_camp_toggled)
	hud.stop_rest_requested.connect(_on_stop_rest_requested)
	hud.party_modal_requested.connect(_open_party_modal)
	hud.character_modal_requested.connect(_open_character_modal)
	hud.focus_player_requested.connect(_focus_on_player)
	hud.save_requested.connect(_on_save_requested)
	hud.main_menu_requested.connect(_on_main_menu_requested)
	hud.minimap_clicked.connect(func(xz: Vector2) -> void: cam_rig.focus_on(xz))
	hud.encounter_fight_requested.connect(_on_encounter_fight)
	hud.encounter_auto_requested.connect(_on_encounter_auto_resolve)
	hud.encounter_retreat_requested.connect(_on_encounter_retreat)
	hud.settlement_rest_started.connect(_on_settlement_rest_started)
	hud.modal_state_changed.connect(_on_modal_state_changed)
	hud.tutorial_toggle_requested.connect(_on_tutorial_toggle)
	hud.tutorial_helper_requested.connect(_on_tutorial_helper)
	hud.tutorial_finished.connect(_on_tutorial_finished)


func _preload_unit_textures() -> void:
	_unit_textures.clear()
	for uid in campaign.registry.get_all_unit_ids():
		var udef: Dictionary = campaign.registry.get_unit(uid)
		var spath: String = String(udef.get("sprite_path", ""))
		var tex: Texture2D = ViewAssetUtils.load_texture(spath) if not spath.is_empty() else null
		if tex != null:
			_unit_textures[uid] = tex


func _process(delta: float) -> void:
	if campaign == null or campaign.player == null:
		return
	var modal_open: bool = hud.is_any_modal_open()
	cam_rig.input_enabled = not modal_open

	if not modal_open:
		campaign.step(delta)
		_check_pending_campaign_triggers()
		_poll_tutorial_camera_action()

	_anim_clock += delta * (campaign.time_speed if campaign.is_time_flowing() else 0.35)
	_update_day_night_lighting()
	_sync_player_token(delta)
	_sync_bandit_tokens(delta)
	_sync_path_visuals()

	_hud_timer += delta
	if _hud_timer >= HUD_REFRESH_INTERVAL:
		_hud_timer = 0.0
		hud.refresh_hud(campaign, cam_rig.focus_xz)
		map_mesh.refresh_settlement_badges(campaign)


func _input(event: InputEvent) -> void:
	# Always release hold-to-camp even if a modal opened (e.g., ambush) while Space was held
	if _space_camp_held and event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.keycode == KEY_SPACE and not kev.pressed:
			_space_camp_held = false
			if campaign != null:
				campaign.set_waiting_in_camp(false)


func _unhandled_input(event: InputEvent) -> void:
	if campaign == null or campaign.player == null:
		return

	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.keycode == KEY_SPACE and not hud.is_any_modal_open():
			if kev.pressed and not kev.echo:
				_space_camp_held = true
				campaign.set_waiting_in_camp(true)
			elif not kev.pressed and _space_camp_held:
				_space_camp_held = false
				campaign.set_waiting_in_camp(false)
			return
		if not kev.pressed or kev.echo:
			return
		match kev.keycode:
			KEY_P:
				if hud.party_modal.visible:
					hud.party_modal.close_modal()
				elif hud.character_modal.visible:
					hud.character_modal.visible = false
					_open_party_modal()
				elif not hud.is_any_modal_open():
					_open_party_modal()
			KEY_C:
				if hud.character_modal.visible:
					hud.character_modal.close_modal()
				elif hud.party_modal.visible:
					hud.party_modal.visible = false
					_open_character_modal("")
				elif not hud.is_any_modal_open():
					_open_character_modal("")
			KEY_F:
				if not hud.is_any_modal_open():
					_focus_on_player()
			KEY_F5:
				_on_save_requested()
			KEY_ESCAPE:
				if hud.party_modal.visible:
					hud.party_modal.close_modal()
				elif hud.character_modal.visible:
					hud.character_modal.close_modal()
				elif hud.settlement_modal.visible:
					hud.settlement_modal.close_modal()
				elif hud.is_debrief_open():
					hud.close_debrief()
				elif not hud.is_any_modal_open():
					_on_pause_toggled()

	if hud.is_any_modal_open():
		return

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_handle_order_click(mb.position)
		elif mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			# Short left-click (without rotating drag) stops the warband cleanly
			if not cam_rig.was_lmb_rotate_drag():
				campaign.stop_player()
				campaign.set_waiting_in_camp(false)
				campaign.stop_resting()


func _handle_order_click(screen_pos: Vector2) -> void:
	# 1. Pick roaming bandit first (for clean interception)
	var picked_bandit: CampaignParty = _pick_bandit_near_screen(screen_pos, 42.0)
	if picked_bandit != null:
		campaign.order_intercept_bandit(picked_bandit.id)
		_report_tutorial_action("camp_march")
		hud.show_callout("追击拦截：%s（%d 人）" % [picked_bandit.name_zh, picked_bandit.get_total_troops()], Color(0.98, 0.72, 0.36), 2.0)
		return

	# 2. Pick settlement miniature (Village / Town / Castle)
	var picked_settlement: CampaignSettlement = _pick_settlement_near_screen(screen_pos, 46.0)
	if picked_settlement != null:
		campaign.order_interact_settlement(picked_settlement.id)
		_report_tutorial_action("camp_march")
		_check_pending_campaign_triggers()
		return

	# 3. Otherwise raycast to 3D continental ground and march there
	var hit: Dictionary = cam_rig.screen_to_ground(screen_pos)
	if bool(hit.get("hit", false)):
		var hit_pos: Vector3 = hit["pos"] as Vector3
		var target_xz: Vector2 = Vector2(hit_pos.x, hit_pos.z)
		if campaign.terrain.is_in_sea(target_xz.x, target_xz.y):
			hud.show_callout("海域无法徒步通行，请选择陆地目标。", Color(0.65, 0.82, 0.96), 1.6)
			return
		campaign.order_move_to(target_xz)
		_report_tutorial_action("camp_march")


func _check_pending_campaign_triggers() -> void:
	if hud.is_any_modal_open():
		return
	if not campaign.pending_encounter_bandit_id.is_empty():
		var b: CampaignParty = campaign.get_bandit(campaign.pending_encounter_bandit_id)
		if b != null:
			hud.battle_group_modal.open_encounter(campaign, b, _unit_textures)
			_report_tutorial_action("camp_intercept")
			hud.sync_tutorial_overlay()
			return
		campaign.pending_encounter_bandit_id = ""
	if not campaign.pending_settlement_id.is_empty():
		var s: CampaignSettlement = campaign.get_settlement(campaign.pending_settlement_id)
		campaign.pending_settlement_id = ""
		if s != null:
			hud.settlement_modal.open_for_settlement(campaign, s, _unit_textures)
			_report_tutorial_action("camp_settlement")
			hud.sync_tutorial_overlay()


func _pick_bandit_near_screen(screen_pos: Vector2, max_px: float) -> CampaignParty:
	var best: CampaignParty = null
	var best_d: float = max_px
	for b in campaign.bandits:
		if not campaign.is_bandit_spotted(b):
			continue
		var gy: float = campaign.terrain.get_height(b.pos.x, b.pos.y)
		var p3: Vector3 = Vector3(b.pos.x, gy + 2.0, b.pos.y)
		if cam_rig.camera.is_position_behind(p3):
			continue
		var d: float = cam_rig.camera.unproject_position(p3).distance_to(screen_pos)
		if d < best_d:
			best_d = d
			best = b
	return best


func _pick_settlement_near_screen(screen_pos: Vector2, max_px: float) -> CampaignSettlement:
	var best: CampaignSettlement = null
	var best_d: float = max_px
	for s in campaign.settlements:
		var gy: float = campaign.terrain.get_height(s.pos.x, s.pos.y)
		var h_off: float = 2.6 if s.kind == "town" else (2.0 if s.kind == "castle" else 1.4)
		var p3: Vector3 = Vector3(s.pos.x, gy + h_off, s.pos.y)
		if cam_rig.camera.is_position_behind(p3):
			continue
		var d: float = cam_rig.camera.unproject_position(p3).distance_to(screen_pos)
		if d < best_d:
			best_d = d
			best = s
	return best


# =========================================================================
# 3D Party Tokens, Waypoint & Day/Night Lighting
# =========================================================================

func _spawn_player_token() -> void:
	if _player_token.has("root") and is_instance_valid(_player_token["root"]):
		(_player_token["root"] as Node).queue_free()
	var token: Dictionary = _create_party_token_node(campaign.player, true)
	_player_token = token


func _create_party_token_node(party: CampaignParty, is_player: bool) -> Dictionary:
	var root: Node3D = Node3D.new()
	root.name = "Token_" + party.id
	_parties_root.add_child(root)

	# Tabletop brass/iron miniature base disc
	var base: MeshInstance3D = MeshInstance3D.new()
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.top_radius = 1.45 if is_player else 1.15
	cyl.bottom_radius = 1.60 if is_player else 1.28
	cyl.height = 0.28
	cyl.radial_segments = 16
	base.mesh = cyl
	base.position = Vector3(0.0, 0.14, 0.0)
	var bmat: StandardMaterial3D = StandardMaterial3D.new()
	# Painted wooden base (matte, desaturated faction tint) rather than glossy coloured plastic.
	var base_col: Color = Color(0.62, 0.48, 0.24) if is_player else Color.from_string(party.color_hex, Color(0.50, 0.38, 0.34))
	var bh: float = base_col.h
	bmat.albedo_color = Color.from_hsv(bh, minf(base_col.s, 0.45), clampf(base_col.v * 0.8, 0.2, 0.62))
	bmat.albedo_texture = ViewAssetUtils.load_texture(PaintedPanelStyle.GRAIN_PATH)
	bmat.metallic = 0.0
	bmat.roughness = 1.0
	base.material_override = bmat
	root.add_child(base)

	# Billboard hand-painted miniature soldier sprite
	var sp: Sprite3D = Sprite3D.new()
	var lead_uid: String = party.get_leader_unit_id(campaign.registry)
	var tex: Texture2D = _unit_textures.get(lead_uid, null) as Texture2D
	sp.texture = tex
	sp.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	sp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sp.alpha_scissor_threshold = 0.4
	sp.centered = false
	var target_h: float = 3.8 if is_player else 3.1
	if tex != null and tex.get_height() > 0:
		sp.pixel_size = target_h / float(tex.get_height())
		sp.offset = Vector2(-float(tex.get_width()) * 0.5, 0.0)
	sp.position = Vector3(0.0, 0.26, 0.0)
	root.add_child(sp)

	# Floating Label3D nameplate
	var lbl: Label3D = Label3D.new()
	lbl.position = Vector3(0.0, target_h + 1.25, 0.0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.pixel_size = 0.015 if is_player else 0.012
	lbl.font_size = 38 if is_player else 30
	lbl.outline_size = 8
	lbl.outline_modulate = Color(0.06, 0.05, 0.04, 0.95)
	lbl.modulate = Color(1.0, 0.90, 0.46) if is_player else Color(0.95, 0.85, 0.78)
	root.add_child(lbl)

	return {
		"root": root,
		"sprite": sp,
		"label": lbl,
		"lead_uid": lead_uid,
	}


func _sync_player_token(_delta: float) -> void:
	if _player_token.is_empty():
		return
	var p: CampaignParty = campaign.player
	var root: Node3D = _player_token["root"] as Node3D
	var sp: Sprite3D = _player_token["sprite"] as Sprite3D
	var lbl: Label3D = _player_token["label"] as Label3D

	var gy: float = campaign.terrain.get_height(p.pos.x, p.pos.y)
	var bob: float = absf(sin(_anim_clock * 9.0)) * 0.32 if p.is_moving else 0.0
	root.position = Vector3(p.pos.x, gy, p.pos.y)
	sp.position.y = 0.26 + bob
	var cam_right_xz: Vector2 = Vector2(cos(cam_rig.yaw_rad), -sin(cam_rig.yaw_rad))
	var screen_dx: float = p.facing.dot(cam_right_xz)
	if absf(screen_dx) > 0.08:
		sp.flip_h = screen_dx < 0.0

	var lead_uid: String = p.get_leader_unit_id(campaign.registry)
	if lead_uid != String(_player_token.get("lead_uid", "")):
		_player_token["lead_uid"] = lead_uid
		var tex: Texture2D = _unit_textures.get(lead_uid, null) as Texture2D
		if tex != null and tex.get_height() > 0:
			sp.texture = tex
			sp.pixel_size = 3.8 / float(tex.get_height())
			sp.offset = Vector2(-float(tex.get_width()) * 0.5, 0.0)

	var status_tag: String = " [休养]" if not campaign.resting_settlement_id.is_empty() else (" [扎营]" if campaign.waiting_in_camp else "")
	lbl.text = "★ %s (%d)%s" % [p.name_zh, p.get_total_troops(), status_tag]


func _sync_bandit_tokens(_delta: float) -> void:
	var alive_ids: Dictionary = {}
	var p_str: float = maxf(10.0, campaign.player.get_combat_strength(campaign.registry, campaign.hero_rules))

	for b in campaign.bandits:
		alive_ids[b.id] = true
		if not _bandit_tokens.has(b.id):
			_bandit_tokens[b.id] = _create_party_token_node(b, false)
		var rec: Dictionary = _bandit_tokens[b.id] as Dictionary
		var root: Node3D = rec["root"] as Node3D
		var sp: Sprite3D = rec["sprite"] as Sprite3D
		var lbl: Label3D = rec["label"] as Label3D

		var spotted: bool = campaign.is_bandit_spotted(b)
		root.visible = spotted
		if not spotted:
			continue

		var gy: float = campaign.terrain.get_height(b.pos.x, b.pos.y)
		var bob: float = absf(sin(_anim_clock * 7.5 + float(b.id.hash() % 17))) * 0.22 if b.is_moving else 0.0
		root.position = Vector3(b.pos.x, gy, b.pos.y)
		sp.position.y = 0.26 + bob
		var cam_right_xz: Vector2 = Vector2(cos(cam_rig.yaw_rad), -sin(cam_rig.yaw_rad))
		var b_screen_dx: float = b.facing.dot(cam_right_xz)
		if absf(b_screen_dx) > 0.08:
			sp.flip_h = b_screen_dx < 0.0

		var b_str: float = b.get_combat_strength(campaign.registry, campaign.hero_rules)
		var state_tag: String = ""
		if b.ai_state == "chase":
			state_tag = " [追击!]"
			lbl.modulate = Color(1.0, 0.42, 0.36)
		elif b.ai_state == "flee":
			state_tag = " [逃窜]"
			lbl.modulate = Color(0.58, 0.94, 0.64)
		elif b_str >= p_str * 1.15:
			lbl.modulate = Color(1.0, 0.60, 0.42)
		elif p_str >= b_str * 1.25:
			lbl.modulate = Color(0.70, 0.92, 0.72)
		else:
			lbl.modulate = Color(0.96, 0.86, 0.62)

		var p_tag: String = (" [俘%d]" % b.get_total_prisoners()) if b.get_total_prisoners() > 0 else ""
		lbl.text = "%s (%d)%s%s" % [b.name_zh, b.get_total_troops() + b.get_living_heroes().size(), p_tag, state_tag]

	# Clean up removed/defeated bandit visuals
	var to_remove: Array[String] = []
	for bid_var in _bandit_tokens.keys():
		var bid: String = String(bid_var)
		if not alive_ids.has(bid):
			to_remove.append(bid)
	for bid in to_remove:
		var rec: Dictionary = _bandit_tokens[bid] as Dictionary
		if rec.has("root") and is_instance_valid(rec["root"]):
			(rec["root"] as Node).queue_free()
		_bandit_tokens.erase(bid)


func _sync_path_visuals() -> void:
	var p: CampaignParty = campaign.player
	if not p.is_moving:
		_waypoint_ring.visible = false
		_path_line_mesh.clear_surfaces()
		return

	var tgt: Vector2 = p.target_pos
	var ty: float = campaign.terrain.get_height(tgt.x, tgt.y)
	_waypoint_ring.visible = true
	_waypoint_ring.position = Vector3(tgt.x, ty + 0.28, tgt.y)
	var pulse: float = 1.0 + sin(_anim_clock * 5.0) * 0.14
	_waypoint_ring.scale = Vector3(1.2 * pulse, 1.0, 1.2 * pulse)

	_path_line_mesh.clear_surfaces()
	# Painted chevron route from the party to its destination (scrolls slowly toward the target).
	var route: Array[Vector2] = [p.pos, tgt]
	GroundMarkerKit.add_ribbon(_path_line_mesh, _path_mat, route, 1.3, 1.5, campaign.terrain.get_height, 0.3, 1.0, -_anim_clock * 0.8)


func _update_day_night_lighting() -> void:
	if _sun_light == null or _world_env == null or _world_env.environment == null:
		return
	var h: float = campaign.get_current_hour_of_day()
	# Smooth daylight factor: bright midday (12h), warm dusk/dawn (6h/18h), readable moonlight night (0h)
	var day_t: float = clampf(sin((h - 5.0) / 14.0 * PI), 0.0, 1.0) if (h >= 5.0 and h <= 19.0) else 0.0
	var twilight: float = exp(-pow((h - 6.5) / 2.2, 2.0)) + exp(-pow((h - 18.0) / 2.2, 2.0))
	var sun_col: Color = Color(0.56, 0.66, 0.86).lerp(Color(1.0, 0.93, 0.80), day_t)
	sun_col = sun_col.lerp(Color(1.0, 0.72, 0.44), clampf(twilight * 0.55, 0.0, 0.6))

	_sun_light.light_color = sun_col
	_sun_light.light_energy = lerpf(0.72, 1.56, day_t)
	_world_env.environment.ambient_light_energy = lerpf(0.52, 0.80, day_t)
	_sun_light.rotation_degrees = Vector3(lerpf(-32.0, -52.0, day_t), lerpf(-68.0, 36.0, h / 24.0), 0.0)


# =========================================================================
# HUD Signal Handlers & Scene Transitions
# =========================================================================

func _on_pause_toggled() -> void:
	campaign.time_paused = not campaign.time_paused
	hud.refresh_hud(campaign, cam_rig.focus_xz)


func _on_speed_toggled() -> void:
	campaign.time_speed = 2.5 if campaign.time_speed < 1.5 else 1.0
	hud.refresh_hud(campaign, cam_rig.focus_xz)


func _on_camp_toggled() -> void:
	campaign.set_waiting_in_camp(not campaign.waiting_in_camp)
	hud.refresh_hud(campaign, cam_rig.focus_xz)


func _on_stop_rest_requested() -> void:
	campaign.stop_resting()
	hud.refresh_hud(campaign, cam_rig.focus_xz)


func _open_party_modal() -> void:
	campaign.stop_player()
	hud.party_modal.open_modal(campaign, _unit_textures)
	_report_tutorial_action("camp_party")
	hud.sync_tutorial_overlay()


func _open_character_modal(hero_id: String = "") -> void:
	campaign.stop_player()
	hud.character_modal.open_modal(campaign, _unit_textures, hero_id)
	hud.sync_tutorial_overlay()


func _focus_on_player() -> void:
	if campaign != null and campaign.player != null:
		cam_rig.focus_on(campaign.player.pos)


func _on_save_requested() -> void:
	if campaign.save_to_file():
		campaign.is_tutorial_campaign = false
		hud.show_callout("战役进度已保存！", Color(0.60, 0.95, 0.62), 2.2)
	else:
		hud.show_callout("⚠ 存档写入失败（请检查目录写入权限）", Color(0.98, 0.50, 0.40), 2.8)
	hud.refresh_hud(campaign, cam_rig.focus_xz)


func _on_main_menu_requested() -> void:
	if not campaign.is_tutorial_campaign:
		campaign.save_to_file()
	get_tree().change_scene_to_file(MAIN_MENU_SCENE_PATH)


func _on_modal_state_changed() -> void:
	hud.refresh_hud(campaign, cam_rig.focus_xz)
	map_mesh.refresh_settlement_badges(campaign)


func _on_settlement_rest_started(_settlement_id: String) -> void:
	hud.refresh_hud(campaign, cam_rig.focus_xz)
	hud.show_callout("战团正在城镇旅店休养伤员（点击顶部「结束休养」可随时启程）", UITheme.GOLD, 3.0)


func _on_encounter_fight(
	bandit_id: String,
	groups: Array[Dictionary],
	hero_ids: Array[String] = [],
	commander_hero_id: String = ""
) -> void:
	var b: CampaignParty = campaign.get_bandit(bandit_id)
	var enemy_name: String = b.name_zh if b != null else "盗匪"
	var use_explicit: bool = (not hero_ids.is_empty() or not commander_hero_id.is_empty() or not groups.is_empty())
	var setup: BattleSetup = campaign.prepare_encounter_battle(bandit_id, groups, hero_ids, commander_hero_id, use_explicit)
	if setup == null:
		hud.show_callout("⚠ 无法发起战斗（请确保至少编入 1 名英雄或 1 支健康部队）", Color(0.98, 0.48, 0.38), 2.6)
		return
	var title: String = "%s vs %s" % [campaign.player.name_zh, enemy_name]
	GameSession.tutorial.on_enter_battle_from_campaign()
	GameSession.enter_campaign_battle(
		campaign,
		setup,
		enemy_name,
		title,
		cam_rig.focus_xz,
		cam_rig.distance,
		cam_rig.yaw_rad,
		cam_rig.pitch_offset_deg
	)
	get_tree().change_scene_to_file(BATTLE_SCENE_PATH)


func _on_encounter_auto_resolve(
	bandit_id: String,
	groups: Array[Dictionary],
	hero_ids: Array[String] = [],
	commander_hero_id: String = ""
) -> void:
	if campaign == null or campaign.player == null:
		return
	var pos_before: Vector2 = campaign.player.pos
	var use_explicit: bool = (not hero_ids.is_empty() or not commander_hero_id.is_empty())
	var debrief: Dictionary = campaign.resolve_auto_battle(bandit_id, groups, hero_ids, commander_hero_id, use_explicit)
	if debrief.is_empty():
		hud.show_callout("⚠ 无法自动结算（请确保敌军有效且至少编入 1 名英雄或 1 支健康部队）", Color(0.98, 0.48, 0.38), 2.6)
		hud.refresh_hud(campaign, cam_rig.focus_xz)
		return
	if bool(debrief.get("regrouped", false)) or campaign.player.pos.distance_to(pos_before) > 8.0:
		cam_rig.snap_focus_to(campaign.player.pos)
	_sync_bandit_tokens(0.0)
	_sync_player_token(0.0)
	_sync_path_visuals()
	map_mesh.refresh_settlement_badges(campaign)
	if not campaign.is_tutorial_campaign:
		campaign.save_to_file()
	_report_tutorial_action("camp_auto_resolved")
	hud.refresh_hud(campaign, cam_rig.focus_xz)
	hud.show_post_battle_debrief(debrief)
	hud.sync_tutorial_overlay()


func _on_encounter_retreat(bandit_id: String) -> void:
	campaign.attempt_retreat_from_encounter(bandit_id)
	_sync_player_token(0.0)
	_sync_bandit_tokens(0.0)
	hud.refresh_hud(campaign, cam_rig.focus_xz)


# =========================================================================
# Beginner Tutorial Integration
# =========================================================================

func _reset_tutorial_camera_baseline() -> void:
	if cam_rig == null:
		return
	_tut_cam_init_focus = cam_rig.target_focus_xz
	_tut_cam_init_yaw = cam_rig.target_yaw_rad
	_tut_cam_init_dist = cam_rig.target_distance


func _poll_tutorial_camera_action() -> void:
	if not GameSession.tutorial.active or GameSession.tutorial.track != "campaign":
		return
	if GameSession.tutorial.get_current_step_id() != "camp_camera":
		return
	if cam_rig == null:
		return
	var moved: bool = cam_rig.target_focus_xz.distance_to(_tut_cam_init_focus) >= 4.5
	var rotated: bool = absf(cam_rig.target_yaw_rad - _tut_cam_init_yaw) >= 0.14
	var zoomed: bool = absf(cam_rig.target_distance - _tut_cam_init_dist) >= 5.0
	if moved or rotated or zoomed:
		_report_tutorial_action("camp_camera")


func _report_tutorial_action(action_id: String) -> void:
	if not GameSession.tutorial.active or GameSession.tutorial.track != "campaign":
		return
	var res: Dictionary = GameSession.tutorial.report_action(action_id)
	if bool(res.get("matched", false)):
		hud.tutorial_panel.notify_action_result(res)


func _on_tutorial_toggle() -> void:
	if GameSession.tutorial.active and GameSession.tutorial.track == "campaign":
		GameSession.tutorial.stop_tutorial(false)
		hud.sync_tutorial_overlay()
		hud.show_callout("已关闭战役新手引导（随时可再点左下角「教程」开启）", UITheme.TEXT_MAIN, 2.2)
	else:
		GameSession.tutorial.start_campaign_tutorial()
		_reset_tutorial_camera_baseline()
		hud.tutorial_panel.bind_state(GameSession.tutorial)
		hud.sync_tutorial_overlay()
		hud.show_callout("战役新手引导已开启！跟随右上角指引逐步熟悉操作。", Color(0.66, 0.96, 0.68), 2.8)


func _on_tutorial_helper(action_id: String) -> void:
	if campaign == null or campaign.player == null:
		return
	match action_id:
		"focus_nearest_settlement":
			var s: CampaignSettlement = campaign.find_nearest_settlement(campaign.player.pos, true)
			if s != null:
				cam_rig.focus_on(s.pos)
				hud.show_callout("已定位附近城镇「%s」—— 鼠标右键点击它即可入城！" % s.name_zh, UITheme.GOLD, 3.0)
		"open_party_modal":
			if not hud.is_any_modal_open():
				_open_party_modal()
		"focus_nearest_bandit":
			var b: CampaignParty = campaign.find_nearest_weak_bandit(campaign.player.pos)
			if b != null:
				cam_rig.focus_on(b.pos)
				hud.show_callout("已定位「%s」（%d人）—— 鼠标右键点击它即可追击拦截！" % [b.name_zh, b.get_total_troops()], Color(0.98, 0.78, 0.40), 3.0)
			else:
				hud.show_callout("⚠ 附近暂无盗匪，可先按住 Space 扎营推进时间等待刷新。", UITheme.TEXT_MAIN, 2.4)
		"launch_battle_tutorial":
			if not campaign.is_tutorial_campaign:
				campaign.save_to_file()
			GameSession.start_tutorial_skirmish_mode()
			get_tree().change_scene_to_file(BATTLE_SCENE_PATH)


func _on_tutorial_finished(_track: String) -> void:
	hud.show_callout("恭喜完成新手引导！现在可以自由驰骋卡拉迪亚六国沙盘！", Color(0.66, 0.98, 0.68), 3.8)
