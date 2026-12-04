extends SceneTree
## Windowed capture: use isolated APPDATA/LOCALAPPDATA when running this script.
## godot --path . -s tests/capture_campaign_encyclopedia.gd

const SHOTS: String = "res://build/_shots/encyclopedia_720p"
const SIZE: Vector2i = Vector2i(1280, 720)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = SIZE
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SHOTS))
	var campaign: CampaignWorld = CampaignWorld.new()
	if not campaign.start_new_campaign("aurelia", "穹下行记", 424242):
		quit(1)
		return
	if campaign.diplomacy.declare_war("aurelia", "frostmarch", campaign.get_current_day(), "边境争端"):
		campaign.announce_war("aurelia", "frostmarch", "边境争端")
	campaign.transfer_settlement("frostmarch_keep_1", "aurelia")
	GameSession.start_campaign_mode(campaign)
	change_scene_to_file("res://scenes/campaign.tscn")
	await scene_changed
	var view: CampaignView = current_scene as CampaignView
	view.hud.dismiss_callout()
	await process_frame
	await process_frame
	var actions: Control = view.hud.find_child("CampaignActions", true, false) as Control
	var minimap: Control = view.hud.find_child("CampaignMinimapPanel", true, false) as Control
	if actions == null or minimap == null or actions.size.x > 770.0 \
		or actions.get_global_rect().intersects(minimap.get_global_rect()):
		push_error("Dock budget: %s / %s" % [
			str(actions.get_global_rect()) if actions != null else "missing",
			str(minimap.get_global_rect()) if minimap != null else "missing",
		])
		if actions != null:
			for child: Control in actions.get_children():
				print(child.name, " size=", child.size, " min=", child.get_combined_minimum_size())
		quit(1)
		return
	if not await _capture("01_map"):
		return
	view.hud.open_encyclopedia()
	var modal: CampaignEncyclopediaModal = view.hud.encyclopedia_modal
	if not await _capture("02_home"):
		return
	var pages: Dictionary[String, String] = {
		"03_hero": "hero:lord_aurelia_1",
		"04_kingdom": "kingdom:aurelia",
		"05_settlement": "settlement:aurelia_capital",
		"06_unit_tree": "unit:aurelia_levy",
		"07_chronicle": "chronicle:all",
	}
	for name: String in pages:
		var key: String = pages[name]
		modal.open_entry(key)
		if modal.current_entry_key() != key:
			push_error("Could not navigate to " + key)
			quit(1)
			return
		if not await _capture(name):
			return
	quit(0)


func _capture(name: String) -> bool:
	for i: int in range(10):
		await process_frame
	await RenderingServer.frame_post_draw
	var pixels: Image = root.get_texture().get_image()
	if pixels.get_size() != SIZE:
		push_error("Expected 1280×720 but got %s" % str(pixels.get_size()))
		quit(1)
		return false
	var path: String = ProjectSettings.globalize_path("%s/%s.png" % [SHOTS, name])
	if pixels.save_png(path) != OK:
		push_error("Unable to write " + path)
		quit(1)
		return false
	print(path)
	return true
