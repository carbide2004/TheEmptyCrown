class_name SpatialHashGrid
extends RefCounted
## Lightweight uniform-cell 2D spatial hash for soldier separation, melee targeting,
## and projectile collision queries inside BattleWorld.

const CELL_SIZE: float = 3.5

var _grid: Dictionary = {} # Vector2i -> Array[SoldierSim]


func clear() -> void:
	_grid.clear()


func rebuild(soldiers: Array[SoldierSim]) -> void:
	_grid.clear()
	for s in soldiers:
		if not s.alive or s.exited_map:
			continue
		var cell: Vector2i = pos_to_cell(s.pos)
		if not _grid.has(cell):
			_grid[cell] = []
		var bucket: Array = _grid[cell] as Array
		bucket.append(s)


func pos_to_cell(p: Vector2) -> Vector2i:
	return Vector2i(int(floor(p.x / CELL_SIZE)), int(floor(p.y / CELL_SIZE)))


func compute_separation(s: SoldierSim) -> Vector2:
	var push: Vector2 = Vector2.ZERO
	var cell: Vector2i = pos_to_cell(s.pos)
	var r_self: float = s.get_radius()
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var key: Vector2i = Vector2i(cell.x + dx, cell.y + dz)
			if not _grid.has(key):
				continue
			var bucket: Array = _grid[key] as Array
			for o_var in bucket:
				var o: SoldierSim = o_var as SoldierSim
				if o.id == s.id or not o.alive or o.exited_map:
					continue
				var diff: Vector2 = s.pos - o.pos
				var dist2: float = diff.length_squared()
				var min_d: float = r_self + o.get_radius()
				if dist2 < min_d * min_d:
					var dist: float = sqrt(maxf(0.0001, dist2))
					var strength: float = (min_d - dist) / min_d
					var weight: float = 3.2 if o.team == s.team else 2.2
					push += (diff / dist) * (strength * weight)
	return push


func find_nearest_enemy(
	pos: Vector2,
	my_team: int,
	max_radius: float,
	terrain: TerrainHeightField,
	check_siege_wall: bool,
	pursue_squad_id: int = -1
) -> SoldierSim:
	var best: SoldierSim = null
	var best_d2: float = max_radius * max_radius
	var cell: Vector2i = pos_to_cell(pos)
	var cell_range: int = int(ceil(max_radius / CELL_SIZE))
	var my_h: float = terrain.get_height(pos.x, pos.y) if check_siege_wall else 0.0
	for dx in range(-cell_range, cell_range + 1):
		for dz in range(-cell_range, cell_range + 1):
			var key: Vector2i = Vector2i(cell.x + dx, cell.y + dz)
			if not _grid.has(key):
				continue
			var bucket: Array = _grid[key] as Array
			for o_var in bucket:
				var o: SoldierSim = o_var as SoldierSim
				if o.team == my_team or not o.alive or o.exited_map:
					continue
				if o.routing and o.squad_id != pursue_squad_id:
					continue
				var d2: float = pos.distance_squared_to(o.pos)
				if d2 >= best_d2:
					continue
				if check_siege_wall:
					# Prevent melee locking across a 5m vertical stone wall
					if absf(my_h - terrain.get_height(o.pos.x, o.pos.y)) > 2.6:
						continue
				best_d2 = d2
				best = o
	return best


func check_projectile_hit(p: ProjectileSim) -> SoldierSim:
	var p2d: Vector2 = Vector2(p.pos.x, p.pos.z)
	var cell: Vector2i = pos_to_cell(p2d)
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var key: Vector2i = Vector2i(cell.x + dx, cell.y + dz)
			if not _grid.has(key):
				continue
			var bucket: Array = _grid[key] as Array
			for s_var in bucket:
				var s: SoldierSim = s_var as SoldierSim
				if s.team == p.team or not s.alive or s.exited_map:
					continue
				var hit_r: float = 0.85 if s.mounted else 0.58
				if s.pos.distance_squared_to(p2d) <= hit_r * hit_r:
					return s
	return null


func find_nearby_enemies(
	pos: Vector2,
	my_team: int,
	max_radius: float,
	exclude_id: int,
	max_count: int
) -> Array[SoldierSim]:
	var out: Array[SoldierSim] = []
	if max_count <= 0:
		return out
	var max_r2: float = max_radius * max_radius
	var cell: Vector2i = pos_to_cell(pos)
	var cell_range: int = int(ceil(max_radius / CELL_SIZE))
	for dx in range(-cell_range, cell_range + 1):
		for dz in range(-cell_range, cell_range + 1):
			var key: Vector2i = Vector2i(cell.x + dx, cell.y + dz)
			if not _grid.has(key):
				continue
			var bucket: Array = _grid[key] as Array
			for o_var in bucket:
				var o: SoldierSim = o_var as SoldierSim
				if o.id == exclude_id or o.team == my_team or not o.alive or o.exited_map:
					continue
				if pos.distance_squared_to(o.pos) <= max_r2:
					out.append(o)
					if out.size() >= max_count:
						return out
	return out
