class_name VillageBattleView
extends Node3D

const HOUSE: String = "res://assets/sprites/siege/medieval_house.png"
const OAK: String = "res://assets/sprites/props/oak_tree.png"
const PINE: String = "res://assets/sprites/props/pine_tree.png"

var _terrain: TerrainHeightField
var _layout: VillageLayout
var _barricades: Array[Node3D] = []
var _sprite_materials: Dictionary[Texture2D, ShaderMaterial] = {}
var _goal_label: Label3D
var _goal_mat: StandardMaterial3D
## Cinematic battles hide the objective marker (floating progress label and capture ring).
var labels_hidden: bool = false


func build(terrain: TerrainHeightField) -> void:
	_terrain = terrain
	_layout = terrain.village_layout
	var wood: StandardMaterial3D = _material(Color("#74513a"), "res://assets/textures/castle_wood.png")
	var roof: StandardMaterial3D = _material(Color("#654837"), "res://assets/textures/castle_wood.png")
	var soil: StandardMaterial3D = _material(Color("#9a794d"), "res://assets/textures/terrain_mud.png")
	var crop: StandardMaterial3D = _material(Color("#bda95d"), "res://assets/textures/terrain_grass.png")
	var house_texture: Texture2D = ViewAssetUtils.load_texture(HOUSE)
	for item: Dictionary in _layout.houses:
		var rect: Rect2 = item["bounds"] as Rect2
		var center: Vector2 = rect.get_center()
		var height: float = float(item["height"])
		if item["kind"] == "barn":
			_build_granary(rect, height, wood, roof)
		else:
			_sprite(house_texture, center, height)
	for rect: Rect2 in _layout.fences:
		_fence(self, rect, wood, false)
	for obstacle: VillageLayout.Barricade in _layout.barricades:
		var node: Node3D = Node3D.new()
		add_child(node)
		_fence(node, obstacle.bounds, wood, true)
		_barricades.append(node)
	for field: Rect2 in _layout.fields:
		_field(field, soil, crop)
	var oak_texture: Texture2D = ViewAssetUtils.load_texture(OAK)
	var pine_texture: Texture2D = ViewAssetUtils.load_texture(PINE)
	for i in range(_layout.trees.size()):
		_sprite(oak_texture if i % 3 == 0 else pine_texture, _layout.trees[i], 5.5 + float(i % 4) * 0.65)
	_build_goal()


func sync_objective() -> void:
	for i in range(_barricades.size()):
		_barricades[i].visible = not _layout.barricades[i].destroyed
	_goal_label.text = "%s · %d%%" % [_layout.objective_name_zh, roundi(_layout.progress * 100.0)]
	_goal_mat.albedo_color = Color("#f4b74c") if _layout.contested else Color("#efe09a").lerp(Color("#ff7550"), _layout.progress)


func _build_granary(rect: Rect2, height: float, wood: Material, roof: Material) -> void:
	var center: Vector2 = rect.get_center()
	var ground: float = _terrain.get_baked_height(center.x, center.y)
	_box(self, Vector3(center.x, ground + height * 0.30, center.y), Vector3(rect.size.x, height * 0.60, rect.size.y), wood)
	for side: float in [-1.0, 1.0]:
		var slab: MeshInstance3D = _box(self, Vector3(center.x, ground + height * 0.71, center.y + side * rect.size.y * 0.26),
			Vector3(rect.size.x + 0.9, 0.24, rect.size.y * 0.64), roof)
		slab.rotation.x = side * -0.42
	var door: MeshInstance3D = _box(self, Vector3(center.x, ground + 1.45, center.y + rect.size.y * 0.51), Vector3(1.9, 2.9, 0.15), roof)
	door.name = "GranaryDoor"


func _fence(parent: Node3D, rect: Rect2, wood: Material, spiked: bool) -> void:
	var long_x: bool = rect.size.x >= rect.size.y
	var length: float = rect.size.x if long_x else rect.size.y
	var axis: Vector2 = Vector2.RIGHT if long_x else Vector2.DOWN
	var center: Vector2 = rect.get_center()
	var count: int = maxi(2, roundi(length * (1.65 if spiked else 0.42)))
	for i in range(count + 1):
		var pos: Vector2 = center + axis * length * (float(i) / float(count) - 0.5)
		var gy: float = _terrain.get_baked_height(pos.x, pos.y)
		var h: float = 1.9 if spiked else 1.35
		var post: MeshInstance3D = _box(parent, Vector3(pos.x, gy + h * 0.5, pos.y), Vector3(0.21, h, 0.21), wood)
		if spiked:
			post.rotation.x = 0.48 if long_x else 0.0
			post.rotation.z = 0.48 if not long_x else 0.0
	var mid_y: float = _terrain.get_baked_height(center.x, center.y)
	var rail: Vector3 = Vector3(length, 0.16, 0.15) if long_x else Vector3(0.15, 0.16, length)
	for y: float in [0.55, 1.0]:
		_box(parent, Vector3(center.x, mid_y + y, center.y), rail, wood)


func _field(field: Rect2, soil: Material, crop: Material) -> void:
	var center: Vector2 = field.get_center()
	for ix in range(6):
		for iz in range(3):
			var step: Vector2 = field.size / Vector2(6.0, 3.0)
			var pos: Vector2 = field.position + (Vector2(ix, iz) + Vector2(0.5, 0.5)) * step
			var gy: float = _terrain.get_baked_height(pos.x, pos.y)
			var patch: MeshInstance3D = _box(self, Vector3(pos.x, gy + 0.03, pos.y), Vector3(step.x * 0.96, 0.13, step.y * 0.99), crop if ix % 2 == 0 else soil)
			patch.quaternion = Quaternion(Vector3.UP, _terrain.get_normal(pos.x, pos.y))
			patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var x: float = center.x + field.size.x * 0.48
	var z: float = center.y
	_box(self, Vector3(x, _terrain.get_baked_height(x, z) + 0.17, z), Vector3(0.25, 0.34, field.size.y), soil)


func _build_goal() -> void:
	var pos: Vector2 = _layout.goal
	var gy: float = _terrain.get_baked_height(pos.x, pos.y)
	_goal_mat = _material(Color("#efe09a"))
	_goal_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var ring: TorusMesh = TorusMesh.new()
	ring.inner_radius = _layout.radius - 0.15
	ring.outer_radius = _layout.radius + 0.15
	ring.rings = 36
	ring.ring_segments = 6
	var floor_ring: MeshInstance3D = MeshInstance3D.new()
	floor_ring.mesh = ring
	floor_ring.material_override = _goal_mat
	floor_ring.position = Vector3(pos.x, gy + 0.55, pos.y)
	add_child(floor_ring)
	_goal_label = Label3D.new()
	_goal_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_goal_label.no_depth_test = true
	_goal_label.fixed_size = true
	_goal_label.pixel_size = 0.00045
	_goal_label.font_size = 40
	_goal_label.outline_size = 12
	_goal_label.modulate = Color("#ffe8aa")
	_goal_label.position = Vector3(pos.x, gy + 5.0, pos.y)
	add_child(_goal_label)
	floor_ring.visible = not labels_hidden
	_goal_label.visible = not labels_hidden
	sync_objective()


func _sprite(texture: Texture2D, pos: Vector2, height: float) -> void:
	if texture == null:
		return
	var sprite: Sprite3D = Sprite3D.new()
	sprite.texture = texture
	sprite.pixel_size = height / float(texture.get_height())
	sprite.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if not _sprite_materials.has(texture):
		_sprite_materials[texture] = ViewAssetUtils.make_paper_sprite_material(texture, Color.WHITE, true, 0.42)
	sprite.material_override = _sprite_materials[texture]
	sprite.position = Vector3(pos.x, _terrain.get_baked_height(pos.x, pos.y) + height * 0.42, pos.y)
	add_child(sprite)


func _box(parent: Node3D, pos: Vector3, size: Vector3, material: Material) -> MeshInstance3D:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = pos
	instance.material_override = material
	parent.add_child(instance)
	return instance


static func _material(tint: Color, path: String = "") -> StandardMaterial3D:
	var result: StandardMaterial3D = StandardMaterial3D.new()
	result.albedo_color = tint
	if not path.is_empty():
		result.albedo_texture = ViewAssetUtils.load_texture(path)
		result.uv1_triplanar = true
		result.uv1_scale = Vector3.ONE * 0.35
	return result
